import 'package:petitparser/petitparser.dart';

import 'dependency_graph.dart';
import 'model.dart';
import 'peg/peg_grammar.dart';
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

/// Extracts the PEG expression selected in `[selectionStart, selectionEnd)` of
/// [source] into a new production named [newRuleName].
///
/// Validates [newRuleName], checks that the selection lies strictly inside an
/// enclosing rule's body and parses as a valid standalone PEG expression,
/// forwards any formal parameters of the enclosing rule referenced by the
/// selection, replaces the selection with a call to [newRuleName], and inserts
/// the new rule declaration immediately after the enclosing rule block.
///
/// Throws [ArgumentError] on invalid names, duplicates, selections outside a
/// rule body, or invalid PEG expressions.
String extractProductionInPeg(
  String source,
  int selectionStart,
  int selectionEnd,
  String newRuleName,
) {
  final validationError = validateProductionName(newRuleName);
  if (validationError != null) {
    throw ArgumentError.value(newRuleName, 'newRuleName', validationError);
  }
  final maxLen = source.length;
  var start = selectionStart.clamp(0, maxLen);
  var end = selectionEnd.clamp(start, maxLen);
  while (start < end && _isWsCodeUnit(source.codeUnitAt(start))) {
    start++;
  }
  while (end > start && _isWsCodeUnit(source.codeUnitAt(end - 1))) {
    end--;
  }
  if (start == end) {
    throw ArgumentError('Select a PEG expression before extracting.');
  }

  final defs = scanPegRuleDefinitions(source);
  if (defs.any((d) => d.name == newRuleName)) {
    throw ArgumentError.value(
      newRuleName,
      'newRuleName',
      'A production named "$newRuleName" already exists.',
    );
  }

  var enclosingIdx = -1;
  for (var i = 0; i < defs.length; i++) {
    final ruleStart = defs[i].offset;
    final ruleEnd = i + 1 < defs.length ? defs[i + 1].offset : source.length;
    if (start >= ruleStart && end <= ruleEnd) {
      enclosingIdx = i;
      break;
    }
  }
  if (enclosingIdx < 0) {
    throw ArgumentError('Selection must be inside a production rule body.');
  }

  final enclosingDef = defs[enclosingIdx];
  final rawNextRuleOffset = enclosingIdx + 1 < defs.length
      ? defs[enclosingIdx + 1].offset
      : source.length;
  final ruleEnd = enclosingIdx + 1 < defs.length
      ? _leadingCommentStart(source, enclosingDef.offset, rawNextRuleOffset)
      : source.length;
  final ruleSlice = source.substring(enclosingDef.offset, ruleEnd);
  final ruleTokens = lexPeg(ruleSlice);
  final assignTok = ruleTokens
      .where((t) => t.kind == PegTokenKind.assign)
      .firstOrNull;
  if (assignTok == null || start < enclosingDef.offset + assignTok.end) {
    throw ArgumentError('Selection must be strictly after the rule "=".');
  }
  if (end > ruleEnd) {
    throw ArgumentError('Selection must stay within the enclosing rule.');
  }

  final selectedExpr = source.substring(start, end);
  final GrammarExpr extractedExpr;
  try {
    extractedExpr = parsePeg('$newRuleName = $selectedExpr')
        .rules
        .first
        .expression;
  } on ParserException catch (error) {
    throw ArgumentError(
      'Selected text is not a valid PEG expression: ${error.message}',
    );
  }

  final forwardedParams = <String>[];
  if (enclosingDef.params.isNotEmpty) {
    final seen = <String>{};
    for (final tok in lexPeg(selectedExpr)) {
      if (tok.kind == PegTokenKind.ref) {
        final name = tok.text(selectedExpr);
        if (enclosingDef.params.contains(name) && seen.add(name)) {
          forwardedParams.add(name);
        }
      }
    }
  }

  final paramSuffix = forwardedParams.isEmpty
      ? ''
      : '(${forwardedParams.join(', ')})';
  final callSite = '$newRuleName$paramSuffix';
  final newRuleDecl = '$newRuleName$paramSuffix = $selectedExpr';

  final rewrittenRuleSlice =
      '${source.substring(enclosingDef.offset, start)}'
      '$callSite'
      '${source.substring(end, ruleEnd)}';
  try {
    final origRule = parsePeg(ruleSlice).rules.first;
    final rewrittenRule = parsePeg(rewrittenRuleSlice).rules.first;
    final inlined = transformExpr(
      rewrittenRule.expression,
      (node) => switch (node) {
        RefExpr(:final name, :final arguments)
            when name == newRuleName &&
                arguments.length == forwardedParams.length =>
          extractedExpr,
        _ => node,
      },
    );
    if (_normalizeGrouping(origRule.expression) !=
        _normalizeGrouping(inlined)) {
      throw ArgumentError(
        'Selected text crosses operator precedence boundaries. '
        'Adjust or parenthesize the selection.',
      );
    }
  } on ParserException catch (error) {
    throw ArgumentError(
      'Extracting selection produced an invalid rule: ${error.message}',
    );
  }

  final beforeInsert =
      '${source.substring(0, enclosingDef.offset)}$rewrittenRuleSlice';
  final afterInsert = source.substring(ruleEnd);
  final trimmedBefore = beforeInsert.replaceFirst(RegExp(r'\s+$'), '');
  if (afterInsert.isEmpty) {
    return '$trimmedBefore\n$newRuleDecl\n';
  }
  final normalizedAfter = afterInsert.replaceFirst(RegExp(r'^\s+'), '');
  return '$trimmedBefore\n\n$newRuleDecl\n\n$normalizedAfter';
}

