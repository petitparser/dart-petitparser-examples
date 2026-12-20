import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';

import 'compiler.dart';
import 'model.dart';

final List<(CharacterPredicate, BuiltinChar)> _canonicalPredicates = [
  ((any() as SingleCharacterParser).predicate, BuiltinChar.any),
  ((digit() as SingleCharacterParser).predicate, BuiltinChar.digit),
  ((letter() as SingleCharacterParser).predicate, BuiltinChar.letter),
  ((word() as SingleCharacterParser).predicate, BuiltinChar.word),
  ((whitespace() as SingleCharacterParser).predicate, BuiltinChar.whitespace),
  ((uppercase() as SingleCharacterParser).predicate, BuiltinChar.uppercase),
  ((lowercase() as SingleCharacterParser).predicate, BuiltinChar.lowercase),
];

/// Decompiles any live PetitParser [root] graph into a finite [GrammarModel].
///
/// Promotes [root], every [LabeledParser], and shared or cyclic composite
/// nodes into named [GrammarRule]s so cyclic graphs always serialize cleanly.
GrammarModel decompileParser(
  Parser<Object?> root, {
  String name = 'DecompiledGrammar',
  List<String>? preferredRuleOrder,
}) {
  final nodes = allParser(root).toList();

  final promoted = Map<Parser, String>.identity();
  final usedNames = <String>{};

  String allocateName(String preferred) {
    final sanitized = _sanitizeRuleName(preferred);
    if (usedNames.add(sanitized)) return sanitized;
    var index = 2;
    while (!usedNames.add('${sanitized}_$index')) {
      index++;
    }
    return '${sanitized}_$index';
  }

  // Always promote root first.
  promoted[root] = allocateName(root is LabeledParser ? root.label : 'start');

  // Promote labeled parsers next.
  for (final node in nodes) {
    if (node == root) continue;
    if (node is LabeledParser) {
      promoted[node] = allocateName(node.label);
    }
  }

  // Keep action / comment / pick / permute wrappers and their direct children
  // (looking through nested CommentMarkerParser wrappers) inline unless needed
  // to break an unlabeled cycle, so Dart's static types for `.map`, `.map2..9`,
  // `.pick`, and `.permute` stay intact without synthesizing untyped helpers.
  final keepInline = Set<Parser>.identity();
  for (final node in nodes) {
    if (node is ActionMarkerParser ||
        node is CommentMarkerParser ||
        node is WorkbenchPickParser ||
        node is WorkbenchPermuteParser ||
        node is PickParser ||
        node is PermuteParser) {
      keepInline.add(node);
      for (final child in node.children) {
        var current = child;
        keepInline.add(current);
        while (current is CommentMarkerParser) {
          current = current.delegate;
          keepInline.add(current);
        }
      }
    }
  }

  // Count references from non-rule-body positions so a node shared only as the
  // direct root body of multiple labeled rules is not promoted into an
  // unreachable helper rule.
  final nonRootInDegree = Map<Parser, int>.identity();
  for (final node in nodes) {
    if (node is LabeledParser && promoted.containsKey(node)) continue;
    for (final child in node.children) {
      nonRootInDegree[child] = (nonRootInDegree[child] ?? 0) + 1;
    }
  }

  // Promote one cycle-breaker per remaining unlabeled cycle, then any heavily
  // shared non-inline composite nodes.
  var synthIndex = 1;
  while (true) {
    final breaker = _findCycleBreaker(nodes, promoted, keepInline);
    if (breaker == null) break;
    promoted[breaker] = allocateName('rule_${synthIndex++}');
  }
  for (final node in nodes) {
    if (promoted.containsKey(node)) continue;
    final isSharedComposite =
        (nonRootInDegree[node] ?? 0) >= 2 &&
        node.children.isNotEmpty &&
        !keepInline.contains(node);
    if (isSharedComposite) {
      promoted[node] = allocateName('rule_${synthIndex++}');
    }
  }

  final decompiler = _ParserDecompiler(promoted);
  final rules = <GrammarRule>[];
  for (final entry in promoted.entries) {
    final node = entry.key;
    final ruleName = entry.value;
    final inner = node is LabeledParser ? node.children.first : node;
    rules.add(
      GrammarRule(
        name: ruleName,
        expression: decompiler.convertNode(inner, isRuleBody: true),
      ),
    );
  }

  if (preferredRuleOrder != null && preferredRuleOrder.isNotEmpty) {
    final orderIndex = {
      for (var i = 0; i < preferredRuleOrder.length; i++)
        preferredRuleOrder[i]: i,
    };
    rules.sort((a, b) {
      final ia = orderIndex[a.name];
      final ib = orderIndex[b.name];
      if (ia != null && ib != null) return ia.compareTo(ib);
      if (ia != null) return -1;
      if (ib != null) return 1;
      return 0;
    });
  }

  return GrammarModel(name: name, rules: rules, startRule: promoted[root]);
}

