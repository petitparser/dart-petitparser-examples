import 'package:petitparser/petitparser.dart';

import '../../../dart.dart';
import '../compiler.dart';
import '../dart_exporter.dart' show inferDartLambdaArity;
import '../escaping.dart';
import '../model.dart';
import 'expression_builder.dart';
import 'literals.dart';
import 'type_inference.dart';

const _refFunctionNames = <String>{
  'ref0',
  'ref1',
  'ref2',
  'ref3',
  'ref4',
  'ref5',
  'ref6',
  'ref7',
  'ref8',
  'ref9',
};

const _charFactoryNames = <String>{'char', 'pattern', 'anyOf', 'noneOf'};

/// Stateful AST-to-[GrammarExpr] converter for Dart PetitParser definitions.
final class DartExprImporter {
  /// Creates an importer backed by collected constants, declarations, and
  /// diagnostic sinks.
  new({
    required this.stringConsts,
    required this.intConsts,
    required this.boolConsts,
    required this.stringListConsts,
    required this.fieldInitializers,
    required this.petitparserPrefixes,
    required this.ruleFunctions,
    required this.knownRuleNames,
    required this.memberDocs,
    required this.diagnostics,
  });

  /// Constant `String` field/variable bindings visible to imported rules.
  final Map<String, String> stringConsts;

  /// Constant `int` field/variable bindings visible to imported rules.
  final Map<String, int> intConsts;

  /// Constant `bool` field/variable bindings visible to imported rules.
  final Map<String, bool> boolConsts;

  /// Constant string list/set/map-key bindings visible to imported rules.
  final Map<String, List<String>> stringListConsts;

  /// Raw initializer expressions for top-level and member fields (used to
  /// evaluate `.accept(...)` / `RegExp.hasMatch(...)` guards accurately).
  final Map<String, ExpressionNode> fieldInitializers;

  /// Import prefixes referencing `package:petitparser/`.
  final Set<String> petitparserPrefixes;

  /// All rule/helper method declarations in the imported units.
  final Map<String, FunctionDeclarationNode> ruleFunctions;

  /// Names of all declared rules and promoted parser fields.
  final Set<String> knownRuleNames;

  /// Extracted doc comments keyed by member name.
  final Map<String, String> memberDocs;

  /// Diagnostic messages accumulated during import.
  final List<GrammarDiagnostic> diagnostics;

  /// Count of stateful `indent.*` combinators simplified during import.
  int indentSimplifications = 0;

  final Map<String, ({Set<String> words, bool ignoreCase})>
  _dynamicKeywordSets = {};

  final Map<String, Parser<Object?>?> _compiledPredicateCache = {};
  final Map<String, RegExp?> _compiledRegExpCache = {};
  var _builderCounter = 0;

  /// Collects keyword strings added dynamically inside helper methods such as
  /// Pascal's `token(String string) { if (_isKeyword.accept(string)) { _keywords.add(string); ... } }`.
  void collectDynamicKeywordSets(List<FunctionDeclarationNode> functions) {
    final helperToSet =
        <
          String,
          ({
            String setName,
            bool ignoreCase,
            ExpressionNode condition,
            String? paramName,
          })
        >{};
    for (final fn in functions) {
      if (fn.body case BlockFunctionBodyNode(:final block)) {
        for (final stmt in block.statements) {
          if (stmt is IfStatementNode) {
            final setName = _findSetAddName(stmt.thenBranch);
            if (setName != null) {
              final isCaseInsensitive = _astHasIgnoreCaseTrue(stmt.thenBranch);
              helperToSet[fn.name] = (
                setName: setName,
                ignoreCase: isCaseInsensitive,
                condition: stmt.condition,
                paramName: fn.parameters.firstOrNull?.name,
              );
            }
          }
        }
      }
    }
    if (helperToSet.isEmpty) return;

    void walk(DartNode? node) {
      if (node == null) return;
      if (node is InvocationExpressionNode) {
        if (node.target is IdentifierNode &&
            _refFunctionNames.contains((node.target as IdentifierNode).name) &&
            node.arguments.length >= 2) {
          final targetName = _extractRuleRefName(node.arguments[0].value);
          final info = helperToSet[targetName];
          final arg = node.arguments[1].value;
          if (info != null && arg is StringLiteralNode) {
            final word = decodeDartString(arg);
            final paramName = info.paramName;
            final condResult = paramName == null
                ? null
                : _evalBoolCondition(info.condition, {paramName: word});
            if (condResult == true) {
              final bucket = _dynamicKeywordSets.putIfAbsent(
                info.setName,
                () => (words: <String>{}, ignoreCase: info.ignoreCase),
              );
              bucket.words.add(word);
            }
          }
        }
        walk(node.target);
        for (final a in node.arguments) {
          walk(a.value);
        }
      } else if (node is PropertyAccessNode) {
        walk(node.target);
      } else if (node is BinaryExpressionNode) {
        walk(node.left);
        walk(node.right);
      } else if (node is ParenthesizedExpressionNode) {
        walk(node.expression);
      } else if (node is CollectionLiteralNode) {
        for (final e in node.elements) {
          if (e is ExpressionElementNode) walk(e.expression);
        }
      } else if (node is CascadeExpressionNode) {
        walk(node.target);
        for (final s in node.cascadeSections) {
          walk(s);
        }
      }
    }

    for (final fn in functions) {
      final body = fn.body;
      if (body is ExpressionFunctionBodyNode) {
        walk(body.expression);
      } else if (body is BlockFunctionBodyNode) {
        for (final stmt in body.block.statements) {
          if (stmt is ReturnStatementNode) walk(stmt.expression);
          if (stmt is ExpressionStatementNode) walk(stmt.expression);
        }
      }
    }
  }

  /// Walks the AST of [node] to check for a named argument `ignoreCase: true`.
  bool _astHasIgnoreCaseTrue(DartNode? node) {
    if (node == null) return false;
    switch (node) {
      case BlockStatementNode(:final statements):
        return statements.any(_astHasIgnoreCaseTrue);
      case ExpressionStatementNode(:final expression):
        return _astHasIgnoreCaseTrue(expression);
      case ReturnStatementNode(:final expression):
        return _astHasIgnoreCaseTrue(expression);
      case IfStatementNode(
        :final condition,
        :final thenBranch,
        :final elseBranch,
      ):
        return _astHasIgnoreCaseTrue(condition) ||
            _astHasIgnoreCaseTrue(thenBranch) ||
            _astHasIgnoreCaseTrue(elseBranch);
      case VariableDeclarationStatementNode(:final variables):
        return variables.any((v) => _astHasIgnoreCaseTrue(v.initializer));
      case InvocationExpressionNode(:final target, :final arguments):
        for (final arg in arguments) {
          if (arg.name == 'ignoreCase' &&
              arg.value is BooleanLiteralNode &&
              (arg.value as BooleanLiteralNode).value) {
            return true;
          }
          if (_astHasIgnoreCaseTrue(arg.value)) return true;
        }
        return _astHasIgnoreCaseTrue(target);
      case PropertyAccessNode(:final target):
        return _astHasIgnoreCaseTrue(target);
      case ParenthesizedExpressionNode(:final expression):
        return _astHasIgnoreCaseTrue(expression);
      case BinaryExpressionNode(:final left, :final right):
        return _astHasIgnoreCaseTrue(left) || _astHasIgnoreCaseTrue(right);
      case CascadeExpressionNode(:final target, :final cascadeSections):
        return _astHasIgnoreCaseTrue(target) ||
            cascadeSections.any(_astHasIgnoreCaseTrue);
      case ConditionalExpressionNode(
        :final condition,
        :final thenExpression,
        :final elseExpression,
      ):
        return _astHasIgnoreCaseTrue(condition) ||
            _astHasIgnoreCaseTrue(thenExpression) ||
            _astHasIgnoreCaseTrue(elseExpression);
      case CollectionLiteralNode(:final elements):
        return elements.any((e) {
          if (e is ExpressionElementNode) {
            return _astHasIgnoreCaseTrue(e.expression);
          }
          return false;
        });
      default:
        return false;
    }
  }

  String? _findSetAddName(StatementNode stmt) {
    final stmts = stmt is BlockStatementNode ? stmt.statements : [stmt];
    for (final s in stmts) {
      if (s is ExpressionStatementNode &&
          s.expression is InvocationExpressionNode) {
        final inv = s.expression as InvocationExpressionNode;
        if (inv.target is PropertyAccessNode) {
          final prop = inv.target as PropertyAccessNode;
          if (prop.propertyName == 'add' && prop.target is IdentifierNode) {
            return (prop.target as IdentifierNode).name;
          }
        }
      }
    }
    return null;
  }

  /// Effective formal parser parameters for [fn], omitting optional
  /// diagnostic-only parameters such as `[String? message]`.
  List<GrammarParameter> effectiveParameters(FunctionDeclarationNode fn) {
    final params = <GrammarParameter>[];
    for (var i = 0; i < fn.parameters.length; i++) {
      final p = fn.parameters[i];
      if (_isOptionalDiagnosticParam(p, i, fn.parameters.length)) continue;
      final inferredType =
          extractParserInnerType(p.type) ?? inferParameterInnerType(p, fn.body);
      params.add(GrammarParameter(p.name, type: inferredType));
    }
    return params;
  }

  /// Names of the effective formal parameters of [fn].
  List<String> effectiveParams(FunctionDeclarationNode fn) => [
    for (final p in effectiveParameters(fn)) p.name,
  ];

  bool _isOptionalDiagnosticParam(ParameterNode p, int index, int total) {
    if (index == 0 && total == 1) return false;
    final type = p.type;
    final isNullableString =
        type is NamedTypeNode && type.name == 'String' && type.isNullable;
    return isNullableString && (p.name == 'message' || p.name == 'expected');
  }

  /// Whether [fn] inspects a `String` parameter structurally (indexing,
  /// `ignoreCase`, or branching) and should be specialized at call sites.
  bool needsStringSpecialization(FunctionDeclarationNode fn) {
    final stringParams = <String>{
      for (final p in fn.parameters)
        if (p.type is NamedTypeNode &&
            (p.type as NamedTypeNode).name == 'String' &&
            !(p.type as NamedTypeNode).isNullable)
          p.name,
    };
    if (stringParams.isEmpty) return false;
    final body = fn.body;
    if (body == null) return false;
    return _bodyNeedsStringSpecialization(body, stringParams);
  }

  bool _bodyNeedsStringSpecialization(
    FunctionBodyNode body,
    Set<String> stringParams,
  ) {
    if (body is BlockFunctionBodyNode) {
      for (final stmt in body.block.statements) {
        if (stmt is IfStatementNode) return true;
        if (stmt is ReturnStatementNode &&
            stmt.expression != null &&
            _exprNeedsStringSpecialization(stmt.expression!, stringParams)) {
          return true;
        }
        if (stmt is VariableDeclarationStatementNode) {
          for (final v in stmt.variables) {
            if (v.initializer != null &&
                _exprNeedsStringSpecialization(v.initializer!, stringParams)) {
              return true;
            }
          }
        }
      }
      return false;
    }
    if (body is ExpressionFunctionBodyNode) {
      return _exprNeedsStringSpecialization(body.expression, stringParams);
    }
    return false;
  }