/// Flattens associative nested [SequenceExpr] and [ChoiceExpr] nodes (with
/// matching `failureJoiner`) so precedence validation accepts valid sub-slices
/// while rejecting slices that change parse grouping.
GrammarExpr _normalizeGrouping(GrammarExpr expr) => transformExpr(
  expr,
  (node) => switch (node) {
    SequenceExpr(:final children) => SequenceExpr([
      for (final child in children)
        if (child is SequenceExpr) ...child.children else child,
    ]),
    ChoiceExpr(:final children, :final failureJoiner) => ChoiceExpr([
      for (final child in children)
        if (child is ChoiceExpr && child.failureJoiner == failureJoiner)
          ...child.children
        else
          child,
    ], failureJoiner: failureJoiner),
    _ => node,
  },
);

/// Finds the earliest offset of any contiguous leading comment lines directly
/// attached to the rule starting at [nextRuleOffset].
int _leadingCommentStart(String source, int minOffset, int nextRuleOffset) {
  final slice = source.substring(minOffset, nextRuleOffset);
  final tokens = lexPeg(slice);
  var boundary = nextRuleOffset;
  var cursor = nextRuleOffset - minOffset;
  for (var i = tokens.length - 1; i >= 0; i--) {
    final tok = tokens[i];
    if (tok.kind == PegTokenKind.whitespace) {
      cursor = tok.start;
      continue;
    }
    if (tok.kind == PegTokenKind.comment && tok.end <= cursor) {
      // Only treat comment as belonging to the next rule when it begins on
      // its own line (preceded only by horizontal whitespace after a newline).
      var lineStart = tok.start;
      while (lineStart > 0) {
        final prev = slice.codeUnitAt(lineStart - 1);
        if (prev == 0x20 || prev == 0x09) {
          lineStart--;
          continue;
        }
        break;
      }
      final atOwnLine =
          lineStart == 0 ||
          slice.codeUnitAt(lineStart - 1) == 0x0A ||
          slice.codeUnitAt(lineStart - 1) == 0x0D;
      if (!atOwnLine) break;
      boundary = minOffset + lineStart;
      cursor = lineStart;
      continue;
    }
    break;
  }
  return boundary;
}

bool _isWsCodeUnit(int code) =>
    code == 0x20 || code == 0x09 || code == 0x0A || code == 0x0D;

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