/// Finds a single unpromoted node to break any cycle remaining in
/// `nodes \ promoted`, preferring nodes not in [keepInline].
Parser? _findCycleBreaker(
  List<Parser> nodes,
  Map<Parser, String> promoted,
  Set<Parser> keepInline,
) {
  final visiting = Set<Parser>.identity();
  final visited = Set<Parser>.identity();
  final stack = <Parser>[];
  Parser? breaker;

  void dfs(Parser node) {
    if (breaker != null || visited.contains(node)) return;
    if (promoted.containsKey(node)) return;
    if (!visiting.add(node)) {
      final start = stack.indexOf(node);
      if (start >= 0) {
        for (var i = start; i < stack.length; i++) {
          if (!keepInline.contains(stack[i])) {
            breaker = stack[i];
            return;
          }
        }
      }
      breaker = node;
      return;
    }
    stack.add(node);
    for (final child in node.children) {
      dfs(child);
      if (breaker != null) return;
    }
    stack.removeLast();
    visiting.remove(node);
    visited.add(node);
  }

  for (final node in nodes) {
    if (breaker != null) break;
    if (promoted.containsKey(node)) continue;
    dfs(node);
  }
  return breaker;
}

final class _ParserDecompiler {
  new(this.promoted);

  final Map<Parser, String> promoted;

