import '../../../dart.dart';
import '../dart_exporter.dart' show inferDartLambdaArity;
import '../model.dart';
import 'type_inference.dart';

/// Prefix for synthetic loopback references generated for `builder.loopback`.
const loopbackPlaceholderPrefix = '__expression_builder_loopback__:';

/// Accumulated state of a single `ExpressionBuilder` inside a Dart block.
final class ExprBuilderState {
  /// Creates a builder state targeting [baseName] and unique [placeholder].
  new(this.baseName, {required this.placeholder, this.valueType});

  /// Prefix used when naming generated precedence tier rules.
  final String baseName;

  /// Unique loopback placeholder symbol for this builder instance.
  final String placeholder;

  /// Optional Dart value type argument `T` from `ExpressionBuilder<T>()`.
  final String? valueType;

  /// Primitive alternatives registered via `builder.primitive(...)`.
  final List<GrammarExpr> primitives = [];

  /// Wrapper pairs registered via `builder.wrapper(left, right, action)`.
  final List<(GrammarExpr, GrammarExpr, ExpressionNode?)> wrappers = [];

  /// Precedence groups registered via `builder.group()` (highest first).
  final List<ExprGroupState> groups = [];

  /// Translates this `ExpressionBuilder` into stratified, left-recursion-free
  /// precedence-tiered rules matching PetitParser's `ExpressionBuilder`
  /// semantics (including wrappers, prefix > postfix > right > left > optional
  /// intra-group order, lower-prefix RHS support on higher infix groups, and
  /// all operator/wrapper semantic action callbacks).
  List<GrammarRule> emitRules({
    required String topRuleName,
    List<GrammarParameter> outerParams = const [],
    String? docComment,
    String? outerType,
    String? outerGeneric,
  }) {
    GrammarExpr resolveLoopback(GrammarExpr expr) =>
        _replaceRef(expr, placeholder, topRuleName);

    final dartType = valueType ?? 'Object?';
    final tierType =
        outerType ??
        (valueType != null && valueType != 'Object?' ? valueType : null);

    final nonEmptyGroups = [
      for (final g in groups)
        if (!g.isEmpty) g,
    ];

    final baseAlts = <GrammarExpr>[
      for (final (left, right, actionNode) in wrappers)
        () {
          final seq = SequenceExpr([
            resolveLoopback(left),
            RefExpr(topRuleName),
            resolveLoopback(right),
          ]);
          if (actionNode == null) return seq;
          final printed = printDartExpression(actionNode);
          final inferred = inferDartLambdaArity(printed) == 3;
          return ActionExpr(
            seq,
            ActionKind.map,
            printed,
            arity: inferred ? null : 3,
          );
        }(),
      for (final p in primitives) resolveLoopback(p),
    ];
    final primitiveExpr = baseAlts.isEmpty
        ? const BuiltinCharExpr(BuiltinChar.any)
        : (baseAlts.length == 1 ? baseAlts.first : ChoiceExpr(baseAlts));

    if (nonEmptyGroups.isEmpty) {
      return [
        GrammarRule(
          name: topRuleName,
          parameters: outerParams,
          expression: primitiveExpr,
          docComment: docComment,
          type: tierType,
          generic: outerGeneric,
        ),
      ];
    }

    // Identify infix groups that have strictly lower prefix groups (for
    // asymmetric expressions like `2 ^ -3`).
    final lowerPrefixRuleForGroup = List<String?>.filled(
      nonEmptyGroups.length,
      null,
    );
    final strictPrefixRuleNames = <int, String>{};
    var hasLowerPrefix = false;
    String? currentLowerRule;
    for (var i = nonEmptyGroups.length - 1; i >= 0; i--) {
      final g = nonEmptyGroups[i];
      if (hasLowerPrefix && (g.rightOps.isNotEmpty || g.leftOps.isNotEmpty)) {
        currentLowerRule ??= '${baseName}_lower_prefix_${i + 1}';
        lowerPrefixRuleForGroup[i] = currentLowerRule;
      }
      if (g.prefixes.isNotEmpty) {
        hasLowerPrefix = true;
        currentLowerRule = null;
      }
    }

    final emitted = <GrammarRule>[];
    final primRuleName = '${baseName}_primitive';
    emitted.add(
      GrammarRule(
        name: primRuleName,
        expression: primitiveExpr,
        type: tierType,
      ),
    );

    var prevRuleName = primRuleName;
    var hasHigherInfix = false;

    for (var i = 0; i < nonEmptyGroups.length; i++) {
      final g = nonEmptyGroups[i];
      final isLast = i == nonEmptyGroups.length - 1;
      final tierName = isLast
          ? topRuleName
          : '${baseName}_${g.kindHint}_${i + 1}';
      final lowerPrefixRule = lowerPrefixRuleForGroup[i];

      GrammarExpr current = RefExpr(prevRuleName);

      if (g.prefixes.isNotEmpty) {
        final hasActions = g.prefixes.any((e) => e.$2 != null);
        final preOp = _choiceOrSingle([
          for (final (op, action) in g.prefixes)
            () {
              final resolvedOp = resolveLoopback(op);
              if (!hasActions) return resolvedOp;
              final isVoid = _isVoidExpr(resolvedOp);
              final opParam = isVoid ? '_' : r'$op';
              final opArg = isVoid ? 'null' : r'$op';
              return ActionExpr(
                resolvedOp,
                ActionKind.map,
                action == null
                    ? '($opParam) => ($dartType '
                          r'$v) => $v'
                    : '($opParam) => ($dartType '
                          r'$v) => ('
                          '${printDartExpression(action)}'
                          ')($opArg, '
                          r'$v)',
              );
            }(),
        ]);
        const foldPrefix =
            r'($ops, $v) => $ops.reversed.fold($v, ($acc, $fn) => $fn($acc))';
        if (hasHigherInfix) {
          final strictName = '${baseName}_strict_prefix_${i + 1}';
          strictPrefixRuleNames[i] = strictName;
          GrammarExpr strictExpr = SequenceExpr([
            RepeatExpr(preOp, 1, null),
            RefExpr(prevRuleName),
          ]);
          if (hasActions) {
            strictExpr = ActionExpr(strictExpr, ActionKind.map, foldPrefix);
          }
          emitted.add(
            GrammarRule(
              name: strictName,
              expression: strictExpr,
              type: tierType,
            ),
          );
        }
        current = SequenceExpr([RepeatExpr(preOp, 0, null), current]);
        if (hasActions) {
          current = ActionExpr(current, ActionKind.map, foldPrefix);
        }
      }

      if (g.postfixes.isNotEmpty) {
        final hasActions = g.postfixes.any((e) => e.$2 != null);
        final postOp = _choiceOrSingle([
          for (final (op, action) in g.postfixes)
            () {
              final resolvedOp = resolveLoopback(op);
              if (!hasActions) return resolvedOp;
              final isVoid = _isVoidExpr(resolvedOp);
              final opParam = isVoid ? '_' : r'$op';
              final opArg = isVoid ? 'null' : r'$op';
              return ActionExpr(
                resolvedOp,
                ActionKind.map,
                action == null
                    ? '($opParam) => ($dartType '
                          r'$v) => $v'
                    : '($opParam) => ($dartType '
                          r'$v) => ('
                          '${printDartExpression(action)}'
                          r')($v, '
                          '$opArg)',
              );
            }(),
        ]);
        current = SequenceExpr([current, RepeatExpr(postOp, 0, null)]);
        if (hasActions) {
          current = ActionExpr(
            current,
            ActionKind.map,
            r'($v, $ops) => $ops.fold($v, ($acc, $fn) => $fn($acc))',
          );
        }
      }

      if (g.rightOps.isNotEmpty) {
        final hasActions = g.rightOps.any((e) => e.$2 != null);
        final op = _choiceOrSingle([
          for (final (r, action) in g.rightOps)
            () {
              final resolvedOp = resolveLoopback(r);
              if (!hasActions) return resolvedOp;
              final isVoid = _isVoidExpr(resolvedOp);
              final opParam = isVoid ? '_' : r'$op';
              final opArg = isVoid ? 'null' : r'$op';
              return ActionExpr(
                resolvedOp,
                ActionKind.map,
                action == null
                    ? '($opParam) => ($dartType '
                          r'$a, '
                          '$dartType '
                          r'$b) => $a'
                    : '($opParam) => ($dartType '
                          r'$a, '
                          '$dartType '
                          r'$b) => ('
                          '${printDartExpression(action)}'
                          r')($a, '
                          '$opArg, '
                          r'$b)',
              );
            }(),
        ]);
        final sep = SeparatedExpr(current, op, min: 1);
        if (lowerPrefixRule == null) {
          current = hasActions
              ? ActionExpr(
                  sep,
                  ActionKind.map,
                  r'($list) => $list.foldRight(($a, $fn, $b) => $fn($a, $b))',
                )
              : sep;
        } else {
          final seq = SequenceExpr([
            sep,
            OptionalExpr(SequenceExpr([op, RefExpr(lowerPrefixRule)])),
          ]);
          current = hasActions
              ? ActionExpr(
                  seq,
                  ActionKind.map,
                  r'($list, $tail) => $tail == null '
                  r'? $list.foldRight(($a, $fn, $b) => $fn($a, $b)) '
                  r': SeparatedList([...$list.elements, $tail.$2], [...$list.separators, $tail.$1])'
                  r'.foldRight(($a, $fn, $b) => $fn($a, $b))',
                )
              : seq;
        }
      }

      if (g.leftOps.isNotEmpty) {
        final hasActions = g.leftOps.any((e) => e.$2 != null);
        final op = _choiceOrSingle([
          for (final (l, action) in g.leftOps)
            () {
              final resolvedOp = resolveLoopback(l);
              if (!hasActions) return resolvedOp;
              final isVoid = _isVoidExpr(resolvedOp);
              final opParam = isVoid ? '_' : r'$op';
              final opArg = isVoid ? 'null' : r'$op';
              return ActionExpr(
                resolvedOp,
                ActionKind.map,
                action == null
                    ? '($opParam) => ($dartType '
                          r'$a, '
                          '$dartType '
                          r'$b) => $a'
                    : '($opParam) => ($dartType '
                          r'$a, '
                          '$dartType '
                          r'$b) => ('
                          '${printDartExpression(action)}'
                          r')($a, '
                          '$opArg, '
                          r'$b)',
              );
            }(),
        ]);
        final sep = SeparatedExpr(current, op, min: 1);
        if (lowerPrefixRule == null) {
          current = hasActions
              ? ActionExpr(
                  sep,
                  ActionKind.map,
                  r'($list) => $list.foldLeft(($a, $fn, $b) => $fn($a, $b))',
                )
              : sep;
        } else {
          final seq = SequenceExpr([
            sep,
            OptionalExpr(SequenceExpr([op, RefExpr(lowerPrefixRule)])),
          ]);
          current = hasActions
              ? ActionExpr(
                  seq,
                  ActionKind.map,
                  r'($list, $tail) { '
                  r'final $v = $list.foldLeft(($a, $fn, $b) => $fn($a, $b)); '
                  r'return $tail == null ? $v : $tail.$1($v, $tail.$2); '
                  r'}',
                )
              : seq;
        }
      }

      if (g.isOptional) {
        current = OptionalExpr(current);
        if (g.optionalDefault case final defNode?) {
          current = ActionExpr(
            current,
            ActionKind.map,
            formatDefaultValueMap(defNode),
          );
        }
      }

      emitted.add(
        GrammarRule(
          name: tierName,
          parameters: isLast ? outerParams : const [],
          expression: current,
          docComment: isLast ? docComment : null,
          type: tierType,
          generic: isLast ? outerGeneric : null,
        ),
      );
      prevRuleName = tierName;
      if (lowerPrefixRule != null) {
        hasHigherInfix = true;
      }
    }

    // Emit any lower-prefix union rules needed by higher infix groups.
    final emittedLowerRules = <String>{};
    final lowerStrict = <GrammarExpr>[];
    for (var i = nonEmptyGroups.length - 1; i >= 0; i--) {
      final lowerName = lowerPrefixRuleForGroup[i];
      if (lowerName != null &&
          lowerStrict.isNotEmpty &&
          emittedLowerRules.add(lowerName)) {
        emitted.add(
          GrammarRule(
            name: lowerName,
            expression: _choiceOrSingle(List.of(lowerStrict)),
            type: tierType,
          ),
        );
      }
      final strictName = strictPrefixRuleNames[i];
      if (strictName != null) {
        lowerStrict.add(RefExpr(strictName));
      }
    }

    // Place the top-level rule first so callers/UI see the entry rule at top.
    final topIndex = emitted.indexWhere((r) => r.name == topRuleName);
    if (topIndex > 0) {
      final top = emitted.removeAt(topIndex);
      emitted.insert(0, top);
    }
    return emitted;
  }
}

