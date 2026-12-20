import 'package:petitparser/petitparser.dart';

import '../../dart.dart';
import 'model.dart';

/// Imports a Dart `GrammarDefinition` (or top-level PetitParser functions) into
/// a [GrammarModel] using `lib/dart.dart`.
///
/// Semantic actions such as `.map(...)` and `.where(...)` cannot be executed
/// in the browser; they are stripped during compilation while preserved as
/// [ActionExpr] annotations and reported via [DiagnosticSeverity.info].
/// Unrecognized external constants or helpers emit
/// [DiagnosticSeverity.warning] diagnostics and fall back to `any()`.
GrammarModel importDartGrammar(String source) {
  final CompilationUnitNode unit;
  try {
    unit = parseDart(source);
  } on ParserException catch (error) {
    return GrammarModel(
      name: 'Grammar',
      rules: const [],
      diagnostics: [
        ImportDiagnostic(
          DiagnosticSeverity.error,
          'Dart parse error at ${error.failure.toPositionString()}: '
          '${error.message}',
        ),
      ],
    );
  }

  final diagnostics = <ImportDiagnostic>[];
  final stringConsts = <String, String>{};
  final intConsts = <String, int>{};

  // Collect top-level scalar constants first.
  for (final decl in unit.declarations) {
    if (decl is FieldDeclarationNode) {
      _collectScalarConstants(decl.variables, stringConsts, intConsts);
    }
  }

  final classes = unit.declarations.whereType<ClassDeclarationNode>().toList();
  ClassDeclarationNode? targetClass;
  for (final cls in classes) {
    final superType = cls.superclass;
    if (superType is NamedTypeNode && superType.name == 'GrammarDefinition') {
      targetClass = cls;
      break;
    }
  }
  targetClass ??= classes
      .where(
        (cls) => cls.members.whereType<FunctionDeclarationNode>().any(
          _looksLikeRule,
        ),
      )
      .firstOrNull;

  final rules = <GrammarRule>[];
  var grammarName = 'Grammar';
  final importer = _DartExprImporter(
    stringConsts: stringConsts,
    intConsts: intConsts,
    diagnostics: diagnostics,
  );

  if (targetClass != null) {
    grammarName = targetClass.name;
    if (grammarName.endsWith('Definition') &&
        grammarName.length > 'Definition'.length) {
      grammarName = grammarName.substring(
        0,
        grammarName.length - 'Definition'.length,
      );
    }
    for (final member in targetClass.members) {
      if (member is FieldDeclarationNode) {
        _collectScalarConstants(member.variables, stringConsts, intConsts);
      }
    }
    for (final member in targetClass.members) {
      if (member is FunctionDeclarationNode &&
          !member.isStatic &&
          !member.isAbstract &&
          !member.isSetter) {
        final rule = importer.importFunction(member);
        if (rule != null) rules.add(rule);
      }
    }
    for (final member in targetClass.members) {
      if (member is FieldDeclarationNode &&
          member.isFinal &&
          _isParserType(member.type)) {
        for (final v in member.variables) {
          final init = v.initializer;
          if (init != null) {
            final expr = importer.convertExpr(init, ruleName: v.name);
            rules.add(GrammarRule(name: v.name, expression: expr));
          }
        }
      }
    }
  } else {
    for (final decl in unit.declarations) {
      if (decl is FunctionDeclarationNode && _looksLikeRule(decl)) {
        final rule = importer.importFunction(decl);
        if (rule != null) rules.add(rule);
      } else if (decl is FieldDeclarationNode && _isParserType(decl.type)) {
        for (final v in decl.variables) {
          final init = v.initializer;
          if (init != null) {
            rules.add(
              GrammarRule(
                name: v.name,
                expression: importer.convertExpr(init, ruleName: v.name),
              ),
            );
          }
        }
      }
    }
  }

  if (rules.isEmpty) {
    diagnostics.add(
      const ImportDiagnostic(
        DiagnosticSeverity.error,
        'No GrammarDefinition rules or Parser declarations found in Dart input.',
      ),
    );
  } else if (importer.strippedActions > 0) {
    diagnostics.add(
      ImportDiagnostic(
        DiagnosticSeverity.info,
        'Stripped ${importer.strippedActions} semantic action(s) '
        '(.map/.where/.cast/...) so the grammar can run in the browser.',
      ),
    );
  }

  return GrammarModel(
    name: grammarName,
    rules: rules,
    startRule: rules.any((r) => r.name == 'start') ? 'start' : null,
    diagnostics: diagnostics,
  );
}

