import 'dependency_graph.dart';
import 'model.dart';
import 'peg/peg_lexer.dart';

final _productionNamePattern = RegExp(r'^[a-zA-Z_][a-zA-Z0-9_-]*$');

/// Validates [name] as a legal PEG production identifier.
///
/// Returns `null` when valid, or a human-readable error message otherwise.
String? validateProductionName(String name) {
  if (name.isEmpty) {
    return 'Production name cannot be empty.';
  }
  if (!_productionNamePattern.hasMatch(name)) {
    return 'Production name "$name" must start with a letter or "_" and contain '
        'only letters, digits, "_", or "-".';
  }
  if (pegBuiltinNames.contains(name)) {
    return '"$name" is a reserved built-in terminal name.';
  }
  return null;
}

/// Renames production [oldName] to [newName] across [model].
///
/// Updates the rule declaration, [GrammarModel.startRule] if it matches
/// [oldName], and every non-shadowed [RefExpr] targeting [oldName].
/// Throws [ArgumentError] if [oldName] does not exist, [newName] is invalid,
/// or a different rule named [newName] already exists.
GrammarModel renameProduction(
  GrammarModel model,
  String oldName,
  String newName,
) {
  if (model.ruleByName(oldName) == null) {
    throw ArgumentError.value(oldName, 'oldName', 'Production does not exist.');
  }
  final validationError = validateProductionName(newName);
  if (validationError != null) {
    throw ArgumentError.value(newName, 'newName', validationError);
  }
  if (oldName == newName) return model;
  if (model.ruleByName(newName) != null) {
    throw ArgumentError.value(
      newName,
      'newName',
      'A production named "$newName" already exists.',
    );
  }

  final updatedRules = <GrammarRule>[
    for (final rule in model.rules)
      rule.copyWith(
        name: rule.name == oldName ? newName : rule.name,
        expression: _renameExprRefs(
          rule.expression,
          oldName: oldName,
          newName: newName,
          shadowed: rule.parameterNames.toSet(),
        ),
      ),
  ];

  return model.copyWith(
    rules: updatedRules,
    startRule: model.startRule == oldName ? newName : model.startRule,
  );
}

/// Renames production [oldName] to [newName] directly in PEG [source] while
/// preserving all comments, formatting, and whitespace.
///
/// Powered by [lexPeg], so comments, string literals, character classes, code
/// blocks, type annotations, dot-chained members, named argument labels, and
/// shadowed formal parameters are never mistakenly renamed.
/// Throws [ArgumentError] if [newName] is invalid.
String renameProductionInPeg(String source, String oldName, String newName) {
  final validationError = validateProductionName(newName);
  if (validationError != null) {
    throw ArgumentError.value(newName, 'newName', validationError);
  }
  if (oldName == newName) return source;

  final tokens = lexPeg(source);
  final oldShadowsBuiltin =
      pegBuiltinNames.contains(oldName) &&
      tokens.any(
        (t) => t.kind == PegTokenKind.ruleDef && t.text(source) == oldName,
      );
  final out = StringBuffer();
  var currentRule = '';
  var currentShadowed = <String>{};
  var isDelegatingBuiltinRule = false;

  for (var i = 0; i < tokens.length; i++) {
    final token = tokens[i];
    final text = token.text(source);
    if (token.kind == PegTokenKind.ruleDef) {
      currentRule = text;
      currentShadowed = <String>{};
      var assignIndex = -1;
      for (var j = i + 1; j < tokens.length; j++) {
        final next = tokens[j];
        if (next.kind == PegTokenKind.assign) {
          assignIndex = j;
          break;
        }
        if (next.kind == PegTokenKind.param) {
          currentShadowed.add(next.text(source));
        }
      }
      isDelegatingBuiltinRule = false;
      if (oldShadowsBuiltin &&
          currentRule == oldName &&
          currentShadowed.isEmpty &&
          assignIndex >= 0) {
        // Detect a standalone delegating rule `newline = newline` so renaming
        // `newline` -> `eol` keeps the body as the built-in `newline`.
        final bodyTokens = <PegToken>[];
        for (var j = assignIndex + 1; j < tokens.length; j++) {
          final next = tokens[j];
          if (next.kind == PegTokenKind.ruleDef) break;
          if (next.kind == PegTokenKind.whitespace ||
              next.kind == PegTokenKind.comment) {
            continue;
          }
          if (next.kind == PegTokenKind.operator && next.text(source) == ';') {
            break;
          }
          bodyTokens.add(next);
          if (bodyTokens.length > 1) break;
        }
        isDelegatingBuiltinRule =
            bodyTokens.length == 1 &&
            bodyTokens.first.kind == PegTokenKind.builtin &&
            bodyTokens.first.text(source) == oldName;
      }
      out.write(text == oldName ? newName : text);
    } else if ((token.kind == PegTokenKind.ref ||
            (oldShadowsBuiltin &&
                token.kind == PegTokenKind.builtin &&
                !isDelegatingBuiltinRule)) &&
        text == oldName &&
        !currentShadowed.contains(oldName)) {
      out.write(newName);
    } else {
      out.write(text);
    }
  }

  return out.toString();
}

