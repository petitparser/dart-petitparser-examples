import 'package:petitparser/petitparser.dart';

import '../../../dart.dart';
import '../compiler.dart';
import '../dart_exporter.dart' show inferDartLambdaArity;
import '../escaping.dart';
import '../model.dart';
import 'expression_builder.dart';
import 'literals.dart';
import 'type_inference.dart';

part 'builder_importer.dart';
part 'constant_evaluator.dart';

part 'expr_importer_combinators.dart';
part 'expr_importer_keywords.dart';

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
  void collectDynamicKeywordSets(List<FunctionDeclarationNode> functions) =>
      _collectDynamicKeywordSetsImpl(functions);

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
  bool needsStringSpecialization(FunctionDeclarationNode fn) =>
      _needsStringSpecializationImpl(fn);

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
}