bool _isParserType(TypeNode? type) =>
    type is NamedTypeNode &&
    (type.name == 'Parser' ||
        type.name == 'ChoiceParser' ||
        type.name == 'LabeledParser');

bool _looksLikeRule(FunctionDeclarationNode fn) =>
    fn.name == 'start' || _isParserType(fn.returnType);

void _collectScalarConstants(
  List<VariableDeclaratorNode> variables,
  Map<String, String> stringConsts,
  Map<String, int> intConsts,
) {
  for (final v in variables) {
    final init = v.initializer;
    if (init is StringLiteralNode) {
      stringConsts[v.name] = init.value;
    } else if (init is IntegerLiteralNode) {
      intConsts[v.name] = init.value;
    }
  }
}

final class _DartExprImporter {
  new({
    required this.stringConsts,
    required this.intConsts,
    required this.diagnostics,
  });

  final Map<String, String> stringConsts;
  final Map<String, int> intConsts;
  final List<ImportDiagnostic> diagnostics;
  int strippedActions = 0;

  GrammarRule? importFunction(FunctionDeclarationNode fn) {
    final body = fn.body;
    if (body == null || body is EmptyFunctionBodyNode) return null;
    final params = [for (final p in fn.parameters) p.name];

    if (body is ExpressionFunctionBodyNode) {
      final expr = convertExpr(
        body.expression,
        ruleName: fn.name,
        locals: const {},
        params: params.toSet(),
      );
      return GrammarRule(name: fn.name, parameters: params, expression: expr);
    }

    if (body is BlockFunctionBodyNode) {
      final locals = <String, GrammarExpr>{};
      final builders = <String, _ExprBuilderState>{};
      for (final stmt in body.block.statements) {
        if (stmt is VariableDeclarationStatementNode) {
          for (final v in stmt.variables) {
            final init = v.initializer;
            if (init == null) continue;
            if (_isExpressionBuilderInit(init)) {
              builders[v.name] = _ExprBuilderState();
            } else {
              locals[v.name] = convertExpr(
                init,
                ruleName: fn.name,
                locals: locals,
                params: params.toSet(),
              );
            }
          }
        } else if (stmt is ExpressionStatementNode) {
          _tryApplyBuilderCascade(
            stmt.expression,
            builders: builders,
            ruleName: fn.name,
            locals: locals,
            params: params.toSet(),
          );
        } else if (stmt is ReturnStatementNode && stmt.expression != null) {
          final ret = stmt.expression;
          if (ret != null) {
            if (ret is InvocationExpressionNode &&
                ret.target is PropertyAccessNode &&
                (ret.target as PropertyAccessNode).propertyName == 'build' &&
                (ret.target as PropertyAccessNode).target is IdentifierNode) {
              final targetName =
                  ((ret.target as PropertyAccessNode).target as IdentifierNode)
                      .name;
              final builder = builders[targetName];
              if (builder != null) {
                return GrammarRule(
                  name: fn.name,
                  parameters: params,
                  expression: builder.toExpr(),
                );
              }
            }
            return GrammarRule(
              name: fn.name,
              parameters: params,
              expression: convertExpr(
                ret,
                ruleName: fn.name,
                locals: locals,
                params: params.toSet(),
              ),
            );
          }
        }
      }
      diagnostics.add(
        ImportDiagnostic(
          DiagnosticSeverity.warning,
          'Could not extract a return expression from block body.',
          ruleName: fn.name,
        ),
      );
      return null;
    }

    return null;
  }