/// Inlines a non-recursive, non-parameterized production [ruleName] into all
/// call sites across [model] and removes the inlined rule when it is not the
/// effective start rule.
///
/// Throws [ArgumentError] if [ruleName] does not exist, is parameterized, or
/// is directly or indirectly recursive.
GrammarModel inlineProduction(GrammarModel model, String ruleName) {
  final target = model.ruleByName(ruleName);
  if (target == null) {
    throw ArgumentError.value(
      ruleName,
      'ruleName',
      'Production does not exist.',
    );
  }
  if (target.parameters.isNotEmpty) {
    throw ArgumentError.value(
      ruleName,
      'ruleName',
      'Cannot inline parameterized production "$ruleName".',
    );
  }
  final depGraph = buildDependencyGraph(model);
  if (depGraph.cycleRules.contains(ruleName)) {
    throw ArgumentError.value(
      ruleName,
      'ruleName',
      'Cannot inline recursive production "$ruleName".',
    );
  }
  final effectiveStart = model.effectiveStartRule;
  final targetFreeRefs = _freeRuleRefs(target.expression);
  var skippedForCapture = false;
  final updatedRules = <GrammarRule>[];
  for (final rule in model.rules) {
    if (rule.name == ruleName && rule.name != effectiveStart) {
      continue;
    }
    final paramNames = rule.parameterNames.toSet();
    if (paramNames.any(targetFreeRefs.contains)) {
      if (_containsFreeRef(rule.expression, ruleName, paramNames)) {
        skippedForCapture = true;
      }
      updatedRules.add(rule);
      continue;
    }
    updatedRules.add(
      rule.copyWith(
        expression: _inlineExprRefs(
          rule.expression,
          targetName: ruleName,
          replacement: target.expression,
          shadowed: paramNames,
        ),
      ),
    );
  }
  if (skippedForCapture && ruleName != effectiveStart) {
    updatedRules.add(target);
  }
  return model.copyWith(rules: updatedRules);
}

Set<String> _freeRuleRefs(GrammarExpr expr) {
  final refs = <String>{};
  void walk(GrammarExpr node) {
    if (node is RefExpr) {
      refs.add(node.name);
      for (final arg in node.arguments) {
        walk(arg);
      }
    } else {
      for (final child in node.childExpressions) {
        walk(child);
      }
    }
  }

  walk(expr);
  return refs;
}

bool _containsFreeRef(GrammarExpr expr, String target, Set<String> shadowed) {
  if (shadowed.contains(target)) return false;
  var found = false;
  void walk(GrammarExpr node) {
    if (found) return;
    if (node is RefExpr && node.name == target && node.arguments.isEmpty) {
      found = true;
      return;
    }
    for (final child in node.childExpressions) {
      walk(child);
    }
  }

  walk(expr);
  return found;
}

/// Removes all productions in [model] that are unreachable from
/// [GrammarModel.effectiveStartRule].
GrammarModel removeUnusedProductions(GrammarModel model) {
  if (model.rules.isEmpty) return model;
  final depGraph = buildDependencyGraph(model);
  if (depGraph.unreachableRules.isEmpty) return model;
  return model.copyWith(
    rules: [
      for (final rule in model.rules)
        if (!depGraph.unreachableRules.contains(rule.name)) rule,
    ],
  );
}

/// Sorts productions in [model] alphabetically by name, keeping the
/// [GrammarModel.effectiveStartRule] first.
GrammarModel sortProductions(GrammarModel model) {
  if (model.rules.length <= 1) return model;
  final start = model.effectiveStartRule;
  final sorted = List<GrammarRule>.of(model.rules)
    ..sort((a, b) {
      if (a.name == start) return -1;
      if (b.name == start) return 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  return model.copyWith(rules: sorted);
}

GrammarExpr _renameExprRefs(
  GrammarExpr expr, {
  required String oldName,
  required String newName,
  required Set<String> shadowed,
}) => transformExpr(
  expr,
  (node) => switch (node) {
    RefExpr(:final name, :final arguments)
        when name == oldName && !shadowed.contains(name) =>
      RefExpr(newName, arguments: arguments),
    _ => node,
  },
);

GrammarExpr _inlineExprRefs(
  GrammarExpr expr, {
  required String targetName,
  required GrammarExpr replacement,
  required Set<String> shadowed,
}) {
  if (expr is RefExpr &&
      expr.name == targetName &&
      expr.arguments.isEmpty &&
      !shadowed.contains(expr.name)) {
    return replacement;
  }
  return expr.mapChildren(
    (child) => _inlineExprRefs(
      child,
      targetName: targetName,
      replacement: replacement,
      shadowed: shadowed,
    ),
  );
}