  bool _exprNeedsStringSpecialization(
    ExpressionNode node,
    Set<String> stringParams,
  ) {
    switch (node) {
      case IndexExpressionNode(:final target):
        if (target is IdentifierNode && stringParams.contains(target.name)) {
          return true;
        }
        return _exprNeedsStringSpecialization(target, stringParams);
      case InterpolatedStringNode(:final parts):
        for (final part in parts) {
          if (part is ExpressionNode &&
              _exprNeedsStringSpecialization(part, stringParams)) {
            return true;
          }
        }
        return false;
      case IdentifierNode(:final name):
        return stringParams.contains(name);
      case InvocationExpressionNode(:final target, :final arguments):
        if (target is IdentifierNode &&
            _charFactoryNames.contains(target.name)) {
          for (final arg in arguments) {
            if (_exprNeedsStringSpecialization(arg.value, stringParams)) {
              return true;
            }
          }
        }
        if (target is IdentifierNode && target.name == 'string') {
          final hasIgnoreCase = arguments.any(
            (a) =>
                a.name == 'ignoreCase' &&
                a.value is BooleanLiteralNode &&
                (a.value as BooleanLiteralNode).value,
          );
          if (hasIgnoreCase) {
            for (final arg in arguments) {
              if (_exprNeedsStringSpecialization(arg.value, stringParams)) {
                return true;
              }
            }
          }
          if (arguments.isNotEmpty &&
              arguments.first.value is! IdentifierNode &&
              _exprNeedsStringSpecialization(
                arguments.first.value,
                stringParams,
              )) {
            return true;
          }
        }
        if (target is PropertyAccessNode && target.propertyName == 'toParser') {
          final hasIgnoreCase = arguments.any(
            (a) =>
                a.name == 'ignoreCase' &&
                a.value is BooleanLiteralNode &&
                (a.value as BooleanLiteralNode).value,
          );
          if (hasIgnoreCase &&
              _exprNeedsStringSpecialization(target.target, stringParams)) {
            return true;
          }
        }
        if (target is PropertyAccessNode &&
            _exprNeedsStringSpecialization(target.target, stringParams)) {
          return true;
        }
        for (final arg in arguments) {
          if (arg.name == 'message') continue;
          if (_exprNeedsStringSpecialization(arg.value, stringParams)) {
            if (target is IdentifierNode &&
                (target.name == 'string' || target.name == 'token') &&
                arg.value is IdentifierNode) {
              continue;
            }
            return true;
          }
        }
        return false;
      case PropertyAccessNode(:final target):
        return _exprNeedsStringSpecialization(target, stringParams);
      case ParenthesizedExpressionNode(:final expression):
        return _exprNeedsStringSpecialization(expression, stringParams);
      case UnaryExpressionNode(:final operand):
        return _exprNeedsStringSpecialization(operand, stringParams);
      case ConditionalExpressionNode(
        :final condition,
        :final thenExpression,
        :final elseExpression,
      ):
        return _exprNeedsStringSpecialization(condition, stringParams) ||
            _exprNeedsStringSpecialization(thenExpression, stringParams) ||
            _exprNeedsStringSpecialization(elseExpression, stringParams);
      case BinaryExpressionNode(:final left, :final right):
        return _exprNeedsStringSpecialization(left, stringParams) ||
            _exprNeedsStringSpecialization(right, stringParams);
      case CollectionLiteralNode(:final elements):
        for (final elem in elements) {
          if (elem is ExpressionElementNode &&
              _exprNeedsStringSpecialization(elem.expression, stringParams)) {
            return true;
          }
        }
        return false;
      default:
        return false;
    }
  }

  /// Imports a single rule/helper function declaration into one or more
  /// [GrammarRule]s.
  List<GrammarRule> importFunction(FunctionDeclarationNode fn) {
    final body = fn.body;
    if (body == null || body is EmptyFunctionBodyNode) return const [];
    final params = effectiveParameters(fn);
    final paramNames = {for (final p in params) p.name};
    final ruleType = extractParserInnerType(fn.returnType);
    final ruleGeneric = fn.typeParameters.isEmpty
        ? null
        : fn.typeParameters.map(printDartTypeParameter).join(', ');
    final doc = memberDocs[fn.name];

    if (body is ExpressionFunctionBodyNode) {
      final extraRules = <GrammarRule>[];
      final expr = convertExpr(
        body.expression,
        ruleName: fn.name,
        locals: const {},
        params: paramNames,
        extraRules: extraRules,
      );
      return [
        GrammarRule(
          name: fn.name,
          parameters: params,
          expression: expr,
          docComment: doc,
          type: ruleType,
          generic: ruleGeneric,
        ),
        ...extraRules,
      ];
    }

    if (body is BlockFunctionBodyNode) {
      return _importBlockBody(
        ruleName: fn.name,
        params: params,
        block: body.block,
        docComment: doc,
        ruleType: ruleType,
        ruleGeneric: ruleGeneric,
      );
    }

    return const [];
  }

  /// Imports a parser field or top-level variable initializer into one or more
  /// [GrammarRule]s.
  List<GrammarRule> importFieldInitializer(
    String name,
    ExpressionNode init, {
    TypeNode? fieldType,
  }) {
    final ruleType = extractParserInnerType(fieldType);
    final doc = memberDocs[name];
    final unwrapped = init is ParenthesizedExpressionNode
        ? init.expression
        : init;
    // Handle top-level IIFEs: `final mathParser = () { ... }();`
    if (unwrapped is InvocationExpressionNode && unwrapped.arguments.isEmpty) {
      final target = unwrapped.target is ParenthesizedExpressionNode
          ? (unwrapped.target as ParenthesizedExpressionNode).expression
          : unwrapped.target;
      if (target is FunctionExpressionNode) {
        final body = target.body;
        if (body is BlockFunctionBodyNode) {
          return _importBlockBody(
            ruleName: name,
            params: const [],
            block: body.block,
            docComment: doc,
            ruleType: ruleType,
          );
        }
        if (body is ExpressionFunctionBodyNode) {
          final extraRules = <GrammarRule>[];
          final expr = convertExpr(
            body.expression,
            ruleName: name,
            extraRules: extraRules,
          );
          return [
            GrammarRule(
              name: name,
              expression: expr,
              docComment: doc,
              type: ruleType,
            ),
            ...extraRules,
          ];
        }
      }
    }

    final extraRules = <GrammarRule>[];
    final expr = convertExpr(init, ruleName: name, extraRules: extraRules);
    return [
      GrammarRule(
        name: name,
        expression: expr,
        docComment: doc,
        type: ruleType,
      ),
      ...extraRules,
    ];
  }

  ExprBuilderState _newBuilderState({
    required String ruleName,
    required String varName,
    required Map<String, ExprBuilderState> builders,
    required ExpressionNode initNode,
  }) {
    final baseName = builders.isEmpty ? ruleName : '${ruleName}_$varName';
    return ExprBuilderState(
      baseName,
      placeholder: '$loopbackPlaceholderPrefix${_builderCounter++}',
      valueType: extractExpressionBuilderType(initNode),
    );
  }

  List<GrammarRule> _importBlockBody({
    required String ruleName,
    required List<GrammarParameter> params,
    required BlockStatementNode block,
    String? docComment,
    String? ruleType,
    String? ruleGeneric,
    Map<String, GrammarExpr> initialLocals = const {},
    Map<String, String> stringParams = const {},
  }) {
    final locals = <String, GrammarExpr>{...initialLocals};
    final localStrings = <String, String>{...stringParams};
    final builders = <String, ExprBuilderState>{};
    final builderVarNames = Map<ExprBuilderState, String>.identity();
    final emittedBuilderTopNames = Map<ExprBuilderState, String>.identity();
    final groupVars = <String, (ExprBuilderState, ExprGroupState)>{};
    final extraRules = <GrammarRule>[];
    final paramSet = {for (final p in params) p.name};

    for (final stmt in block.statements) {
      if (stmt is VariableDeclarationStatementNode) {
        for (final v in stmt.variables) {
          final init = v.initializer;
          if (init == null) continue;
          if (init is CascadeExpressionNode) {
            final (rootTarget, sections) = _flattenCascade(init);
            if (_isExpressionBuilderInit(rootTarget)) {
              final builder = _newBuilderState(
                ruleName: ruleName,
                varName: v.name,
                builders: builders,
                initNode: rootTarget,
              );
              builders[v.name] = builder;
              builderVarNames[builder] = v.name;
              for (final section in sections) {
                _applyBuilderSection(
                  section,
                  builder: builder,
                  group: null,
                  ruleName: ruleName,
                  locals: locals,
                  params: paramSet,
                  stringParams: localStrings,
                  builders: builders,
                  builderVarNames: builderVarNames,
                  emittedBuilderTopNames: emittedBuilderTopNames,
                  extraRules: extraRules,
                );
              }
              continue;
            }
            if (_extractGroupOwner(rootTarget, builders) case final owner?) {
              final group = ExprGroupState();
              for (final section in sections) {
                _applyBuilderSection(
                  section,
                  builder: owner,
                  group: group,
                  ruleName: ruleName,
                  locals: locals,
                  params: paramSet,
                  stringParams: localStrings,
                  builders: builders,
                  builderVarNames: builderVarNames,
                  emittedBuilderTopNames: emittedBuilderTopNames,
                  extraRules: extraRules,
                );
              }
              owner.groups.add(group);
              groupVars[v.name] = (owner, group);
              continue;
            }
          }
          if (_isExpressionBuilderInit(init)) {
            final builder = _newBuilderState(
              ruleName: ruleName,
              varName: v.name,
              builders: builders,
              initNode: init,
            );
            builders[v.name] = builder;
            builderVarNames[builder] = v.name;
          } else if (_extractGroupOwner(init, builders) case final builder?) {
            final group = ExprGroupState();
            builder.groups.add(group);
            groupVars[v.name] = (builder, group);
          } else if (init is StringLiteralNode) {
            localStrings[v.name] = decodeDartString(init);
          } else {
            locals[v.name] = convertExpr(
              init,
              ruleName: ruleName,
              locals: locals,
              params: paramSet,
              stringParams: localStrings,
              builders: builders,
              builderVarNames: builderVarNames,
              emittedBuilderTopNames: emittedBuilderTopNames,
              extraRules: extraRules,
            );
          }
        }
      } else if (stmt is ExpressionStatementNode) {
        _tryApplyBuilderStatement(
          stmt.expression,
          builders: builders,
          builderVarNames: builderVarNames,
          emittedBuilderTopNames: emittedBuilderTopNames,
          groupVars: groupVars,
          ruleName: ruleName,
          locals: locals,
          params: paramSet,
          stringParams: localStrings,
          extraRules: extraRules,
        );
      } else if (stmt is IfStatementNode && stringParams.isNotEmpty) {
        final cond = _evalBoolCondition(stmt.condition, localStrings);
        if (cond == true) {
          final branchReturn = _extractSingleReturn(stmt.thenBranch);
          if (branchReturn != null) {
            final expr = convertExpr(
              branchReturn,
              ruleName: ruleName,
              locals: locals,
              params: paramSet,
              stringParams: localStrings,
              builders: builders,
              builderVarNames: builderVarNames,
              emittedBuilderTopNames: emittedBuilderTopNames,
              extraRules: extraRules,
            );
            return [
              GrammarRule(
                name: ruleName,
                parameters: params,
                expression: expr,
                docComment: docComment,
                type: ruleType,
                generic: ruleGeneric,
              ),
              ...extraRules,
            ];
          }
        } else if (cond == false && stmt.elseBranch != null) {
          final branchReturn = _extractSingleReturn(stmt.elseBranch!);
          if (branchReturn != null) {
            final expr = convertExpr(
              branchReturn,
              ruleName: ruleName,
              locals: locals,
              params: paramSet,
              stringParams: localStrings,
              builders: builders,
              builderVarNames: builderVarNames,
              emittedBuilderTopNames: emittedBuilderTopNames,
              extraRules: extraRules,
            );
            return [
              GrammarRule(
                name: ruleName,
                parameters: params,
                expression: expr,
                docComment: docComment,
                type: ruleType,
                generic: ruleGeneric,
              ),
              ...extraRules,
            ];
          }
        }
      } else if (stmt is ReturnStatementNode && stmt.expression != null) {
        final ret = stmt.expression!;
        // Fast path: direct `return builder.build();` uses `ruleName` as the
        // builder's top rule name.
        final directBuilder = _directBuilderBuild(ret, builders);
        if (directBuilder != null &&
            !emittedBuilderTopNames.containsKey(directBuilder)) {
          final effectiveType =
              ruleType ??
              (directBuilder.valueType != null &&
                      directBuilder.valueType != 'Object?'
                  ? directBuilder.valueType
                  : null);
          final emitted = directBuilder.emitRules(
            topRuleName: ruleName,
            outerParams: params,
            docComment: docComment,
            outerType: effectiveType,
            outerGeneric: ruleGeneric,
          );
          return [...emitted, ...extraRules];
        }

        // General path: any `builder.build()` occurrences (single wrapped like
        // `builder.build().end()` or multiple builders in one block) are
        // emitted lazily into `extraRules` and referenced by name.
        final outerExpr = convertExpr(
          ret,
          ruleName: ruleName,
          locals: locals,
          params: paramSet,
          stringParams: localStrings,
          builders: builders,
          builderVarNames: builderVarNames,
          emittedBuilderTopNames: emittedBuilderTopNames,
          extraRules: extraRules,
        );
        var effectiveType = ruleType;
        if (effectiveType == null && builders.length == 1) {
          final single = builders.values.first;
          if (single.valueType != null && single.valueType != 'Object?') {
            effectiveType = single.valueType;
          }
        }
        return [
          GrammarRule(
            name: ruleName,
            parameters: params,
            expression: outerExpr,
            docComment: docComment,
            type: effectiveType,
            generic: ruleGeneric,
          ),
          ...extraRules,
        ];
      }
    }

    diagnostics.add(
      GrammarDiagnostic(
        DiagnosticSeverity.warning,
        'Could not extract a return expression from block body.',
        ruleName: ruleName,
      ),
    );
    return const [];
  }