  bool _isExpressionBuilderInit(ExpressionNode init) {
    if (init is InvocationExpressionNode && init.target is IdentifierNode) {
      return (init.target as IdentifierNode).name == 'ExpressionBuilder';
    }
    return false;
  }

  void _tryApplyBuilderCascade(
    ExpressionNode expr, {
    required Map<String, _ExprBuilderState> builders,
    required String ruleName,
    required Map<String, GrammarExpr> locals,
    required Set<String> params,
  }) {
    if (expr is! CascadeExpressionNode) return;
    final target = expr.target;
    if (target is! InvocationExpressionNode) return;
    final prop = target.target;
    if (prop is! PropertyAccessNode || prop.propertyName != 'group') return;
    final owner = prop.target;
    if (owner is! IdentifierNode) return;
    final builder = builders[owner.name];
    if (builder == null) return;

    final group = _ExprGroupState();
    for (final section in expr.cascadeSections) {
      if (section is! InvocationExpressionNode) continue;
      final sectionTarget = section.target;
      final methodName = switch (sectionTarget) {
        PropertyAccessNode(:final propertyName) => propertyName,
        IdentifierNode(:final name) => name,
        _ => null,
      };
      if (methodName == null || section.arguments.isEmpty) continue;
      final firstArg = convertExpr(
        section.arguments.first.value,
        ruleName: ruleName,
        locals: locals,
        params: params,
      );
      switch (methodName) {
        case 'primitive':
          group.primitives.add(firstArg);
        case 'prefix':
          group.prefixes.add(firstArg);
        case 'postfix':
          group.postfixes.add(firstArg);
        case 'left':
          group.leftOps.add(firstArg);
        case 'right':
          group.rightOps.add(firstArg);
        case 'wrapper':
          if (section.arguments.length >= 2) {
            final rightArg = convertExpr(
              section.arguments[1].value,
              ruleName: ruleName,
              locals: locals,
              params: params,
            );
            group.wrappers.add((firstArg, rightArg));
          }
      }
    }
    builder.groups.add(group);
  }

  GrammarExpr convertExpr(
    ExpressionNode node, {
    required String ruleName,
    Map<String, GrammarExpr> locals = const {},
    Set<String> params = const {},
  }) {
    switch (node) {
      case ParenthesizedExpressionNode(:final expression):
        return convertExpr(
          expression,
          ruleName: ruleName,
          locals: locals,
          params: params,
        );

      case IdentifierNode(:final name):
        final local = locals[name];
        if (local != null) return local;
        if (params.contains(name)) return RefExpr(name);
        diagnostics.add(
          ImportDiagnostic(
            DiagnosticSeverity.warning,
            'Unrecognized identifier "$name"; substituted any().',
            ruleName: ruleName,
          ),
        );
        return const BuiltinCharExpr(BuiltinChar.any);

      case BinaryExpressionNode(:final left, :final operator, :final right):
        final lhs = convertExpr(
          left,
          ruleName: ruleName,
          locals: locals,
          params: params,
        );
        final rhs = convertExpr(
          right,
          ruleName: ruleName,
          locals: locals,
          params: params,
        );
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
          ImportDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported binary operator "$operator"; substituted left operand.',
            ruleName: ruleName,
          ),
        );
        return lhs;