/// Operators registered on a single `ExpressionGroup`.
final class ExprGroupState {
  /// Prefix unary operators and optional action callbacks.
  final List<(GrammarExpr, ExpressionNode?)> prefixes = [];

  /// Postfix unary operators and optional action callbacks.
  final List<(GrammarExpr, ExpressionNode?)> postfixes = [];

  /// Left-associative infix operators and optional action callbacks.
  final List<(GrammarExpr, ExpressionNode?)> leftOps = [];

  /// Right-associative infix operators and optional action callbacks.
  final List<(GrammarExpr, ExpressionNode?)> rightOps = [];

  /// Whether `.optional(...)` was called on this group.
  bool isOptional = false;

  /// Optional default value passed to `.optional(defaultValue)`.
  ExpressionNode? optionalDefault;

  /// Whether no operators or optionality have been registered on this group.
  bool get isEmpty =>
      prefixes.isEmpty &&
      postfixes.isEmpty &&
      leftOps.isEmpty &&
      rightOps.isEmpty &&
      !isOptional;

  /// Human-readable suffix describing this group's primary operator kind.
  String get kindHint {
    if (leftOps.isNotEmpty) return 'left';
    if (rightOps.isNotEmpty) return 'right';
    if (prefixes.isNotEmpty) return 'prefix';
    if (postfixes.isNotEmpty) return 'postfix';
    return 'group';
  }
}

bool _isVoidExpr(GrammarExpr expr) =>
    expr is BuiltinCharExpr && expr.kind == BuiltinChar.epsilon;

GrammarExpr _choiceOrSingle(List<GrammarExpr> items) =>
    items.length == 1 ? items.first : ChoiceExpr(items);

GrammarExpr _replaceRef(GrammarExpr expr, String from, String to) =>
    transformExpr(expr, (node) {
      if (node is RefExpr && node.name == from) {
        return RefExpr(to, arguments: node.arguments);
      }
      return node;
    });