  ExprBuilderState? _directBuilderBuild(
    ExpressionNode node,
    Map<String, ExprBuilderState> builders,
  ) {
    if (node is ParenthesizedExpressionNode) {
      return _directBuilderBuild(node.expression, builders);
    }
    if (node is InvocationExpressionNode &&
        node.arguments.isEmpty &&
        node.target is PropertyAccessNode) {
      final prop = node.target as PropertyAccessNode;
      if (prop.propertyName == 'build' && prop.target is IdentifierNode) {
        return builders[(prop.target as IdentifierNode).name];
      }
    }
    return null;
  }

  ExpressionNode? _extractSingleReturn(StatementNode stmt) {
    if (stmt is ReturnStatementNode) return stmt.expression;
    if (stmt is BlockStatementNode) {
      for (final s in stmt.statements) {
        if (s is ReturnStatementNode) return s.expression;
      }
    }
    return null;
  }

  bool? _evalBoolCondition(
    ExpressionNode cond,
    Map<String, String> stringParams,
  ) {
    if (cond is ParenthesizedExpressionNode) {
      return _evalBoolCondition(cond.expression, stringParams);
    }
    if (cond is BooleanLiteralNode) return cond.value;
    if (cond is IdentifierNode) return boolConsts[cond.name];
    if (cond is UnaryExpressionNode && cond.operator == '!') {
      final inner = _evalBoolCondition(cond.operand, stringParams);
      return inner == null ? null : !inner;
    }
    // Evaluate `parser.accept(string)` or `RegExp(...).hasMatch(string)`
    // using the actual declared parser or RegExp expression.
    if (cond is InvocationExpressionNode &&
        cond.target is PropertyAccessNode &&
        cond.arguments.length == 1) {
      final prop = cond.target as PropertyAccessNode;
      final argVal = _evalStringSilent(
        cond.arguments.first.value,
        stringParams,
      );
      if (argVal != null) {
        if (prop.propertyName == 'accept') {
          final parser = _evalPredicateParser(prop.target);
          if (parser != null) {
            return parser.accept(argVal);
          }
        } else if (prop.propertyName == 'hasMatch') {
          final regExp = _evalRegExp(prop.target);
          if (regExp != null) {
            return regExp.hasMatch(argVal);
          }
        }
      }
    }
    return null;
  }

  Parser<Object?>? _evalPredicateParser(ExpressionNode target) {
    if (target is IdentifierNode) {
      final name = target.name;
      if (_compiledPredicateCache.containsKey(name)) {
        return _compiledPredicateCache[name];
      }
      final init = fieldInitializers[name];
      if (init == null) {
        _compiledPredicateCache[name] = null;
        return null;
      }
      final compiled = _compileExpressionToParser(init);
      _compiledPredicateCache[name] = compiled;
      return compiled;
    }
    return _compileExpressionToParser(target);
  }

  Parser<Object?>? _compileExpressionToParser(ExpressionNode exprNode) {
    final scratch = DartExprImporter(
      stringConsts: stringConsts,
      intConsts: intConsts,
      boolConsts: boolConsts,
      stringListConsts: stringListConsts,
      fieldInitializers: fieldInitializers,
      petitparserPrefixes: petitparserPrefixes,
      ruleFunctions: const {},
      knownRuleNames: const {},
      memberDocs: const {},
      diagnostics: <GrammarDiagnostic>[],
    );
    final grammarExpr = scratch.convertExpr(exprNode, ruleName: '_predicate');
    if (scratch.diagnostics.isNotEmpty) return null;
    final compiled = compileGrammar(
      GrammarModel(
        name: '_predicate',
        rules: [GrammarRule(name: 'start', expression: grammarExpr)],
      ),
    );
    return compiled.isSafeToRun ? compiled.parser : null;
  }

  RegExp? _evalRegExp(ExpressionNode target) {
    if (target is IdentifierNode) {
      final name = target.name;
      if (_compiledRegExpCache.containsKey(name)) {
        return _compiledRegExpCache[name];
      }
      final init = fieldInitializers[name];
      final regExp = init == null ? null : _evalRegExp(init);
      _compiledRegExpCache[name] = regExp;
      return regExp;
    }
    if (target is InvocationExpressionNode &&
        target.target is IdentifierNode &&
        (target.target as IdentifierNode).name == 'RegExp' &&
        target.arguments.isNotEmpty) {
      final pat = _evalStringSilent(target.arguments.first.value, const {});
      if (pat == null) return null;
      bool namedBool(String key, bool fallback) {
        for (final arg in target.arguments) {
          if (arg.name == key && arg.value is BooleanLiteralNode) {
            return (arg.value as BooleanLiteralNode).value;
          }
        }
        return fallback;
      }

      try {
        return RegExp(
          pat,
          caseSensitive: namedBool('caseSensitive', true),
          multiLine: namedBool('multiLine', false),
          dotAll: namedBool('dotAll', false),
          unicode: namedBool('unicode', false),
        );
      } on FormatException {
        return null;
      }
    }
    return null;
  }

  bool _isExpressionBuilderInit(ExpressionNode init) {
    if (init is InvocationExpressionNode) {
      final target = init.target;
      if (target is IdentifierNode) {
        return target.name == 'ExpressionBuilder';
      }
      if (target is PropertyAccessNode &&
          target.target is IdentifierNode &&
          petitparserPrefixes.contains(
            (target.target as IdentifierNode).name,
          )) {
        return target.propertyName == 'ExpressionBuilder';
      }
    }
    return false;
  }

  ExprBuilderState? _extractGroupOwner(
    ExpressionNode node,
    Map<String, ExprBuilderState> builders,
  ) {
    if (node is InvocationExpressionNode && node.target is PropertyAccessNode) {
      final prop = node.target as PropertyAccessNode;
      if (prop.propertyName == 'group' && prop.target is IdentifierNode) {
        return builders[(prop.target as IdentifierNode).name];
      }
    }
    return null;
  }

  void _tryApplyBuilderStatement(
    ExpressionNode expr, {
    required Map<String, ExprBuilderState> builders,
    required Map<ExprBuilderState, String> builderVarNames,
    required Map<ExprBuilderState, String> emittedBuilderTopNames,
    required Map<String, (ExprBuilderState, ExprGroupState)> groupVars,
    required String ruleName,
    required Map<String, GrammarExpr> locals,
    required Set<String> params,
    required Map<String, String> stringParams,
    required List<GrammarRule> extraRules,
  }) {
    if (expr is CascadeExpressionNode) {
      final (rootTarget, allSections) = _flattenCascade(expr);
      if (rootTarget is IdentifierNode) {
        final targetName = rootTarget.name;
        final builder = builders[targetName];
        if (builder != null) {
          for (final section in allSections) {
            _applyBuilderSection(
              section,
              builder: builder,
              group: null,
              ruleName: ruleName,
              locals: locals,
              params: params,
              stringParams: stringParams,
              builders: builders,
              builderVarNames: builderVarNames,
              emittedBuilderTopNames: emittedBuilderTopNames,
              extraRules: extraRules,
            );
          }
          return;
        }
        final groupEntry = groupVars[targetName];
        if (groupEntry != null) {
          final (ownerBuilder, group) = groupEntry;
          for (final section in allSections) {
            _applyBuilderSection(
              section,
              builder: ownerBuilder,
              group: group,
              ruleName: ruleName,
              locals: locals,
              params: params,
              stringParams: stringParams,
              builders: builders,
              builderVarNames: builderVarNames,
              emittedBuilderTopNames: emittedBuilderTopNames,
              extraRules: extraRules,
            );
          }
          return;
        }
      }

      final builder = _extractGroupOwner(rootTarget, builders);
      if (builder != null) {
        final group = ExprGroupState();
        for (final section in allSections) {
          _applyBuilderSection(
            section,
            builder: builder,
            group: group,
            ruleName: ruleName,
            locals: locals,
            params: params,
            stringParams: stringParams,
            builders: builders,
            builderVarNames: builderVarNames,
            emittedBuilderTopNames: emittedBuilderTopNames,
            extraRules: extraRules,
          );
        }
        builder.groups.add(group);
        return;
      }
    }

    if (expr is InvocationExpressionNode && expr.target is PropertyAccessNode) {
      final prop = expr.target as PropertyAccessNode;
      if (prop.target is IdentifierNode) {
        final targetName = (prop.target as IdentifierNode).name;
        final builder = builders[targetName];
        if (builder != null) {
          _applyBuilderSection(
            expr,
            builder: builder,
            group: null,
            ruleName: ruleName,
            locals: locals,
            params: params,
            stringParams: stringParams,
            builders: builders,
            builderVarNames: builderVarNames,
            emittedBuilderTopNames: emittedBuilderTopNames,
            extraRules: extraRules,
          );
          return;
        }
        final groupEntry = groupVars[targetName];
        if (groupEntry != null) {
          final (ownerBuilder, group) = groupEntry;
          _applyBuilderSection(
            expr,
            builder: ownerBuilder,
            group: group,
            ruleName: ruleName,
            locals: locals,
            params: params,
            stringParams: stringParams,
            builders: builders,
            builderVarNames: builderVarNames,
            emittedBuilderTopNames: emittedBuilderTopNames,
            extraRules: extraRules,
          );
          return;
        }
      }
      final ownerBuilder = _extractGroupOwner(prop.target, builders);
      if (ownerBuilder != null) {
        final group = ExprGroupState();
        _applyBuilderSection(
          expr,
          builder: ownerBuilder,
          group: group,
          ruleName: ruleName,
          locals: locals,
          params: params,
          stringParams: stringParams,
          builders: builders,
          builderVarNames: builderVarNames,
          emittedBuilderTopNames: emittedBuilderTopNames,
          extraRules: extraRules,
        );
        ownerBuilder.groups.add(group);
      }
    }
  }