      case InvocationExpressionNode(:final target, :final arguments):
        if (target is IdentifierNode) {
          return _convertFunctionCall(
            target.name,
            arguments,
            ruleName: ruleName,
            locals: locals,
            params: params,
          );
        }
        if (target is PropertyAccessNode) {
          return _convertMethodCall(
            target.target,
            target.propertyName,
            arguments,
            ruleName: ruleName,
            locals: locals,
            params: params,
          );
        }
        diagnostics.add(
          ImportDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported call target "$target"; substituted any().',
            ruleName: ruleName,
          ),
        );
        return const BuiltinCharExpr(BuiltinChar.any);

      default:
        diagnostics.add(
          ImportDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported Dart expression "$node"; substituted any().',
            ruleName: ruleName,
          ),
        );
        return const BuiltinCharExpr(BuiltinChar.any);
    }
  }

  GrammarExpr _convertFunctionCall(
    String name,
    List<ArgumentNode> arguments, {
    required String ruleName,
    required Map<String, GrammarExpr> locals,
    required Set<String> params,
  }) {
    final posArgs = arguments.where((a) => a.name == null).toList();
    ArgumentNode? namedArg(String key) {
      for (final arg in arguments) {
        if (arg.name == key) return arg;
      }
      return null;
    }

    switch (name) {
      case 'ref0':
      case 'ref1':
      case 'ref2':
      case 'ref3':
      case 'ref4':
      case 'ref5':
        if (posArgs.isEmpty) {
          return const RefExpr('unknown');
        }
        final targetName = _extractRuleRefName(posArgs.first.value);
        if (targetName == null) {
          diagnostics.add(
            ImportDiagnostic(
              DiagnosticSeverity.warning,
              'Dynamic reference in $name(...); substituted any().',
              ruleName: ruleName,
            ),
          );
          return const BuiltinCharExpr(BuiltinChar.any);
        }
        final refArgs = [
          for (final arg in posArgs.skip(1))
            convertExpr(
              arg.value,
              ruleName: ruleName,
              locals: locals,
              params: params,
            ),
        ];
        return RefExpr(targetName, arguments: refArgs);

      case 'seq2':
      case 'seq3':
      case 'seq4':
      case 'seq5':
      case 'seq6':
      case 'seq7':
      case 'seq8':
      case 'seq9':
        return SequenceExpr([
          for (final arg in posArgs)
            convertExpr(
              arg.value,
              ruleName: ruleName,
              locals: locals,
              params: params,
            ),
        ]);

      case 'char':
        if (posArgs.isEmpty) return const BuiltinCharExpr(BuiltinChar.any);
        final str = _evalString(posArgs.first.value, ruleName: ruleName);
        if (str != null) return StringLiteralExpr(str);
        return const BuiltinCharExpr(BuiltinChar.any);

      case 'string':
        if (posArgs.isEmpty) return const StringLiteralExpr('');
        final str = _evalString(posArgs.first.value, ruleName: ruleName);
        final ignoreCase = namedArg('ignoreCase')?.value is BooleanLiteralNode
            ? (namedArg('ignoreCase')?.value as BooleanLiteralNode).value
            : false;
        if (str != null) {
          return StringLiteralExpr(str, ignoreCase: ignoreCase);
        }
        return const BuiltinCharExpr(BuiltinChar.any);

      case 'pattern':
        if (posArgs.isEmpty) return const BuiltinCharExpr(BuiltinChar.any);
        final pat = _evalString(posArgs.first.value, ruleName: ruleName);
        if (pat != null) return CharClassExpr(_escapePatternForPeg(pat));
        return const BuiltinCharExpr(BuiltinChar.any);

      case 'anyOf':
        if (posArgs.isEmpty) return const BuiltinCharExpr(BuiltinChar.any);
        final chars = _evalString(posArgs.first.value, ruleName: ruleName);
        if (chars != null) {
          return CharClassExpr(_escapeForCharClass(chars));
        }
        return const BuiltinCharExpr(BuiltinChar.any);

      case 'noneOf':
        if (posArgs.isEmpty) return const BuiltinCharExpr(BuiltinChar.any);
        final chars = _evalString(posArgs.first.value, ruleName: ruleName);
        if (chars != null) {
          return CharClassExpr('^${_escapeForCharClass(chars)}');
        }
        return const BuiltinCharExpr(BuiltinChar.any);

      case 'range':
        if (posArgs.length >= 2) {
          final start = _evalString(posArgs[0].value, ruleName: ruleName);
          final stop = _evalString(posArgs[1].value, ruleName: ruleName);
          if (start != null && stop != null) {
            return CharClassExpr(
              '${_escapeForCharClass(start)}-${_escapeForCharClass(stop)}',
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
      case 'epsilonWith':
        return const BuiltinCharExpr(BuiltinChar.epsilon);

      case 'failure':
        final msgNode =
            namedArg('message')?.value ?? posArgs.firstOrNull?.value;
        final msg = msgNode == null
            ? 'failure'
            : (_evalString(msgNode, ruleName: ruleName) ?? 'failure');
        return FailureExpr(msg);

      default:
        diagnostics.add(
          ImportDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported function "$name(...)"; substituted any().',
            ruleName: ruleName,
          ),
        );
        return const BuiltinCharExpr(BuiltinChar.any);
    }
  }

  GrammarExpr _convertMethodCall(
    ExpressionNode receiver,
    String method,
    List<ArgumentNode> arguments, {
    required String ruleName,
    required Map<String, GrammarExpr> locals,
    required Set<String> params,
  }) {
    final posArgs = arguments.where((a) => a.name == null).toList();
    ArgumentNode? namedArg(String key) {
      for (final arg in arguments) {
        if (arg.name == key) return arg;
      }
      return null;
    }

    // Handle list/record conversion methods directly.
    if (method == 'toChoiceParser' && receiver is CollectionLiteralNode) {
      return ChoiceExpr(_convertCollection(receiver, ruleName, locals, params));
    }
    if (method == 'toSequenceParser') {
      if (receiver is CollectionLiteralNode) {
        return SequenceExpr(
          _convertCollection(receiver, ruleName, locals, params),
        );
      }
      if (receiver is RecordLiteralNode) {
        return SequenceExpr([
          for (final field in receiver.fields)
            convertExpr(
              field.value,
              ruleName: ruleName,
              locals: locals,
              params: params,
            ),
        ]);
      }
    }

    final base = convertExpr(
      receiver,
      ruleName: ruleName,
      locals: locals,
      params: params,
    );

    switch (method) {
      case 'star':
      case 'starString':
        return RepeatExpr(base, 0, null);
      case 'plus':
      case 'plusString':
        return RepeatExpr(base, 1, null);
      case 'optional':
      case 'optionalWith':
        return OptionalExpr(base);
      case 'times':
      case 'timesString':
        final count = posArgs.isEmpty
            ? 1
            : (_evalInt(posArgs.first.value, ruleName: ruleName) ?? 1);
        return RepeatExpr(base, count, count);
      case 'repeat':
      case 'repeatString':
        final min = posArgs.isEmpty
            ? 0
            : (_evalInt(posArgs.first.value, ruleName: ruleName) ?? 0);
        final max = posArgs.length < 2
            ? min
            : _evalInt(posArgs[1].value, ruleName: ruleName);
        return RepeatExpr(base, min, max);
      case 'starLazy':
        final limit = posArgs.isEmpty
            ? null
            : convertExpr(
                posArgs.first.value,
                ruleName: ruleName,
                locals: locals,
                params: params,
              );
        return RepeatExpr(base, 0, null, mode: RepeatMode.lazy, limit: limit);
      case 'plusLazy':
        final limit = posArgs.isEmpty
            ? null
            : convertExpr(
                posArgs.first.value,
                ruleName: ruleName,
                locals: locals,
                params: params,
              );
        return RepeatExpr(base, 1, null, mode: RepeatMode.lazy, limit: limit);
      case 'starGreedy':
        final limit = posArgs.isEmpty
            ? null
            : convertExpr(
                posArgs.first.value,
                ruleName: ruleName,
                locals: locals,
                params: params,
              );
        return RepeatExpr(base, 0, null, mode: RepeatMode.greedy, limit: limit);
      case 'plusGreedy':
        final limit = posArgs.isEmpty
            ? null
            : convertExpr(
                posArgs.first.value,
                ruleName: ruleName,
                locals: locals,
                params: params,
              );
        return RepeatExpr(base, 1, null, mode: RepeatMode.greedy, limit: limit);
      case 'starSeparated':
      case 'separatedBy':
        final sep = posArgs.isEmpty
            ? const StringLiteralExpr(',')
            : convertExpr(
                posArgs.first.value,
                ruleName: ruleName,
                locals: locals,
                params: params,
              );
        return SeparatedExpr(base, sep, min: 0);
      case 'plusSeparated':
        final sep = posArgs.isEmpty
            ? const StringLiteralExpr(',')
            : convertExpr(
                posArgs.first.value,
                ruleName: ruleName,
                locals: locals,
                params: params,
              );
        return SeparatedExpr(base, sep, min: 1);
      case 'trim':
        final before = posArgs.isNotEmpty
            ? convertExpr(
                posArgs[0].value,
                ruleName: ruleName,
                locals: locals,
                params: params,
              )
            : null;
        final after = posArgs.length >= 2
            ? convertExpr(
                posArgs[1].value,
                ruleName: ruleName,
                locals: locals,
                params: params,
              )
            : null;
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
            : _evalString(msgNode, ruleName: ruleName);
        return ModifierExpr(base, GrammarModifier.flatten, message: msg);
      case 'token':
        return ModifierExpr(base, GrammarModifier.token);
      case 'end':
        final msgNode =
            namedArg('message')?.value ?? posArgs.firstOrNull?.value;
        final msg = msgNode == null
            ? null
            : _evalString(msgNode, ruleName: ruleName);
        return ModifierExpr(base, GrammarModifier.end, message: msg);
      case 'skip':
        final beforeNode = namedArg('before')?.value;
        final afterNode = namedArg('after')?.value;
        return ModifierExpr(
          base,
          GrammarModifier.skip,
          before: beforeNode == null
              ? null
              : convertExpr(
                  beforeNode,
                  ruleName: ruleName,
                  locals: locals,
                  params: params,
                ),
          after: afterNode == null
              ? null
              : convertExpr(
                  afterNode,
                  ruleName: ruleName,
                  locals: locals,
                  params: params,
                ),
        );
      case 'labeled':
        final label = posArgs.isEmpty
            ? null
            : _evalString(posArgs.first.value, ruleName: ruleName);
        return ModifierExpr(base, GrammarModifier.label, label: label);
      case 'and':
        return LookaheadExpr(base, positive: true);
      case 'not':
      case 'neg':
        return LookaheadExpr(base, positive: false);
      case 'then':
      case 'seq':
        if (posArgs.isEmpty) return base;
        final next = convertExpr(
          posArgs.first.value,
          ruleName: ruleName,
          locals: locals,
          params: params,
        );
        return SequenceExpr([
          if (base is SequenceExpr) ...base.children else base,
          next,
        ]);
      case 'or':
        if (posArgs.isEmpty) return base;
        final next = convertExpr(
          posArgs.first.value,
          ruleName: ruleName,
          locals: locals,
          params: params,
        );
        return ChoiceExpr([
          if (base is ChoiceExpr) ...base.children else base,
          next,
        ]);
      case 'map':
      case 'map2':
      case 'map3':
      case 'map4':
      case 'map5':
      case 'map6':
      case 'map7':
      case 'map8':
      case 'map9':
      case 'where':
      case 'cast':
      case 'castList':
      case 'permute':
      case 'pick':
      case 'callCC':
        strippedActions++;
        return ActionExpr(base, method);
      default:
        diagnostics.add(
          ImportDiagnostic(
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
          ),
        );
      } else {
        diagnostics.add(
          ImportDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported collection element "$element".',
            ruleName: ruleName,
          ),
        );
      }
    }
    return result;
  }

  String? _extractRuleRefName(ExpressionNode node) => switch (node) {
    IdentifierNode(:final name) => name,
    PropertyAccessNode(:final propertyName) => propertyName,
    _ => null,
  };

  String? _evalString(ExpressionNode node, {required String ruleName}) {
    if (node is StringLiteralNode) return node.value;
    if (node is IdentifierNode) {
      final value = stringConsts[node.name];
      if (value != null) return value;
    }
    diagnostics.add(
      ImportDiagnostic(
        DiagnosticSeverity.warning,
        'Non-constant string expression "$node"; substituted any().',
        ruleName: ruleName,
      ),
    );
    return null;
  }

  int? _evalInt(ExpressionNode node, {required String ruleName}) {
    if (node is IntegerLiteralNode) return node.value;
    if (node is IdentifierNode) {
      final value = intConsts[node.name];
      if (value != null) return value;
    }
    diagnostics.add(
      ImportDiagnostic(
        DiagnosticSeverity.warning,
        'Non-constant integer expression "$node".',
        ruleName: ruleName,
      ),
    );
    return null;
  }
}

