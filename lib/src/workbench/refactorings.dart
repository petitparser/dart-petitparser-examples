import 'dependency_graph.dart';
import 'model.dart';

const _reservedProductionNames = <String>{
  'any',
  'digit',
  'letter',
  'word',
  'whitespace',
  'uppercase',
  'lowercase',
  'newline',
  'eof',
  'epsilon',
  'position',
  'failure',
};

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
  if (_reservedProductionNames.contains(name)) {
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
/// Skips comments, string literals, character classes, and `@modifier` names,
/// and respects formal parameter shadowing on parameterized rules.
/// Throws [ArgumentError] if [newName] is invalid.
String renameProductionInPeg(String source, String oldName, String newName) {
  final validationError = validateProductionName(newName);
  if (validationError != null) {
    throw ArgumentError.value(newName, 'newName', validationError);
  }
  if (oldName == newName) return source;

  final out = StringBuffer();
  final len = source.length;
  var i = 0;
  var currentShadowed = <String>{};

  while (i < len) {
    final ch = source.codeUnitAt(i);

    // Line comments: // ... or # ...
    if (ch == 0x23 /* # */ ||
        (ch == 0x2F /* / */ &&
            i + 1 < len &&
            source.codeUnitAt(i + 1) == 0x2F)) {
      final start = i;
      while (i < len &&
          source.codeUnitAt(i) != 0x0A &&
          source.codeUnitAt(i) != 0x0D) {
        i++;
      }
      out.write(source.substring(start, i));
      continue;
    }

    // Block comments: /* ... */
    if (ch == 0x2F /* / */ && i + 1 < len && source.codeUnitAt(i + 1) == 0x2A) {
      final start = i;
      i += 2;
      while (i + 1 < len &&
          !(source.codeUnitAt(i) == 0x2A && source.codeUnitAt(i + 1) == 0x2F)) {
        i++;
      }
      i = i + 1 < len ? i + 2 : len;
      out.write(source.substring(start, i));
      continue;
    }

    // Triple-quoted string literals: '''...''' or """..."""
    if ((ch == 0x27 /* ' */ || ch == 0x22 /* " */ ) &&
        i + 2 < len &&
        source.codeUnitAt(i + 1) == ch &&
        source.codeUnitAt(i + 2) == ch) {
      final start = i;
      final quote = ch;
      i += 3;
      while (i < len) {
        final c = source.codeUnitAt(i);
        if (c == 0x5C /* \ */ && i + 1 < len) {
          i += 2;
        } else if (c == quote &&
            i + 2 < len &&
            source.codeUnitAt(i + 1) == quote &&
            source.codeUnitAt(i + 2) == quote) {
          i += 3;
          if (i < len && source.codeUnitAt(i) == 0x69 /* i */ ) {
            i++;
          }
          break;
        } else {
          i++;
        }
      }
      out.write(source.substring(start, i));
      continue;
    }

    // String literals: '...' or "..."
    if (ch == 0x27 /* ' */ || ch == 0x22 /* " */ ) {
      final start = i;
      final quote = ch;
      i++;
      while (i < len) {
        final c = source.codeUnitAt(i++);
        if (c == 0x5C /* \ */ && i < len) {
          i++;
        } else if (c == quote) {
          if (i < len && source.codeUnitAt(i) == 0x69 /* i */ ) {
            i++;
          }
          break;
        }
      }
      out.write(source.substring(start, i));
      continue;
    }

    // Character classes: [...]
    if (ch == 0x5B /* [ */ ) {
      final start = i;
      i++;
      while (i < len) {
        final c = source.codeUnitAt(i++);
        if (c == 0x5C /* \ */ && i < len) {
          i++;
        } else if (c == 0x5D /* ] */ ) {
          break;
        }
      }
      out.write(source.substring(start, i));
      continue;
    }

    // Modifiers: @trim, @flatten, ...
    if (ch == 0x40 /* @ */ ) {
      final start = i;
      i++;
      while (i < len && _isWord(source.codeUnitAt(i))) {
        i++;
      }
      out.write(source.substring(start, i));
      continue;
    }

    // Identifiers (rule definitions, parameter lists, or references)
    if (_isIdentStart(ch)) {
      final start = i;
      i++;
      while (i < len && _isIdentPart(source.codeUnitAt(i))) {
        i++;
      }
      final word = source.substring(start, i);

      // Check for rule definition header: name [ (p1, p2) ] (<- | ::= | =)
      final header = _matchRuleHeader(source, i);
      if (header != null) {
        currentShadowed = header.params;
        out.write(word == oldName ? newName : word);
        // Copy optional parameter list and assign operator verbatim so
        // formal parameters are never mistakenly renamed.
        out.write(source.substring(i, header.endIndex));
        i = header.endIndex;
        continue;
      }

      // Skip named modifier argument labels such as `before:` / `after:`.
      if (_isNamedArgLabel(source, i)) {
        out.write(word);
        continue;
      }

      if (word == oldName && !currentShadowed.contains(oldName)) {
        out.write(newName);
      } else {
        out.write(word);
      }
      continue;
    }

    out.writeCharCode(ch);
    i++;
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
  final updatedRules = <GrammarRule>[];
  for (final rule in model.rules) {
    if (rule.name == ruleName && rule.name != effectiveStart) {
      continue;
    }
    updatedRules.add(
      rule.copyWith(
        expression: _inlineExprRefs(
          rule.expression,
          targetName: ruleName,
          replacement: target.expression,
          shadowed: rule.parameterNames.toSet(),
        ),
      ),
    );
  }
  return model.copyWith(rules: updatedRules);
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
}) {
  GrammarExpr walk(GrammarExpr e) => _renameExprRefs(
    e,
    oldName: oldName,
    newName: newName,
    shadowed: shadowed,
  );

  return switch (expr) {
    RefExpr(:final name, :final arguments) => RefExpr(
      name == oldName && !shadowed.contains(name) ? newName : name,
      arguments: [for (final a in arguments) walk(a)],
    ),
    StringLiteralExpr() ||
    CharClassExpr() ||
    BuiltinCharExpr() ||
    FailureExpr() => expr,
    SequenceExpr(:final children) => SequenceExpr([
      for (final c in children) walk(c),
    ]),
    ChoiceExpr(:final children) => ChoiceExpr([
      for (final c in children) walk(c),
    ]),
    RepeatExpr(
      :final child,
      :final min,
      :final max,
      :final mode,
      :final limit,
    ) =>
      RepeatExpr(
        walk(child),
        min,
        max,
        mode: mode,
        limit: limit == null ? null : walk(limit),
      ),
    SeparatedExpr(
      :final element,
      :final separator,
      :final min,
      :final max,
      :final includeSeparators,
      :final optionalSeparatorAtEnd,
    ) =>
      SeparatedExpr(
        walk(element),
        walk(separator),
        min: min,
        max: max,
        includeSeparators: includeSeparators,
        optionalSeparatorAtEnd: optionalSeparatorAtEnd,
      ),
    OptionalExpr(:final child) => OptionalExpr(walk(child)),
    LookaheadExpr(:final child, :final positive) => LookaheadExpr(
      walk(child),
      positive: positive,
    ),
    ModifierExpr(
      :final child,
      :final kind,
      :final before,
      :final after,
      :final label,
      :final message,
    ) =>
      ModifierExpr(
        walk(child),
        kind,
        before: before == null ? null : walk(before),
        after: after == null ? null : walk(after),
        label: label,
        message: message,
      ),
    PickExpr(:final child, :final index) => PickExpr(walk(child), index),
    PermuteExpr(:final child, :final indexes) => PermuteExpr(
      walk(child),
      indexes,
    ),
    CommentExpr(:final child, :final comment) => CommentExpr(
      walk(child),
      comment,
    ),
    ActionExpr(
      :final child,
      :final kind,
      :final code,
      :final arity,
      :final message,
    ) =>
      ActionExpr(walk(child), kind, code, arity: arity, message: message),
  };
}

GrammarExpr _inlineExprRefs(
  GrammarExpr expr, {
  required String targetName,
  required GrammarExpr replacement,
  required Set<String> shadowed,
}) {
  GrammarExpr walk(GrammarExpr e) => _inlineExprRefs(
    e,
    targetName: targetName,
    replacement: replacement,
    shadowed: shadowed,
  );

  return switch (expr) {
    RefExpr(:final name, :final arguments)
        when name == targetName &&
            arguments.isEmpty &&
            !shadowed.contains(name) =>
      replacement,
    RefExpr(:final name, :final arguments) => RefExpr(
      name,
      arguments: [for (final a in arguments) walk(a)],
    ),
    StringLiteralExpr() ||
    CharClassExpr() ||
    BuiltinCharExpr() ||
    FailureExpr() => expr,
    SequenceExpr(:final children) => SequenceExpr([
      for (final c in children) walk(c),
    ]),
    ChoiceExpr(:final children) => ChoiceExpr([
      for (final c in children) walk(c),
    ]),
    RepeatExpr(
      :final child,
      :final min,
      :final max,
      :final mode,
      :final limit,
    ) =>
      RepeatExpr(
        walk(child),
        min,
        max,
        mode: mode,
        limit: limit == null ? null : walk(limit),
      ),
    SeparatedExpr(
      :final element,
      :final separator,
      :final min,
      :final max,
      :final includeSeparators,
      :final optionalSeparatorAtEnd,
    ) =>
      SeparatedExpr(
        walk(element),
        walk(separator),
        min: min,
        max: max,
        includeSeparators: includeSeparators,
        optionalSeparatorAtEnd: optionalSeparatorAtEnd,
      ),
    OptionalExpr(:final child) => OptionalExpr(walk(child)),
    LookaheadExpr(:final child, :final positive) => LookaheadExpr(
      walk(child),
      positive: positive,
    ),
    ModifierExpr(
      :final child,
      :final kind,
      :final before,
      :final after,
      :final label,
      :final message,
    ) =>
      ModifierExpr(
        walk(child),
        kind,
        before: before == null ? null : walk(before),
        after: after == null ? null : walk(after),
        label: label,
        message: message,
      ),
    PickExpr(:final child, :final index) => PickExpr(walk(child), index),
    PermuteExpr(:final child, :final indexes) => PermuteExpr(
      walk(child),
      indexes,
    ),
    CommentExpr(:final child, :final comment) => CommentExpr(
      walk(child),
      comment,
    ),
    ActionExpr(
      :final child,
      :final kind,
      :final code,
      :final arity,
      :final message,
    ) =>
      ActionExpr(walk(child), kind, code, arity: arity, message: message),
  };
}

bool _isIdentStart(int c) =>
    (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c == 0x5F;

bool _isWord(int c) => _isIdentStart(c) || (c >= 0x30 && c <= 0x39);

bool _isIdentPart(int c) => _isWord(c) || c == 0x2D;

bool _isNamedArgLabel(String source, int index) {
  final len = source.length;
  var i = index;
  while (i < len &&
      (source.codeUnitAt(i) == 0x20 || source.codeUnitAt(i) == 0x09)) {
    i++;
  }
  if (i >= len || source.codeUnitAt(i) != 0x3A /* : */ ) return false;
  // Do not confuse `::=` with a named argument colon.
  return !(i + 1 < len && source.codeUnitAt(i + 1) == 0x3A);
}

({Set<String> params, int endIndex})? _matchRuleHeader(
  String source,
  int index,
) {
  final len = source.length;
  var i = index;
  while (i < len &&
      (source.codeUnitAt(i) == 0x20 || source.codeUnitAt(i) == 0x09)) {
    i++;
  }
  final params = <String>{};
  if (i < len && source.codeUnitAt(i) == 0x28 /* ( */ ) {
    final paramStart = i + 1;
    var depth = 1;
    i++;
    while (i < len && depth > 0) {
      final c = source.codeUnitAt(i);
      if (c == 0x23 ||
          (c == 0x2F && i + 1 < len && source.codeUnitAt(i + 1) == 0x2F)) {
        while (i < len &&
            source.codeUnitAt(i) != 0x0A &&
            source.codeUnitAt(i) != 0x0D) {
          i++;
        }
      } else if (c == 0x2F && i + 1 < len && source.codeUnitAt(i + 1) == 0x2A) {
        i += 2;
        while (i + 1 < len &&
            !(source.codeUnitAt(i) == 0x2A &&
                source.codeUnitAt(i + 1) == 0x2F)) {
          i++;
        }
        i = i + 1 < len ? i + 2 : len;
      } else if (c == 0x27 || c == 0x22) {
        i = _skipPegString(source, i);
      } else if (c == 0x28) {
        depth++;
        i++;
      } else if (c == 0x29) {
        depth--;
        i++;
      } else {
        i++;
      }
    }
    if (depth != 0) return null;
    final rawParams = source.substring(paramStart, i - 1);
    for (final part in _splitTopLevelParams(rawParams)) {
      final paramName = _extractParamIdentifier(part);
      if (paramName != null) {
        params.add(paramName);
      }
    }
    while (i < len &&
        (source.codeUnitAt(i) == 0x20 || source.codeUnitAt(i) == 0x09)) {
      i++;
    }
  }
  if (i + 1 < len &&
      source.codeUnitAt(i) == 0x3C &&
      source.codeUnitAt(i + 1) == 0x2D) {
    return (params: params, endIndex: i + 2);
  }
  if (i + 2 < len &&
      source.codeUnitAt(i) == 0x3A &&
      source.codeUnitAt(i + 1) == 0x3A &&
      source.codeUnitAt(i + 2) == 0x3D) {
    return (params: params, endIndex: i + 3);
  }
  if (i < len && source.codeUnitAt(i) == 0x3D) {
    return (params: params, endIndex: i + 1);
  }
  return null;
}

List<String> _splitTopLevelParams(String raw) {
  final parts = <String>[];
  var start = 0;
  var depth = 0;
  var i = 0;
  while (i < raw.length) {
    final c = raw.codeUnitAt(i);
    if (c == 0x23 ||
        (c == 0x2F && i + 1 < raw.length && raw.codeUnitAt(i + 1) == 0x2F)) {
      while (i < raw.length &&
          raw.codeUnitAt(i) != 0x0A &&
          raw.codeUnitAt(i) != 0x0D) {
        i++;
      }
    } else if (c == 0x2F &&
        i + 1 < raw.length &&
        raw.codeUnitAt(i + 1) == 0x2A) {
      i += 2;
      while (i + 1 < raw.length &&
          !(raw.codeUnitAt(i) == 0x2A && raw.codeUnitAt(i + 1) == 0x2F)) {
        i++;
      }
      i = i + 1 < raw.length ? i + 2 : raw.length;
    } else if (c == 0x27 || c == 0x22) {
      i = _skipPegString(raw, i);
    } else if (c == 0x28) {
      depth++;
      i++;
    } else if (c == 0x29) {
      if (depth > 0) depth--;
      i++;
    } else if (c == 0x2C && depth == 0) {
      parts.add(raw.substring(start, i));
      i++;
      start = i;
    } else {
      i++;
    }
  }
  parts.add(raw.substring(start));
  return parts;
}

int _skipPegString(String source, int start) {
  final len = source.length;
  final quote = source.codeUnitAt(start);
  final isTriple =
      start + 2 < len &&
      source.codeUnitAt(start + 1) == quote &&
      source.codeUnitAt(start + 2) == quote;
  var i = start + (isTriple ? 3 : 1);
  while (i < len) {
    final c = source.codeUnitAt(i);
    if (c == 0x5C && i + 1 < len) {
      i += 2;
    } else if (isTriple) {
      if (c == quote &&
          i + 2 < len &&
          source.codeUnitAt(i + 1) == quote &&
          source.codeUnitAt(i + 2) == quote) {
        return i + 3;
      }
      i++;
    } else {
      i++;
      if (c == quote) return i;
    }
  }
  return len;
}

String? _extractParamIdentifier(String rawParam) {
  final trimmed = rawParam.trim();
  if (trimmed.isEmpty) return null;
  // Parameter may be prefixed with `@type(...)` before the identifier name.
  var i = trimmed.length - 1;
  while (i >= 0 && _isIdentPart(trimmed.codeUnitAt(i))) {
    i--;
  }
  final name = trimmed.substring(i + 1);
  if (name.isEmpty || !_isIdentStart(name.codeUnitAt(0))) return null;
  return name;
}