  (ExpressionNode, List<ExpressionNode>) _flattenCascade(
    CascadeExpressionNode node,
  ) {
    final sections = <ExpressionNode>[];
    ExpressionNode current = node;
    while (current is CascadeExpressionNode) {
      sections.insertAll(0, current.cascadeSections);
      current = current.target;
    }
    return (current, sections);
  }

  void _applyBuilderSection(
    ExpressionNode section, {
    required ExprBuilderState builder,
    required ExprGroupState? group,
    required String ruleName,
    required Map<String, GrammarExpr> locals,
    required Set<String> params,
    required Map<String, String> stringParams,
    required Map<String, ExprBuilderState> builders,
    required Map<ExprBuilderState, String> builderVarNames,
    required Map<ExprBuilderState, String> emittedBuilderTopNames,
    required List<GrammarRule> extraRules,
  }) {
    if (section is! InvocationExpressionNode) return;
    final sectionTarget = section.target;
    final methodName = switch (sectionTarget) {
      PropertyAccessNode(:final propertyName) => propertyName,
      IdentifierNode(:final name) => name,
      _ => null,
    };
    if (methodName == null) return;

    if (methodName == 'optional') {
      if (group != null) {
        group.isOptional = true;
        if (section.arguments.isNotEmpty) {
          group.optionalDefault = section.arguments.first.value;
        }
      }
      return;
    }

    if (section.arguments.isEmpty) return;

    GrammarExpr sub(ExpressionNode node) => convertExpr(
      node,
      ruleName: ruleName,
      locals: locals,
      params: params,
      stringParams: stringParams,
      builders: builders,
      builderVarNames: builderVarNames,
      emittedBuilderTopNames: emittedBuilderTopNames,
      extraRules: extraRules,
    );

    final firstArg = sub(section.arguments.first.value);
    switch (methodName) {
      case 'primitive':
        builder.primitives.add(firstArg);
      case 'wrapper':
        if (section.arguments.length >= 2) {
          final rightArg = sub(section.arguments[1].value);
          final actionNode = section.arguments.length >= 3
              ? section.arguments[2].value
              : null;
          builder.wrappers.add((firstArg, rightArg, actionNode));
        }
      case 'prefix':
        final actionNode = section.arguments.length >= 2
            ? section.arguments[1].value
            : null;
        (group ?? _ensureGroup(builder)).prefixes.add((firstArg, actionNode));
      case 'postfix':
        final actionNode = section.arguments.length >= 2
            ? section.arguments[1].value
            : null;
        (group ?? _ensureGroup(builder)).postfixes.add((firstArg, actionNode));
      case 'left':
        final actionNode = section.arguments.length >= 2
            ? section.arguments[1].value
            : null;
        (group ?? _ensureGroup(builder)).leftOps.add((firstArg, actionNode));
      case 'right':
        final actionNode = section.arguments.length >= 2
            ? section.arguments[1].value
            : null;
        (group ?? _ensureGroup(builder)).rightOps.add((firstArg, actionNode));
    }
  }

  ExprGroupState _ensureGroup(ExprBuilderState builder) {
    final g = ExprGroupState();
    builder.groups.add(g);
    return g;
  }

  /// Converts a Dart [ExpressionNode] into a [GrammarExpr].
  GrammarExpr convertExpr(
    ExpressionNode node, {
    required String ruleName,
    Map<String, GrammarExpr> locals = const {},
    Set<String> params = const {},
    Map<String, String> stringParams = const {},
    Map<String, ExprBuilderState> builders = const {},
    Map<ExprBuilderState, String> builderVarNames = const {},
    Map<ExprBuilderState, String>? emittedBuilderTopNames,
    List<GrammarRule>? extraRules,
    int inlineDepth = 0,
  }) {
    GrammarExpr sub(ExpressionNode child) => convertExpr(
      child,
      ruleName: ruleName,
      locals: locals,
      params: params,
      stringParams: stringParams,
      builders: builders,
      builderVarNames: builderVarNames,
      emittedBuilderTopNames: emittedBuilderTopNames,
      extraRules: extraRules,
      inlineDepth: inlineDepth,
    );

    switch (node) {
      case ParenthesizedExpressionNode(:final expression):
        return sub(expression);

      case StringLiteralNode():
        return StringLiteralExpr(decodeDartString(node));

      case PropertyAccessNode(:final target, :final propertyName):
        // Handle `builder.loopback`.
        if (target is IdentifierNode &&
            propertyName == 'loopback' &&
            builders.containsKey(target.name)) {
          return RefExpr(builders[target.name]!.placeholder);
        }
        // Handle `indent.same`, `indent.increase`, `indent.decrease`.
        if (target is IdentifierNode &&
            target.name == 'indent' &&
            (propertyName == 'same' ||
                propertyName == 'increase' ||
                propertyName == 'decrease')) {
          indentSimplifications++;
          return CommentExpr(
            const BuiltinCharExpr(BuiltinChar.epsilon),
            'indent.$propertyName',
          );
        }
        // Handle `this.fieldName`.
        if (target is ThisExpressionNode &&
            knownRuleNames.contains(propertyName)) {
          return RefExpr(propertyName);
        }
        diagnostics.add(
          GrammarDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported property access "$node"; substituted any().',
            ruleName: ruleName,
          ),
        );
        return const BuiltinCharExpr(BuiltinChar.any);

      case IdentifierNode(:final name):
        final local = locals[name];
        if (local != null) return local;
        final strVal = stringParams[name];
        if (strVal != null) return StringLiteralExpr(strVal);
        if (params.contains(name)) return RefExpr(name);
        if (knownRuleNames.contains(name)) return RefExpr(name);
        diagnostics.add(
          GrammarDiagnostic(
            DiagnosticSeverity.warning,
            'Unrecognized identifier "$name"; substituted any().',
            ruleName: ruleName,
          ),
        );
        return const BuiltinCharExpr(BuiltinChar.any);

      case ConditionalExpressionNode(
        :final condition,
        :final thenExpression,
        :final elseExpression,
      ):
        final cond = _evalBoolCondition(condition, stringParams);
        if (cond == true) return sub(thenExpression);
        if (cond == false) return sub(elseExpression);
        return sub(thenExpression);

      case SwitchExpressionNode(:final expression, :final cases):
        return _convertSwitchExpr(
          expression,
          cases,
          ruleName: ruleName,
          locals: locals,
          params: params,
          stringParams: stringParams,
          builders: builders,
          builderVarNames: builderVarNames,
          emittedBuilderTopNames: emittedBuilderTopNames,
          extraRules: extraRules,
          inlineDepth: inlineDepth,
        );

      case BinaryExpressionNode(:final left, :final operator, :final right):
        final lhs = sub(left);
        final rhs = sub(right);
        if (operator == '|') {
          final items = <GrammarExpr>[
            if (lhs is ChoiceExpr) ...lhs.children else lhs,
            if (rhs is ChoiceExpr) ...rhs.children else rhs,
          ];
          return ChoiceExpr(items);
        }
        if (operator == '&') {
          final items = <GrammarExpr>[
            if (lhs is SequenceExpr) ...lhs.children else lhs,
            if (rhs is SequenceExpr) ...rhs.children else rhs,
          ];
          return SequenceExpr(items);
        }
        diagnostics.add(
          GrammarDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported binary operator "$operator"; substituted left operand.',
            ruleName: ruleName,
          ),
        );
        return lhs;