final class _ExprBuilderState {
  final List<_ExprGroupState> groups = [];

  GrammarExpr toExpr() {
    if (groups.isEmpty) return const BuiltinCharExpr(BuiltinChar.any);
    GrammarExpr current = const BuiltinCharExpr(BuiltinChar.any);
    for (final group in groups) {
      if (group.primitives.isNotEmpty) {
        current = group.primitives.length == 1
            ? group.primitives.first
            : ChoiceExpr(group.primitives);
      }
      if (group.wrappers.isNotEmpty) {
        final alts = <GrammarExpr>[
          for (final (left, right) in group.wrappers)
            SequenceExpr([left, current, right]),
          current,
        ];
        current = ChoiceExpr(alts);
      }
      for (final pre in group.prefixes) {
        current = SequenceExpr([RepeatExpr(pre, 0, null), current]);
      }
      for (final post in group.postfixes) {
        current = SequenceExpr([current, RepeatExpr(post, 0, null)]);
      }
      for (final op in group.leftOps) {
        current = SeparatedExpr(current, op, min: 1);
      }
      for (final op in group.rightOps) {
        current = SeparatedExpr(current, op, min: 1);
      }
    }
    return current;
  }
}

final class _ExprGroupState {
  final List<GrammarExpr> primitives = [];
  final List<(GrammarExpr, GrammarExpr)> wrappers = [];
  final List<GrammarExpr> prefixes = [];
  final List<GrammarExpr> postfixes = [];
  final List<GrammarExpr> leftOps = [];
  final List<GrammarExpr> rightOps = [];
}