  GrammarExpr convertNode(Parser node, {bool isRuleBody = false}) {
    if (!isRuleBody) {
      final refName = promoted[node];
      if (refName != null) {
        return RefExpr(refName);
      }
    }

    if (node is LabeledParser) {
      final child = node.children.firstOrNull;
      if (child == null) return const BuiltinCharExpr(BuiltinChar.epsilon);
      return convertNode(child);
    }

    if (node is SettableParser) {
      return convertNode(node.delegate);
    }

    if (node is StringIgnoreCaseParser) {
      return StringLiteralExpr(node.literal, ignoreCase: true);
    }

    if (node is StringParser) {
      return StringLiteralExpr(node.literal);
    }

    if (node is SingleCharacterParser) {
      return _predicateToExpr(node.predicate);
    }

    if (node is RepeatingCharacterParser) {
      final charExpr = _predicateToExpr(node.predicate);
      final max = node.max == unbounded ? null : node.max;
      return ModifierExpr(
        RepeatExpr(charExpr, node.min, max),
        GrammarModifier.flatten,
      );
    }

    if (node is EndOfInputParser) {
      return const BuiltinCharExpr(BuiltinChar.eof);
    }

    if (node is EpsilonParser) {
      return const BuiltinCharExpr(BuiltinChar.epsilon);
    }

    if (node is NewlineParser) {
      return const BuiltinCharExpr(BuiltinChar.newline);
    }

    if (node is FailureParser) {
      return FailureExpr(node.message);
    }

    if (node is PositionParser) {
      return const BuiltinCharExpr(BuiltinChar.position);
    }

    if (node is ActionMarkerParser) {
      return ActionExpr(
        convertNode(node.delegate),
        node.kind,
        node.code,
        arity: node.arity,
        message: node.message,
      );
    }

    if (node is CommentMarkerParser) {
      return CommentExpr(convertNode(node.delegate), node.comment);
    }

    if (node is WorkbenchPickParser) {
      return PickExpr(convertNode(node.delegate), node.index);
    }

    if (node is WorkbenchPermuteParser) {
      return PermuteExpr(convertNode(node.delegate), node.indexes);
    }

    if (node is OptionalParser) {
      return OptionalExpr(convertNode(node.delegate));
    }

    if (node is AndParser) {
      return LookaheadExpr(convertNode(node.delegate), positive: true);
    }

    if (node is NotParser) {
      return LookaheadExpr(convertNode(node.delegate), positive: false);
    }

    if (node is FlattenParser) {
      return ModifierExpr(
        convertNode(node.delegate),
        GrammarModifier.flatten,
        message: node.message,
      );
    }

    if (node is TokenParser) {
      return ModifierExpr(convertNode(node.delegate), GrammarModifier.token);
    }

    if (node is TrimmingParser) {
      final inner = convertNode(node.delegate);
      final leftIsWs =
          node.left is SingleCharacterParser &&
          (node.left as SingleCharacterParser).predicate.isEqualTo(
            (whitespace() as SingleCharacterParser).predicate,
          );
      final rightIsWs =
          node.right is SingleCharacterParser &&
          (node.right as SingleCharacterParser).predicate.isEqualTo(
            (whitespace() as SingleCharacterParser).predicate,
          );
      if (leftIsWs && rightIsWs) {
        return ModifierExpr(inner, GrammarModifier.trim);
      }
      return ModifierExpr(
        inner,
        GrammarModifier.trim,
        before: convertNode(node.left),
        after: convertNode(node.right),
      );
    }

    if (node is SkipParser) {
      final hasBefore = node.before is! EpsilonParser;
      final hasAfter = node.after is! EpsilonParser;
      final afterIsEof = node.after is EndOfInputParser;
      if (!hasBefore && afterIsEof) {
        return ModifierExpr(convertNode(node.delegate), GrammarModifier.end);
      }
      if (!hasBefore && !hasAfter) {
        return convertNode(node.delegate);
      }
      return ModifierExpr(
        convertNode(node.delegate),
        GrammarModifier.skip,
        before: hasBefore ? convertNode(node.before) : null,
        after: hasAfter ? convertNode(node.after) : null,
      );
    }

    if (node is SeparatedRepeatingParser) {
      final max = node.max == unbounded ? null : node.max;
      return SeparatedExpr(
        convertNode(node.delegate),
        convertNode(node.separator),
        min: node.min,
        max: max,
      );
    }

    if (node is GreedyRepeatingParser) {
      final max = node.max == unbounded ? null : node.max;
      return RepeatExpr(
        convertNode(node.delegate),
        node.min,
        max,
        mode: RepeatMode.greedy,
        limit: convertNode(node.limit),
      );
    }

    if (node is LazyRepeatingParser) {
      final max = node.max == unbounded ? null : node.max;
      return RepeatExpr(
        convertNode(node.delegate),
        node.min,
        max,
        mode: RepeatMode.lazy,
        limit: convertNode(node.limit),
      );
    }

    if (node is PossessiveRepeatingParser) {
      final max = node.max == unbounded ? null : node.max;
      return RepeatExpr(convertNode(node.delegate), node.min, max);
    }

    if (node is ChoiceParser) {
      final items = [for (final child in node.children) convertNode(child)];
      return items.length == 1 ? items.first : ChoiceExpr(items);
    }

    if (node is SequentialParser) {
      final items = [for (final child in node.children) convertNode(child)];
      return items.length == 1 ? items.first : SequenceExpr(items);
    }

    if (node is PermuteParser) {
      return PermuteExpr(convertNode(node.delegate), node.indexes);
    }

    if (node is PickParser) {
      return PickExpr(convertNode(node.delegate), node.index);
    }

    if (node is MapParser ||
        node is WhereParser ||
        node is CastParser ||
        node is CastListParser ||
        node is ConstantParser ||
        node is ContinuationParser) {
      return convertNode((node as DelegateParser).delegate);
    }

    if (node is DelegateParser) {
      return convertNode(node.delegate);
    }

    return const BuiltinCharExpr(BuiltinChar.any);
  }
}