      case InvocationExpressionNode(
        :final target,
        :final typeArguments,
        :final arguments,
      ):
        if (target is IdentifierNode) {
          return _convertFunctionCall(
            target.name,
            arguments,
            ruleName: ruleName,
            locals: locals,
            params: params,
            stringParams: stringParams,
            builders: builders,
            builderVarNames: builderVarNames,
            emittedBuilderTopNames: emittedBuilderTopNames,
            extraRules: extraRules,
            inlineDepth: inlineDepth,
          );
        }
        if (target is PropertyAccessNode) {
          // Handle `builder.build()` (supports wrapped and multiple builders).
          if (target.propertyName == 'build' &&
              arguments.isEmpty &&
              target.target is IdentifierNode) {
            final builder = builders[(target.target as IdentifierNode).name];
            if (builder != null) {
              final existing = emittedBuilderTopNames?[builder];
              if (existing != null) return RefExpr(existing);
              final varName =
                  builderVarNames[builder] ??
                  (target.target as IdentifierNode).name;
              final topName = builders.length == 1
                  ? '${ruleName}_expr'
                  : '${ruleName}_$varName';
              emittedBuilderTopNames?[builder] = topName;
              extraRules?.addAll(builder.emitRules(topRuleName: topName));
              return RefExpr(topName);
            }
          }
          // Handle prefixed PetitParser imports (e.g. `pp.newline()`).
          if (target.target is IdentifierNode &&
              petitparserPrefixes.contains(
                (target.target as IdentifierNode).name,
              )) {
            return _convertFunctionCall(
              target.propertyName,
              arguments,
              ruleName: ruleName,
              locals: locals,
              params: params,
              stringParams: stringParams,
              builders: builders,
              builderVarNames: builderVarNames,
              emittedBuilderTopNames: emittedBuilderTopNames,
              extraRules: extraRules,
              inlineDepth: inlineDepth,
            );
          }
          // Handle `indent.during(parser)`.
          if (target.target is IdentifierNode &&
              (target.target as IdentifierNode).name == 'indent' &&
              target.propertyName == 'during' &&
              arguments.isNotEmpty) {
            indentSimplifications++;
            return CommentExpr(sub(arguments.first.value), 'indent.during');
          }
          return _convertMethodCall(
            target.target,
            target.propertyName,
            arguments,
            typeArguments: typeArguments,
            ruleName: ruleName,
            locals: locals,
            params: params,
            stringParams: stringParams,
            builders: builders,
            builderVarNames: builderVarNames,
            emittedBuilderTopNames: emittedBuilderTopNames,
            extraRules: extraRules,
            inlineDepth: inlineDepth,
          );
        }
        diagnostics.add(
          GrammarDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported call target "$target"; substituted any().',
            ruleName: ruleName,
          ),
        );
        return const BuiltinCharExpr(BuiltinChar.any);

      default:
        diagnostics.add(
          GrammarDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported Dart expression "$node"; substituted any().',
            ruleName: ruleName,
          ),
        );
        return const BuiltinCharExpr(BuiltinChar.any);
    }
  }

  GrammarExpr _convertSwitchExpr(
    ExpressionNode switched,
    List<SwitchExpressionCaseNode> cases, {
    required String ruleName,
    required Map<String, GrammarExpr> locals,
    required Set<String> params,
    required Map<String, String> stringParams,
    required Map<String, ExprBuilderState> builders,
    required Map<ExprBuilderState, String> builderVarNames,
    required Map<ExprBuilderState, String>? emittedBuilderTopNames,
    required List<GrammarRule>? extraRules,
    required int inlineDepth,
  }) {
    final switchedParam = switched is IdentifierNode ? switched.name : null;
    final switchedStr = switchedParam != null
        ? stringParams[switchedParam]
        : null;

    SwitchExpressionCaseNode? parserCase;
    SwitchExpressionCaseNode? stringCase;
    String? parserVarName;
    String? stringVarName;

    for (final c in cases) {
      if (c.pattern case VariablePatternNode(:final name, :final type)) {
        if (isParserType(type)) {
          parserCase ??= c;
          parserVarName ??= name;
        } else if (type is NamedTypeNode && type.name == 'String') {
          stringCase ??= c;
          stringVarName ??= name;
        }
      }
    }

    if (switchedStr != null && stringCase != null) {
      final nextStrings = <String, String>{
        ...stringParams,
        ?stringVarName: switchedStr,
      };
      return convertExpr(
        stringCase.body,
        ruleName: ruleName,
        locals: locals,
        params: params,
        stringParams: nextStrings,
        builders: builders,
        builderVarNames: builderVarNames,
        emittedBuilderTopNames: emittedBuilderTopNames,
        extraRules: extraRules,
        inlineDepth: inlineDepth,
      );
    }

    if (parserCase != null) {
      final targetExpr = switchedParam != null && params.contains(switchedParam)
          ? RefExpr(switchedParam)
          : (locals[switchedParam] ?? const BuiltinCharExpr(BuiltinChar.any));
      final nextLocals = <String, GrammarExpr>{
        ...locals,
        ?parserVarName: targetExpr,
      };
      return convertExpr(
        parserCase.body,
        ruleName: ruleName,
        locals: nextLocals,
        params: params,
        stringParams: stringParams,
        builders: builders,
        builderVarNames: builderVarNames,
        emittedBuilderTopNames: emittedBuilderTopNames,
        extraRules: extraRules,
        inlineDepth: inlineDepth,
      );
    }

    if (stringCase != null) {
      final targetExpr = switchedParam != null && params.contains(switchedParam)
          ? RefExpr(switchedParam)
          : const BuiltinCharExpr(BuiltinChar.any);
      final nextLocals = <String, GrammarExpr>{
        ...locals,
        ?stringVarName: targetExpr,
      };
      return convertExpr(
        stringCase.body,
        ruleName: ruleName,
        locals: nextLocals,
        params: params,
        stringParams: stringParams,
        builders: builders,
        builderVarNames: builderVarNames,
        emittedBuilderTopNames: emittedBuilderTopNames,
        extraRules: extraRules,
        inlineDepth: inlineDepth,
      );
    }

    diagnostics.add(
      GrammarDiagnostic(
        DiagnosticSeverity.warning,
        'Unsupported switch expression; substituted any().',
        ruleName: ruleName,
      ),
    );
    return const BuiltinCharExpr(BuiltinChar.any);
  }

  bool _namedBool(List<ArgumentNode> arguments, String key) {
    for (final arg in arguments) {
      if (arg.name == key && arg.value is BooleanLiteralNode) {
        return (arg.value as BooleanLiteralNode).value;
      }
    }
    return false;
  }

  GrammarExpr _convertFunctionCall(
    String name,
    List<ArgumentNode> arguments, {
    required String ruleName,
    required Map<String, GrammarExpr> locals,
    required Set<String> params,
    required Map<String, String> stringParams,
    required Map<String, ExprBuilderState> builders,
    required Map<ExprBuilderState, String> builderVarNames,
    required Map<ExprBuilderState, String>? emittedBuilderTopNames,
    required List<GrammarRule>? extraRules,
    required int inlineDepth,
  }) {
    final posArgs = arguments.where((a) => a.name == null).toList();
    ArgumentNode? namedArg(String key) {
      for (final arg in arguments) {
        if (arg.name == key) return arg;
      }
      return null;
    }

    GrammarExpr sub(ExpressionNode child) => convertExpr(
      child,
      ruleName: ruleName,
      locals: locals,
      params: params,
      stringParams: stringParams,
      builders: builders,
      builderVarNames: builderVarNames,
      emittedBuilderTopNames: emittedBuilderTopNames,
      extraRules: extraRules,
      inlineDepth: inlineDepth,
    );

    switch (name) {
      case 'ref0':
      case 'ref1':
      case 'ref2':
      case 'ref3':
      case 'ref4':
      case 'ref5':
      case 'ref6':
      case 'ref7':
      case 'ref8':
      case 'ref9':
        if (posArgs.isEmpty) {
          return const RefExpr('unknown');
        }
        final targetName = _extractRuleRefName(posArgs.first.value);
        if (targetName == null) {
          diagnostics.add(
            GrammarDiagnostic(
              DiagnosticSeverity.warning,
              'Dynamic reference in $name(...); substituted any().',
              ruleName: ruleName,
            ),
          );
          return const BuiltinCharExpr(BuiltinChar.any);
        }
        return _buildRuleInvocation(
          targetName,
          posArgs.skip(1).toList(),
          ruleName: ruleName,
          locals: locals,
          params: params,
          stringParams: stringParams,
          builders: builders,
          builderVarNames: builderVarNames,
          emittedBuilderTopNames: emittedBuilderTopNames,
          extraRules: extraRules,
          inlineDepth: inlineDepth,
        );

      case 'seq2':
      case 'seq3':
      case 'seq4':
      case 'seq5':
      case 'seq6':
      case 'seq7':
      case 'seq8':
      case 'seq9':
        return SequenceExpr([for (final arg in posArgs) sub(arg.value)]);

      case 'char':
        if (posArgs.isEmpty) return const BuiltinCharExpr(BuiltinChar.any);
        final ignoreCase = _namedBool(arguments, 'ignoreCase');
        final str = _evalString(
          posArgs.first.value,
          ruleName: ruleName,
          stringParams: stringParams,
        );
        if (str != null) {
          return StringLiteralExpr(str, ignoreCase: ignoreCase);
        }
        return const BuiltinCharExpr(BuiltinChar.any);

      case 'string':
        if (posArgs.isEmpty) return const StringLiteralExpr('');
        final argNode = posArgs.first.value;
        final ignoreCase = _namedBool(arguments, 'ignoreCase');
        final str = _evalStringSilent(argNode, stringParams);
        if (str != null) {
          return StringLiteralExpr(str, ignoreCase: ignoreCase);
        }
        if (argNode is IdentifierNode && params.contains(argNode.name)) {
          return RefExpr(argNode.name);
        }
        final evaled = _evalString(
          argNode,
          ruleName: ruleName,
          stringParams: stringParams,
        );
        if (evaled != null) {
          return StringLiteralExpr(evaled, ignoreCase: ignoreCase);
        }
        return const BuiltinCharExpr(BuiltinChar.any);

      case 'pattern':
        if (posArgs.isEmpty) return const BuiltinCharExpr(BuiltinChar.any);
        final pat = _evalString(
          posArgs.first.value,
          ruleName: ruleName,
          stringParams: stringParams,
        );
        if (pat != null) {
          if (pat.isEmpty) return const FailureExpr('empty pattern');
          final ignoreCase = _namedBool(arguments, 'ignoreCase');
          final effectivePat = ignoreCase ? expandPatternIgnoreCase(pat) : pat;
          return CharClassExpr(escapePatternForPeg(effectivePat));
        }
        return const BuiltinCharExpr(BuiltinChar.any);

      case 'anyOf':
        if (posArgs.isEmpty) return const BuiltinCharExpr(BuiltinChar.any);
        final chars = _evalString(
          posArgs.first.value,
          ruleName: ruleName,
          stringParams: stringParams,
        );
        if (chars != null) {
          return buildAnyOfExpr(
            chars,
            ignoreCase: _namedBool(arguments, 'ignoreCase'),
            unicode: _namedBool(arguments, 'unicode'),
          );
        }
        return const BuiltinCharExpr(BuiltinChar.any);

      case 'noneOf':
        if (posArgs.isEmpty) return const BuiltinCharExpr(BuiltinChar.any);
        final chars = _evalString(
          posArgs.first.value,
          ruleName: ruleName,
          stringParams: stringParams,
        );
        if (chars != null) {
          return buildNoneOfExpr(
            chars,
            ignoreCase: _namedBool(arguments, 'ignoreCase'),
            unicode: _namedBool(arguments, 'unicode'),
          );
        }
        return const BuiltinCharExpr(BuiltinChar.any);

      case 'range':
        if (posArgs.length >= 2) {
          final start = _evalString(
            posArgs[0].value,
            ruleName: ruleName,
            stringParams: stringParams,
          );
          final stop = _evalString(
            posArgs[1].value,
            ruleName: ruleName,
            stringParams: stringParams,
          );
          if (start != null && stop != null) {
            return buildRangeExpr(
              start,
              stop,
              ignoreCase: _namedBool(arguments, 'ignoreCase'),
              unicode: _namedBool(arguments, 'unicode'),
            );
          }
        }
        return const BuiltinCharExpr(BuiltinChar.any);

      case 'any':
        return const BuiltinCharExpr(BuiltinChar.any);
      case 'digit':
        return const BuiltinCharExpr(BuiltinChar.digit);
      case 'letter':
        return const BuiltinCharExpr(BuiltinChar.letter);
      case 'word':
        return const BuiltinCharExpr(BuiltinChar.word);
      case 'whitespace':
        return const BuiltinCharExpr(BuiltinChar.whitespace);
      case 'uppercase':
        return const BuiltinCharExpr(BuiltinChar.uppercase);
      case 'lowercase':
        return const BuiltinCharExpr(BuiltinChar.lowercase);
      case 'newline':
        return const BuiltinCharExpr(BuiltinChar.newline);
      case 'endOfInput':
        return const BuiltinCharExpr(BuiltinChar.eof);
      case 'epsilon':
        return const BuiltinCharExpr(BuiltinChar.epsilon);
      case 'epsilonWith':
        final valNode = posArgs.firstOrNull?.value;
        if (valNode == null) return const BuiltinCharExpr(BuiltinChar.epsilon);
        return ActionExpr(
          const BuiltinCharExpr(BuiltinChar.epsilon),
          ActionKind.constant,
          printDartExpression(valNode),
        );
      case 'position':
        return const BuiltinCharExpr(BuiltinChar.position);

      case 'failure':
        final msgNode =
            namedArg('message')?.value ?? posArgs.firstOrNull?.value;
        final msg = msgNode == null
            ? 'failure'
            : (_evalStringSilent(msgNode, stringParams) ?? 'failure');
        return FailureExpr(msg);

      default:
        if (ruleFunctions.containsKey(name) || knownRuleNames.contains(name)) {
          return _buildRuleInvocation(
            name,
            arguments,
            ruleName: ruleName,
            locals: locals,
            params: params,
            stringParams: stringParams,
            builders: builders,
            builderVarNames: builderVarNames,
            emittedBuilderTopNames: emittedBuilderTopNames,
            extraRules: extraRules,
            inlineDepth: inlineDepth,
          );
        }
        diagnostics.add(
          GrammarDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported function "$name(...)"; substituted any().',
            ruleName: ruleName,
          ),
        );
        return const BuiltinCharExpr(BuiltinChar.any);
    }
  }

  bool _hasPolymorphicStringSwitch(FunctionDeclarationNode fn) {
    final body = fn.body;
    if (body is! ExpressionFunctionBodyNode) return false;
    final expr = body.expression;
    if (expr is! SwitchExpressionNode) return false;
    final switched = expr.expression;
    if (switched is! IdentifierNode) return false;
    if (!fn.parameters.any((p) => p.name == switched.name)) return false;
    var hasStringCase = false;
    var hasParserCase = false;
    for (final c in expr.cases) {
      if (c.pattern case VariablePatternNode(:final type)) {
        if (isParserType(type)) {
          hasParserCase = true;
        } else if (type is NamedTypeNode && type.name == 'String') {
          hasStringCase = true;
        }
      }
    }
    return hasStringCase && hasParserCase;
  }

  GrammarExpr _buildRuleInvocation(
    String targetName,
    List<ArgumentNode> arguments, {
    required String ruleName,
    required Map<String, GrammarExpr> locals,
    required Set<String> params,
    required Map<String, String> stringParams,
    required Map<String, ExprBuilderState> builders,
    required Map<ExprBuilderState, String> builderVarNames,
    required Map<ExprBuilderState, String>? emittedBuilderTopNames,
    required List<GrammarRule>? extraRules,
    required int inlineDepth,
  }) {
    final targetFn = ruleFunctions[targetName];
    if (targetFn != null &&
        inlineDepth < 8 &&
        (needsStringSpecialization(targetFn) ||
            (_hasPolymorphicStringSwitch(targetFn) &&
                arguments.any(
                  (a) => _evalStringSilent(a.value, stringParams) != null,
                )))) {
      final specialized = _trySpecializeHelper(
        targetFn,
        arguments,
        callerRule: ruleName,
        callerLocals: locals,
        callerParams: params,
        callerStringParams: stringParams,
        builders: builders,
        builderVarNames: builderVarNames,
        emittedBuilderTopNames: emittedBuilderTopNames,
        extraRules: extraRules,
        inlineDepth: inlineDepth + 1,
      );
      if (specialized != null) return specialized;
    }

    final argNodes = [for (final a in arguments) a.value];
    final expectedArity = targetFn == null
        ? argNodes.length
        : effectiveParams(targetFn).length;
    final usedArgs = argNodes.length > expectedArity
        ? argNodes.sublist(0, expectedArity)
        : argNodes;

    final refArgs = [
      for (final arg in usedArgs)
        convertExpr(
          arg,
          ruleName: ruleName,
          locals: locals,
          params: params,
          stringParams: stringParams,
          builders: builders,
          builderVarNames: builderVarNames,
          emittedBuilderTopNames: emittedBuilderTopNames,
          extraRules: extraRules,
          inlineDepth: inlineDepth,
        ),
    ];
    return RefExpr(targetName, arguments: refArgs);
  }

  GrammarExpr? _trySpecializeHelper(
    FunctionDeclarationNode fn,
    List<ArgumentNode> arguments, {
    required String callerRule,
    required Map<String, GrammarExpr> callerLocals,
    required Set<String> callerParams,
    required Map<String, String> callerStringParams,
    required Map<String, ExprBuilderState> builders,
    required Map<ExprBuilderState, String> builderVarNames,
    required Map<ExprBuilderState, String>? emittedBuilderTopNames,
    required List<GrammarRule>? extraRules,
    required int inlineDepth,
  }) {
    final nextLocals = <String, GrammarExpr>{};
    final nextStrings = <String, String>{};
    final positionalArgs = [
      for (final a in arguments)
        if (a.name == null) a.value,
    ];
    final namedArgs = <String, ExpressionNode>{
      for (final a in arguments)
        if (a.name != null) a.name!: a.value,
    };

    var posIdx = 0;
    for (var i = 0; i < fn.parameters.length; i++) {
      final param = fn.parameters[i];
      if (_isOptionalDiagnosticParam(param, i, fn.parameters.length)) {
        if (!param.isNamed) posIdx++;
        continue;
      }
      final ExpressionNode? argNode;
      if (param.isNamed) {
        argNode = namedArgs[param.name] ?? param.defaultValue;
      } else {
        argNode = posIdx < positionalArgs.length
            ? positionalArgs[posIdx++]
            : param.defaultValue;
      }
      if (argNode == null) continue;
      final typeName = param.type is NamedTypeNode
          ? (param.type as NamedTypeNode).name
          : null;
      if (typeName == 'int' || typeName == 'double' || typeName == 'bool') {
        continue;
      }
      final strVal = _evalStringSilent(argNode, callerStringParams);
      if (strVal != null &&
          (typeName == 'String' ||
              typeName == 'Object' ||
              typeName == 'dynamic')) {
        nextStrings[param.name] = strVal;
      } else {
        nextLocals[param.name] = convertExpr(
          argNode,
          ruleName: callerRule,
          locals: callerLocals,
          params: callerParams,
          stringParams: callerStringParams,
          builders: builders,
          builderVarNames: builderVarNames,
          emittedBuilderTopNames: emittedBuilderTopNames,
          extraRules: extraRules,
          inlineDepth: inlineDepth,
        );
      }
    }

    final body = fn.body;
    if (body is ExpressionFunctionBodyNode) {
      return convertExpr(
        body.expression,
        ruleName: callerRule,
        locals: nextLocals,
        params: const {},
        stringParams: nextStrings,
        builders: builders,
        builderVarNames: builderVarNames,
        emittedBuilderTopNames: emittedBuilderTopNames,
        extraRules: extraRules,
        inlineDepth: inlineDepth,
      );
    }
    if (body is BlockFunctionBodyNode) {
      final rules = _importBlockBody(
        ruleName: callerRule,
        params: const [],
        block: body.block,
        initialLocals: nextLocals,
        stringParams: nextStrings,
      );
      if (rules.isNotEmpty) {
        return rules.first.expression;
      }
    }
    return null;
  }

  GrammarExpr _convertMethodCall(
    ExpressionNode receiver,
    String method,
    List<ArgumentNode> arguments, {
    List<TypeNode> typeArguments = const [],
    required String ruleName,
    required Map<String, GrammarExpr> locals,
    required Set<String> params,
    required Map<String, String> stringParams,
    required Map<String, ExprBuilderState> builders,
    required Map<ExprBuilderState, String> builderVarNames,
    required Map<ExprBuilderState, String>? emittedBuilderTopNames,
    required List<GrammarRule>? extraRules,
    required int inlineDepth,
  }) {
    final posArgs = arguments.where((a) => a.name == null).toList();
    ArgumentNode? namedArg(String key) {
      for (final arg in arguments) {
        if (arg.name == key) return arg;
      }
      return null;
    }

    GrammarExpr sub(ExpressionNode child) => convertExpr(
      child,
      ruleName: ruleName,
      locals: locals,
      params: params,
      stringParams: stringParams,
      builders: builders,
      builderVarNames: builderVarNames,
      emittedBuilderTopNames: emittedBuilderTopNames,
      extraRules: extraRules,
      inlineDepth: inlineDepth,
    );

    if (method == 'toParser') {
      final ignoreCase = _namedBool(arguments, 'ignoreCase');
      final str = _evalStringSilent(receiver, stringParams);
      if (str != null) {
        return StringLiteralExpr(str, ignoreCase: ignoreCase);
      }
      return sub(receiver);
    }

    if (method == 'toChoiceParser') {
      if (receiver is CollectionLiteralNode) {
        return ChoiceExpr(
          _convertCollection(
            receiver,
            ruleName,
            locals,
            params,
            stringParams,
            builders,
            builderVarNames,
            emittedBuilderTopNames,
            extraRules,
            inlineDepth,
          ),
        );
      }
      var choiceSource = receiver;
      if (choiceSource is InvocationExpressionNode &&
          choiceSource.target is PropertyAccessNode &&
          (choiceSource.target as PropertyAccessNode).propertyName ==
              'toList' &&
          choiceSource.arguments.isEmpty) {
        choiceSource = (choiceSource.target as PropertyAccessNode).target;
      }
      if (choiceSource is InvocationExpressionNode &&
          choiceSource.target is PropertyAccessNode &&
          (choiceSource.target as PropertyAccessNode).propertyName == 'map' &&
          choiceSource.arguments.length == 1) {
        final mapTarget = (choiceSource.target as PropertyAccessNode).target;
        final mapper = choiceSource.arguments.first.value;
        final items = _evalStringList(mapTarget);
        if (items != null &&
            mapper is IdentifierNode &&
            (mapper.name == 'string' || mapper.name == 'char')) {
          return ChoiceExpr([
            for (final item in items) StringLiteralExpr(item),
          ]);
        }
      }
    }
    if (method == 'toSequenceParser') {
      if (receiver is CollectionLiteralNode) {
        return SequenceExpr(
          _convertCollection(
            receiver,
            ruleName,
            locals,
            params,
            stringParams,
            builders,
            builderVarNames,
            emittedBuilderTopNames,
            extraRules,
            inlineDepth,
          ),
        );
      }
      if (receiver is RecordLiteralNode) {
        return SequenceExpr([
          for (final field in receiver.fields) sub(field.value),
        ]);
      }
    }

    final base = sub(receiver);

    switch (method) {
      case 'star':
        return RepeatExpr(base, 0, null);
      case 'starString':
        final msgNode = namedArg('message')?.value;
        return RepeatExpr(
          base,
          0,
          null,
          asString: true,
          message: msgNode == null
              ? null
              : _evalStringSilent(msgNode, stringParams),
        );
      case 'plus':
        return RepeatExpr(base, 1, null);
      case 'plusString':
        final msgNode = namedArg('message')?.value;
        return RepeatExpr(
          base,
          1,
          null,
          asString: true,
          message: msgNode == null
              ? null
              : _evalStringSilent(msgNode, stringParams),
        );
      case 'optional':
        return OptionalExpr(base);
      case 'optionalWith':
        final defaultNode = posArgs.firstOrNull?.value;
        if (defaultNode == null) return OptionalExpr(base);
        return ActionExpr(
          OptionalExpr(base),
          ActionKind.map,
          formatDefaultValueMap(defaultNode),
        );
      case 'times':
        final count = posArgs.isEmpty
            ? 1
            : (_evalInt(posArgs.first.value, ruleName: ruleName) ?? 1);
        return RepeatExpr(base, count, count);
      case 'timesString':
        final count = posArgs.isEmpty
            ? 1
            : (_evalInt(posArgs.first.value, ruleName: ruleName) ?? 1);
        final msgNode = namedArg('message')?.value;
        return RepeatExpr(
          base,
          count,
          count,
          asString: true,
          message: msgNode == null
              ? null
              : _evalStringSilent(msgNode, stringParams),
        );
      case 'repeat':
        final min = posArgs.isEmpty
            ? 0
            : (_evalInt(posArgs.first.value, ruleName: ruleName) ?? 0);
        final max = posArgs.length < 2
            ? min
            : _evalIntOrUnbounded(posArgs[1].value, ruleName: ruleName);
        return RepeatExpr(base, min, max);
      case 'repeatString':
        final min = posArgs.isEmpty
            ? 0
            : (_evalInt(posArgs.first.value, ruleName: ruleName) ?? 0);
        final max = posArgs.length < 2
            ? min
            : _evalIntOrUnbounded(posArgs[1].value, ruleName: ruleName);
        final msgNode = namedArg('message')?.value;
        return RepeatExpr(
          base,
          min,
          max,
          asString: true,
          message: msgNode == null
              ? null
              : _evalStringSilent(msgNode, stringParams),
        );
      case 'starLazy':
        final limit = posArgs.isEmpty ? null : sub(posArgs.first.value);
        return RepeatExpr(base, 0, null, mode: RepeatMode.lazy, limit: limit);
      case 'plusLazy':
        final limit = posArgs.isEmpty ? null : sub(posArgs.first.value);
        return RepeatExpr(base, 1, null, mode: RepeatMode.lazy, limit: limit);
      case 'repeatLazy':
        final limit = posArgs.isEmpty ? null : sub(posArgs.first.value);
        final min = posArgs.length < 2
            ? 0
            : (_evalInt(posArgs[1].value, ruleName: ruleName) ?? 0);
        final max = posArgs.length < 3
            ? null
            : _evalIntOrUnbounded(posArgs[2].value, ruleName: ruleName);
        return RepeatExpr(base, min, max, mode: RepeatMode.lazy, limit: limit);
      case 'starGreedy':
        final limit = posArgs.isEmpty ? null : sub(posArgs.first.value);
        return RepeatExpr(base, 0, null, mode: RepeatMode.greedy, limit: limit);
      case 'plusGreedy':
        final limit = posArgs.isEmpty ? null : sub(posArgs.first.value);
        return RepeatExpr(base, 1, null, mode: RepeatMode.greedy, limit: limit);
      case 'repeatGreedy':
        final limit = posArgs.isEmpty ? null : sub(posArgs.first.value);
        final min = posArgs.length < 2
            ? 0
            : (_evalInt(posArgs[1].value, ruleName: ruleName) ?? 0);
        final max = posArgs.length < 3
            ? null
            : _evalIntOrUnbounded(posArgs[2].value, ruleName: ruleName);
        return RepeatExpr(
          base,
          min,
          max,
          mode: RepeatMode.greedy,
          limit: limit,
        );
      case 'starSeparated':
        final sep = posArgs.isEmpty
            ? const StringLiteralExpr(',')
            : sub(posArgs.first.value);
        return SeparatedExpr(base, sep, min: 0);
      case 'plusSeparated':
        final sep = posArgs.isEmpty
            ? const StringLiteralExpr(',')
            : sub(posArgs.first.value);
        return SeparatedExpr(base, sep, min: 1);
      case 'repeatSeparated':
        final sep = posArgs.isEmpty
            ? const StringLiteralExpr(',')
            : sub(posArgs.first.value);
        final min = posArgs.length < 2
            ? 0
            : (_evalInt(posArgs[1].value, ruleName: ruleName) ?? 0);
        final max = posArgs.length < 3
            ? null
            : _evalIntOrUnbounded(posArgs[2].value, ruleName: ruleName);
        return SeparatedExpr(base, sep, min: min, max: max);
      case 'trim':
        final before =
            posArgs.isNotEmpty && posArgs[0].value is! NullLiteralNode
            ? sub(posArgs[0].value)
            : null;
        final after = posArgs.length >= 2
            ? (posArgs[1].value is NullLiteralNode
                  ? null
                  : sub(posArgs[1].value))
            : before;
        return ModifierExpr(
          base,
          GrammarModifier.trim,
          before: before,
          after: after,
        );
      case 'flatten':
        final msgNode =
            namedArg('message')?.value ?? posArgs.firstOrNull?.value;
        final msg = msgNode == null
            ? null
            : _evalStringSilent(msgNode, stringParams);
        return ModifierExpr(base, GrammarModifier.flatten, message: msg);
      case 'token':
        return ModifierExpr(base, GrammarModifier.token);
      case 'end':
        final msgNode =
            namedArg('message')?.value ?? posArgs.firstOrNull?.value;
        final msg = msgNode == null
            ? null
            : _evalStringSilent(msgNode, stringParams);
        return ModifierExpr(base, GrammarModifier.end, message: msg);
      case 'skip':
        final beforeNode = namedArg('before')?.value;
        final afterNode = namedArg('after')?.value;
        return ModifierExpr(
          base,
          GrammarModifier.skip,
          before: beforeNode == null ? null : sub(beforeNode),
          after: afterNode == null ? null : sub(afterNode),
        );
      case 'labeled':
        final label = posArgs.isEmpty
            ? null
            : _evalStringSilent(posArgs.first.value, stringParams);
        return ModifierExpr(base, GrammarModifier.label, label: label);
      case 'and':
        return LookaheadExpr(base, positive: true);
      case 'not':
        return LookaheadExpr(base, positive: false);
      case 'neg':
        if (base is StringLiteralExpr &&
            base.value.length == 1 &&
            !base.ignoreCase) {
          return CharClassExpr('^${escapeCharClassString(base.value)}');
        }
        return ModifierExpr(
          const BuiltinCharExpr(BuiltinChar.any),
          GrammarModifier.skip,
          before: LookaheadExpr(base, positive: false),
        );
      case 'then':
      case 'seq':
        if (posArgs.isEmpty) return base;
        final next = sub(posArgs.first.value);
        return SequenceExpr([
          if (base is SequenceExpr) ...base.children else base,
          next,
        ]);
      case 'or':
        if (posArgs.isEmpty) return base;
        final next = sub(posArgs.first.value);
        return ChoiceExpr([
          if (base is ChoiceExpr) ...base.children else base,
          next,
        ]);
      case 'pick':
        final idxNode = posArgs.firstOrNull?.value;
        final idx = idxNode == null
            ? null
            : _evalInt(idxNode, ruleName: ruleName);
        if (idx != null) return PickExpr(base, idx);
        return base;
      case 'permute':
        final indexes = _evalIntList(
          posArgs.firstOrNull?.value,
          ruleName: ruleName,
        );
        if (indexes != null && indexes.isNotEmpty) {
          return PermuteExpr(base, indexes);
        }
        return base;
      case 'where':
        final predNode = posArgs.firstOrNull?.value;
        final kwGuard = _tryBuildKeywordExclusionGuard(predNode);
        final msgNode = namedArg('message')?.value;
        final msg = msgNode == null
            ? null
            : _evalStringSilent(msgNode, stringParams);
        final guarded = kwGuard == null
            ? base
            : ModifierExpr(base, GrammarModifier.skip, before: kwGuard);
        if (predNode == null) return guarded;
        return ActionExpr(
          guarded,
          ActionKind.where,
          printDartExpression(predNode),
          message: msg,
        );
      case 'map':
        final fnNode = posArgs.firstOrNull?.value;
        if (fnNode == null) return base;
        return ActionExpr(base, ActionKind.map, printDartExpression(fnNode));
      case 'map2':
      case 'map3':
      case 'map4':
      case 'map5':
      case 'map6':
      case 'map7':
      case 'map8':
      case 'map9':
        final fnNode = posArgs.firstOrNull?.value;
        if (fnNode == null) return base;
        final expectedArity = int.parse(method.substring(3));
        final printed = printDartExpression(fnNode);
        final inferredFromLambda =
            inferDartLambdaArity(printed) == expectedArity;
        return ActionExpr(
          base,
          ActionKind.map,
          printed,
          arity: inferredFromLambda ? null : expectedArity,
        );
      case 'cast':
        final castType = typeArguments.isNotEmpty
            ? printDartType(typeArguments.first)
            : 'Object?';
        return ActionExpr(base, ActionKind.cast, castType);
      case 'castList':
        final elemType = typeArguments.isNotEmpty
            ? printDartType(typeArguments.first)
            : 'Object?';
        return ActionExpr(base, ActionKind.castList, elemType);
      case 'constant':
        final valNode = posArgs.firstOrNull?.value;
        if (valNode == null) return base;
        return ActionExpr(
          base,
          ActionKind.constant,
          printDartExpression(valNode),
        );
      case 'callCC':
        final handlerNode = posArgs.firstOrNull?.value;
        if (handlerNode == null) return base;
        return ActionExpr(
          base,
          ActionKind.callCC,
          printDartExpression(handlerNode),
        );
      default:
        diagnostics.add(
          GrammarDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported method ".$method(...)"; ignored wrapper.',
            ruleName: ruleName,
          ),
        );
        return base;
    }
  }

  List<GrammarExpr> _convertCollection(
    CollectionLiteralNode collection,
    String ruleName,
    Map<String, GrammarExpr> locals,
    Set<String> params,
    Map<String, String> stringParams,
    Map<String, ExprBuilderState> builders,
    Map<ExprBuilderState, String> builderVarNames,
    Map<ExprBuilderState, String>? emittedBuilderTopNames,
    List<GrammarRule>? extraRules,
    int inlineDepth,
  ) {
    final result = <GrammarExpr>[];
    for (final element in collection.elements) {
      if (element is ExpressionElementNode) {
        result.add(
          convertExpr(
            element.expression,
            ruleName: ruleName,
            locals: locals,
            params: params,
            stringParams: stringParams,
            builders: builders,
            builderVarNames: builderVarNames,
            emittedBuilderTopNames: emittedBuilderTopNames,
            extraRules: extraRules,
            inlineDepth: inlineDepth,
          ),
        );
      } else if (element is ForInElementNode) {
        final items = _evalStringList(element.iterable);
        final loopVar = element.variable?.variables.firstOrNull?.name;
        if (items != null &&
            loopVar != null &&
            element.body is ExpressionElementNode) {
          final bodyExpr = (element.body as ExpressionElementNode).expression;
          for (final item in items) {
            result.add(
              convertExpr(
                bodyExpr,
                ruleName: ruleName,
                locals: locals,
                params: params,
                stringParams: {...stringParams, loopVar: item},
                builders: builders,
                builderVarNames: builderVarNames,
                emittedBuilderTopNames: emittedBuilderTopNames,
                extraRules: extraRules,
                inlineDepth: inlineDepth,
              ),
            );
          }
          continue;
        }
        diagnostics.add(
          GrammarDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported collection element "$element".',
            ruleName: ruleName,
          ),
        );
      } else if (element is IfElementNode) {
        final cond = _evalBoolCondition(element.condition, stringParams);
        final chosen = cond == false
            ? element.elseElement
            : element.thenElement;
        if (chosen is ExpressionElementNode) {
          result.add(
            convertExpr(
              chosen.expression,
              ruleName: ruleName,
              locals: locals,
              params: params,
              stringParams: stringParams,
              builders: builders,
              builderVarNames: builderVarNames,
              emittedBuilderTopNames: emittedBuilderTopNames,
              extraRules: extraRules,
              inlineDepth: inlineDepth,
            ),
          );
        }
      } else {
        diagnostics.add(
          GrammarDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported collection element "$element".',
            ruleName: ruleName,
          ),
        );
      }
    }
    return result;
  }

  List<String>? _evalStringList(ExpressionNode node) {
    if (node is ParenthesizedExpressionNode) {
      return _evalStringList(node.expression);
    }
    if (node is CascadeExpressionNode) {
      final (root, sections) = _flattenCascade(node);
      final base = _evalStringList(root);
      if (base == null) return null;
      final copy = List<String>.of(base);
      for (final section in sections) {
        if (section is InvocationExpressionNode &&
            section.target is PropertyAccessNode &&
            (section.target as PropertyAccessNode).propertyName == 'sort') {
          _applySortSection(copy, section.arguments);
        }
      }
      return copy;
    }
    if (node is InvocationExpressionNode &&
        node.target is PropertyAccessNode &&
        (node.target as PropertyAccessNode).propertyName == 'toList' &&
        node.arguments.isEmpty) {
      return _evalStringList((node.target as PropertyAccessNode).target);
    }
    if (node is IdentifierNode) {
      return stringListConsts[node.name];
    }
    if (node is PropertyAccessNode &&
        node.propertyName == 'keys' &&
        node.target is IdentifierNode) {
      return stringListConsts[(node.target as IdentifierNode).name];
    }
    if (node is CollectionLiteralNode) {
      final out = <String>[];
      for (final elem in node.elements) {
        if (elem is ExpressionElementNode &&
            elem.expression is StringLiteralNode) {
          out.add(decodeDartString(elem.expression as StringLiteralNode));
        } else {
          return null;
        }
      }
      return out;
    }
    return null;
  }

  void _applySortSection(List<String> list, List<ArgumentNode> arguments) {
    if (arguments.isEmpty) {
      list.sort();
      return;
    }
    final comparator = arguments.first.value;
    if (comparator is! FunctionExpressionNode ||
        comparator.parameters.length != 2 ||
        comparator.body is! ExpressionFunctionBodyNode) {
      return;
    }
    final paramA = comparator.parameters[0].name;
    final paramB = comparator.parameters[1].name;
    final expr = (comparator.body as ExpressionFunctionBodyNode).expression;

    // Recognize `x.compareTo(y)` and `x.length.compareTo(y.length)`.
    if (expr is InvocationExpressionNode &&
        expr.target is PropertyAccessNode &&
        expr.arguments.length == 1) {
      final prop = expr.target as PropertyAccessNode;
      if (prop.propertyName == 'compareTo') {
        final lhs = prop.target;
        final rhs = expr.arguments.first.value;
        if (lhs is PropertyAccessNode &&
            lhs.propertyName == 'length' &&
            lhs.target is IdentifierNode &&
            rhs is PropertyAccessNode &&
            rhs.propertyName == 'length' &&
            rhs.target is IdentifierNode) {
          final lhsName = (lhs.target as IdentifierNode).name;
          final rhsName = (rhs.target as IdentifierNode).name;
          if (lhsName == paramB && rhsName == paramA) {
            list.sort((a, b) => b.length.compareTo(a.length));
          } else if (lhsName == paramA && rhsName == paramB) {
            list.sort((a, b) => a.length.compareTo(b.length));
          }
          return;
        }
        if (lhs is IdentifierNode && rhs is IdentifierNode) {
          if (lhs.name == paramA && rhs.name == paramB) {
            list.sort((a, b) => a.compareTo(b));
          } else if (lhs.name == paramB && rhs.name == paramA) {
            list.sort((a, b) => b.compareTo(a));
          }
          return;
        }
      }
    }

    // Recognize `b.length - a.length` and `a.length - b.length`.
    if (expr is BinaryExpressionNode &&
        expr.operator == '-' &&
        expr.left is PropertyAccessNode &&
        expr.right is PropertyAccessNode) {
      final lhs = expr.left as PropertyAccessNode;
      final rhs = expr.right as PropertyAccessNode;
      if (lhs.propertyName == 'length' &&
          rhs.propertyName == 'length' &&
          lhs.target is IdentifierNode &&
          rhs.target is IdentifierNode) {
        final lhsName = (lhs.target as IdentifierNode).name;
        final rhsName = (rhs.target as IdentifierNode).name;
        if (lhsName == paramB && rhsName == paramA) {
          list.sort((a, b) => b.length.compareTo(a.length));
        } else if (lhsName == paramA && rhsName == paramB) {
          list.sort((a, b) => a.length.compareTo(b.length));
        }
      }
    }
  }

  GrammarExpr? _tryBuildKeywordExclusionGuard(ExpressionNode? predicateNode) {
    if (predicateNode is! FunctionExpressionNode) return null;
    if (predicateNode.body is! ExpressionFunctionBodyNode) return null;
    final bodyExpr =
        (predicateNode.body as ExpressionFunctionBodyNode).expression;
    if (bodyExpr is! UnaryExpressionNode || bodyExpr.operator != '!') {
      return null;
    }
    final operand = bodyExpr.operand;
    if (operand is! InvocationExpressionNode ||
        operand.target is! PropertyAccessNode) {
      return null;
    }
    final prop = operand.target as PropertyAccessNode;
    if (prop.propertyName != 'contains' || prop.target is! IdentifierNode) {
      return null;
    }
    final setName = (prop.target as IdentifierNode).name;
    List<String>? words;
    var ignoreCase = false;
    final dynamicSet = _dynamicKeywordSets[setName];
    if (dynamicSet != null && dynamicSet.words.isNotEmpty) {
      words = dynamicSet.words.toList();
      ignoreCase = dynamicSet.ignoreCase;
    } else if (stringListConsts[setName] case final constWords?
        when constWords.isNotEmpty) {
      words = List.of(constWords);
    }
    if (words == null || words.isEmpty) return null;
    words.sort((a, b) => b.length.compareTo(a.length));
    final wordChoice = ChoiceExpr([
      for (final w in words) StringLiteralExpr(w, ignoreCase: ignoreCase),
    ]);
    return LookaheadExpr(
      SequenceExpr([
        wordChoice,
        const LookaheadExpr(BuiltinCharExpr(BuiltinChar.word), positive: false),
      ]),
      positive: false,
    );
  }

  String? _extractRuleRefName(ExpressionNode node) => switch (node) {
    IdentifierNode(:final name) => name,
    PropertyAccessNode(:final propertyName) => propertyName,
    _ => null,
  };

  String? _evalStringSilent(
    ExpressionNode node,
    Map<String, String> stringParams,
  ) {
    switch (node) {
      case ParenthesizedExpressionNode(:final expression):
        return _evalStringSilent(expression, stringParams);
      case ConditionalExpressionNode(
        :final condition,
        :final thenExpression,
        :final elseExpression,
      ):
        final cond = _evalBoolCondition(condition, stringParams);
        if (cond == true) {
          return _evalStringSilent(thenExpression, stringParams);
        }
        if (cond == false) {
          return _evalStringSilent(elseExpression, stringParams);
        }
        return _evalStringSilent(thenExpression, stringParams);
      case StringLiteralNode():
        return decodeDartString(node);
      case InterpolatedStringNode(:final parts):
        final buffer = StringBuffer();
        for (final part in parts) {
          if (part is! ExpressionNode) return null;
          final piece = _evalStringSilent(part, stringParams);
          if (piece == null) return null;
          buffer.write(piece);
        }
        return buffer.toString();
      case IntegerLiteralNode(:final value):
        return String.fromCharCode(value);
      case IdentifierNode(:final name):
        return stringParams[name] ?? stringConsts[name];
      case IndexExpressionNode(:final target, :final index):
        final str = _evalStringSilent(target, stringParams);
        final idx = index is IntegerLiteralNode ? index.value : null;
        if (str != null && idx != null && idx >= 0 && idx < str.length) {
          return str[idx];
        }
        return null;
      case BinaryExpressionNode(:final left, operator: '+', :final right):
        final l = _evalStringSilent(left, stringParams);
        final r = _evalStringSilent(right, stringParams);
        return (l != null && r != null) ? '$l$r' : null;
      case InvocationExpressionNode(:final target, :final arguments):
        if (target is PropertyAccessNode && target.propertyName == 'join') {
          final items = _evalStringList(target.target);
          if (items != null) {
            final sep = arguments.isEmpty
                ? ''
                : (_evalStringSilent(arguments.first.value, stringParams) ??
                      '');
            return items.join(sep);
          }
        }
        if (target is PropertyAccessNode &&
            target.target is IdentifierNode &&
            (target.target as IdentifierNode).name == 'String' &&
            target.propertyName == 'fromCharCode' &&
            arguments.length == 1 &&
            arguments.first.value is IntegerLiteralNode) {
          return String.fromCharCode(
            (arguments.first.value as IntegerLiteralNode).value,
          );
        }
        return null;
      default:
        return null;
    }
  }

  String? _evalString(
    ExpressionNode node, {
    required String ruleName,
    required Map<String, String> stringParams,
  }) {
    final value = _evalStringSilent(node, stringParams);
    if (value != null) return value;
    diagnostics.add(
      GrammarDiagnostic(
        DiagnosticSeverity.warning,
        'Non-constant string expression "$node"; substituted any().',
        ruleName: ruleName,
      ),
    );
    return null;
  }

  int? _evalInt(ExpressionNode node, {required String ruleName}) {
    if (node is ParenthesizedExpressionNode) {
      return _evalInt(node.expression, ruleName: ruleName);
    }
    if (node is IntegerLiteralNode) return node.value;
    if (node is UnaryExpressionNode &&
        node.isPrefix &&
        (node.operator == '-' || node.operator == '+')) {
      final inner = _evalInt(node.operand, ruleName: ruleName);
      if (inner != null) return node.operator == '-' ? -inner : inner;
    }
    if (node is IdentifierNode) {
      final value = intConsts[node.name];
      if (value != null) return value;
    }
    diagnostics.add(
      GrammarDiagnostic(
        DiagnosticSeverity.warning,
        'Non-constant integer expression "$node".',
        ruleName: ruleName,
      ),
    );
    return null;
  }

  List<int>? _evalIntList(ExpressionNode? node, {required String ruleName}) {
    if (node is! CollectionLiteralNode) return null;
    final out = <int>[];
    for (final elem in node.elements) {
      if (elem is! ExpressionElementNode) return null;
      final val = _evalInt(elem.expression, ruleName: ruleName);
      if (val == null) return null;
      out.add(val);
    }
    return out;
  }

  int? _evalIntOrUnbounded(ExpressionNode node, {required String ruleName}) {
    if (node is IdentifierNode && node.name == 'unbounded') return null;
    return _evalInt(node, ruleName: ruleName);
  }
}