String _escapeForCharClass(String chars) {
  final buffer = StringBuffer();
  for (final code in chars.codeUnits) {
    switch (code) {
      case 0x5C: // \
      case 0x5D: // ]
      case 0x2D: // -
      case 0x5E: // ^
        buffer.write(r'\');
        buffer.writeCharCode(code);
      case 0x0A:
        buffer.write(r'\n');
      case 0x0D:
        buffer.write(r'\r');
      case 0x09:
        buffer.write(r'\t');
      default:
        buffer.writeCharCode(code);
    }
  }
  return buffer.toString();
}

/// Converts a PetitParser `pattern(...)` string (where `\` is literal) into a
/// Workbench PEG char-class body (where `\` escapes metacharacters).
String _escapePatternForPeg(String pat) {
  final buffer = StringBuffer();
  for (var i = 0; i < pat.length; i++) {
    final code = pat.codeUnitAt(i);
    if (code == 0x5C) {
      buffer.write(r'\\');
    } else if (code == 0x5D) {
      buffer.write(r'\]');
    } else if (code == 0x0A) {
      buffer.write(r'\n');
    } else if (code == 0x0D) {
      buffer.write(r'\r');
    } else if (code == 0x09) {
      buffer.write(r'\t');
    } else {
      buffer.writeCharCode(code);
    }
  }
  return buffer.toString();
}