GrammarExpr _predicateToExpr(CharacterPredicate predicate) {
  for (final (canonical, kind) in _canonicalPredicates) {
    if (predicate.isEqualTo(canonical)) {
      return BuiltinCharExpr(kind);
    }
  }

  // Reconstruct via Latin-1 scan + high-BMP probes using only public API.
  final matched = <int>[];
  final excluded = <int>[];
  for (var code = 0; code <= 0xFF; code++) {
    if (predicate.test(code)) {
      matched.add(code);
    } else {
      excluded.add(code);
    }
  }
  final matchesHigh =
      predicate.test(0x100) || predicate.test(0x1000) || predicate.test(0xFFFD);

  if (!matchesHigh && matched.length == 1) {
    return StringLiteralExpr(String.fromCharCode(matched.first));
  }
  if (matchesHigh && excluded.isNotEmpty) {
    // Check if the predicate actually matches all codes above 0xFF (negated
    // class) vs only a specific high-BMP range.
    if (predicate.test(0x100) &&
        predicate.test(0x1000) &&
        predicate.test(0xFFFD)) {
      return CharClassExpr('^${_rangesToPattern(excluded)}');
    }
  }
  if (matched.isNotEmpty && !matchesHigh) {
    return CharClassExpr(_rangesToPattern(matched));
  }
  if (matchesHigh) {
    // Scan full BMP to faithfully reconstruct Unicode ranges such as
    // `[\u0020-\uffff]` or `[\ud800-\udbff]`.
    final allMatched = List<int>.of(matched);
    final allExcluded = List<int>.of(excluded);
    for (var code = 0x100; code <= 0xFFFF; code++) {
      if (predicate.test(code)) {
        allMatched.add(code);
      } else {
        allExcluded.add(code);
      }
    }
    if (allExcluded.isNotEmpty && allExcluded.length < allMatched.length) {
      return CharClassExpr('^${_rangesToPattern(allExcluded)}');
    }
    if (allMatched.isNotEmpty) {
      return CharClassExpr(_rangesToPattern(allMatched));
    }
  }
  return const BuiltinCharExpr(BuiltinChar.any);
}

String _rangesToPattern(List<int> codes) {
  final buffer = StringBuffer();
  var i = 0;
  while (i < codes.length) {
    final start = codes[i];
    var end = start;
    while (i + 1 < codes.length && codes[i + 1] == end + 1) {
      i++;
      end = codes[i];
    }
    if (end - start >= 2) {
      buffer.write(_escapeClassCode(start));
      buffer.write('-');
      buffer.write(_escapeClassCode(end));
    } else if (end - start == 1) {
      buffer.write(_escapeClassCode(start));
      buffer.write(_escapeClassCode(end));
    } else {
      buffer.write(_escapeClassCode(start));
    }
    i++;
  }
  return buffer.toString();
}

String _escapeClassCode(int code) => switch (code) {
  0x0A => r'\n',
  0x0D => r'\r',
  0x09 => r'\t',
  0x5C => r'\\',
  0x5D => r'\]',
  0x2D => r'\-',
  0x5E => r'\^',
  _ when code < 0x20 || (code >= 0x7F && code <= 0xFF) =>
    '\\x${code.toRadixString(16).padLeft(2, '0')}',
  _ when code > 0xFF => '\\u${code.toRadixString(16).padLeft(4, '0')}',
  _ => String.fromCharCode(code),
};

String _sanitizeRuleName(String raw) {
  final cleaned = raw.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  if (cleaned.isEmpty) return 'rule';
  final first = cleaned.codeUnitAt(0);
  if ((first >= 0x30 && first <= 0x39) || first == 0x2D) {
    return 'r_$cleaned';
  }
  return cleaned;
}
