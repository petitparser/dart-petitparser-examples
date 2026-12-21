import '../../../dart.dart';
import '../model.dart';

/// Returns `true` when [type] names a PetitParser `Parser` type.
bool isParserType(TypeNode? type) =>
    type is NamedTypeNode &&
    (type.name == 'Parser' ||
        type.name == 'ChoiceParser' ||
        type.name == 'LabeledParser' ||
        type.name == 'SettableParser');

/// Extracts the inner `T` from `Parser<T>`, returning `null` for `Object?` or
/// untyped parsers.
String? extractParserInnerType(TypeNode? type) {
  if (type is! NamedTypeNode || !isParserType(type)) return null;
  if (type.typeArguments.isEmpty) return null;
  final printed = printDartType(type.typeArguments.first);
  if (printed == 'Object?') return null;
  return printed;
}

/// Infers the inner type `T` for a rule parameter [param] from its annotation
/// or polymorphic type-switch body.
String? inferParameterInnerType(ParameterNode param, FunctionBodyNode? body) {
  final type = param.type;
  if (type is NamedTypeNode && type.name == 'String' && !type.isNullable) {
    return 'String';
  }
  if (body == null) return null;
  ExpressionNode? expr;
  if (body is ExpressionFunctionBodyNode) {
    expr = body.expression;
  } else if (body is BlockFunctionBodyNode) {
    for (final stmt in body.block.statements) {
      if (stmt is IfStatementNode) {
        final cond = stmt.condition;
        if (cond is TypeTestExpressionNode &&
            !cond.isNegated &&
            cond.expression is IdentifierNode &&
            (cond.expression as IdentifierNode).name == param.name) {
          final inner = extractParserInnerType(cond.type);
          if (inner != null) return inner;
        }
      } else if (stmt is ReturnStatementNode && stmt.expression != null) {
        expr = stmt.expression;
      }
    }
  }
  if (expr is SwitchExpressionNode &&
      expr.expression is IdentifierNode &&
      (expr.expression as IdentifierNode).name == param.name) {
    String? candidate;
    for (final c in expr.cases) {
      final pattern = c.pattern;
      final caseType = switch (pattern) {
        VariablePatternNode(:final type) => type,
        ObjectPatternNode(:final type) => type,
        _ => null,
      };
      if (caseType is NamedTypeNode && isParserType(caseType)) {
        final inner = extractParserInnerType(caseType);
        if (inner == null) return null;
        if (candidate != null && candidate != inner) return null;
        candidate = inner;
      }
    }
    return candidate;
  }
  return null;
}

/// Infers return types for untyped field-derived rules via fixed-point
/// propagation.
void inferUntypedFieldRuleTypes(
  List<GrammarRule> rules,
  Set<String> fieldRuleNames,
) {
  if (fieldRuleNames.isEmpty) return;
  final knownTypes = <String, String>{
    for (final r in rules)
      if (r.type != null) r.name: r.type!,
  };
  var changed = true;
  while (changed) {
    changed = false;
    for (var i = 0; i < rules.length; i++) {
      final rule = rules[i];
      if (!fieldRuleNames.contains(rule.name) || rule.type != null) continue;
      final inferred = inferExprDartType(rule.expression, knownTypes);
      if (inferred != null && inferred != 'Object?') {
        knownTypes[rule.name] = inferred;
        rules[i] = rule.copyWith(type: inferred);
        changed = true;
      }
    }
  }
}

/// Infers a Dart return type for [expr] using [knownTypes] of other rules.
String? inferExprDartType(GrammarExpr expr, Map<String, String> knownTypes) =>
    switch (expr) {
      StringLiteralExpr() || CharClassExpr() => 'String',
      RepeatExpr(:final asString) when asString => 'String',
      BuiltinCharExpr(:final kind) => switch (kind) {
        BuiltinChar.position => 'int',
        BuiltinChar.eof || BuiltinChar.epsilon => null,
        _ => 'String',
      },
      RefExpr(:final name, :final arguments) when arguments.isEmpty =>
        knownTypes[name],
      OptionalExpr(:final child) => () {
        final inner = inferExprDartType(child, knownTypes);
        if (inner == null) return null;
        return inner.endsWith('?') ? inner : '$inner?';
      }(),
      SequenceExpr(:final children)
          when children.length >= 2 && children.length <= 9 =>
        () {
          final types = <String>[];
          for (final c in children) {
            final t = inferExprDartType(c, knownTypes);
            if (t == null) return null;
            types.add(t);
          }
          return '(${types.join(', ')})';
        }(),
      ModifierExpr(:final kind, :final child) => switch (kind) {
        GrammarModifier.flatten => 'String',
        GrammarModifier.trim ||
        GrammarModifier.skip ||
        GrammarModifier.end ||
        GrammarModifier.label => inferExprDartType(child, knownTypes),
        GrammarModifier.token => null,
      },
      ChoiceExpr(:final children) when children.isNotEmpty => () {
        final first = inferExprDartType(children.first, knownTypes);
        if (first == null) return null;
        return children.every((c) => inferExprDartType(c, knownTypes) == first)
            ? first
            : null;
      }(),
      CommentExpr(:final child) => inferExprDartType(child, knownTypes),
      _ => null,
    };

/// Formats a Dart lambda supplying [defaultNode] when an optional value is
/// `null`.
String formatDefaultValueMap(ExpressionNode defaultNode) {
  final code = printDartExpression(defaultNode);
  final needsParens =
      defaultNode is BinaryExpressionNode ||
      defaultNode is ConditionalExpressionNode ||
      defaultNode is IfNullExpressionNode ||
      defaultNode is CascadeExpressionNode;
  return needsParens
      ? r'($v) => $v ?? ('
            '$code)'
      : r'($v) => $v ?? '
            '$code';
}

/// Extracts the type argument `T` from `ExpressionBuilder<T>()`.
String? extractExpressionBuilderType(ExpressionNode init) {
  if (init is InvocationExpressionNode && init.typeArguments.isNotEmpty) {
    return printDartType(init.typeArguments.first);
  }
  return null;
}
