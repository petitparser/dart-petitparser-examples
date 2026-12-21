import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';

import 'compiler.dart';
import 'escaping.dart';
import 'model.dart';

final List<(CharacterPredicate, BuiltinChar, String)> _canonicalPredicates = [
  for (final (parser, kind) in [
    (any() as SingleCharacterParser, BuiltinChar.any),
    (digit() as SingleCharacterParser, BuiltinChar.digit),
    (letter() as SingleCharacterParser, BuiltinChar.letter),
    (word() as SingleCharacterParser, BuiltinChar.word),
    (whitespace() as SingleCharacterParser, BuiltinChar.whitespace),
    (uppercase() as SingleCharacterParser, BuiltinChar.uppercase),
    (lowercase() as SingleCharacterParser, BuiltinChar.lowercase),
  ])
    (parser.predicate, kind, parser.message),
];

final _defaultWhitespacePredicate =
    (whitespace() as SingleCharacterParser).predicate;

final _invalidRuleNameChars = RegExp(r'[^A-Za-z0-9_-]');

/// Decompiles any live PetitParser [root] graph into a finite [GrammarModel].
///
/// Promotes [root], every [LabeledParser] (or only those in [ruleNames] when
/// provided), and shared or cyclic composite nodes into named [GrammarRule]s so
/// cyclic graphs always serialize cleanly.
GrammarModel decompileParser(
  Parser<Object?> root, {
  String name = 'DecompiledGrammar',
  List<String>? preferredRuleOrder,
  Set<String>? ruleNames,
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

  // Promote labeled parsers next. When `ruleNames` is provided, only promote
  // top-level rule labels (at most once per rule name) so inline `.label('x')`
  // wrappers stay inline as ModifierExpr(label).
  final promotedRuleNames = <String>{};
  if (root is LabeledParser) {
    promotedRuleNames.add(root.label);
  }
  for (final node in nodes) {
    if (node == root) continue;
    if (node is LabeledParser) {
      if (ruleNames != null &&
          (!ruleNames.contains(node.label) ||
              !promotedRuleNames.add(node.label))) {
        continue;
      }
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
        node is WorkbenchOptionalDefaultParser ||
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
      return ModifierExpr(
        convertNode(child),
        GrammarModifier.label,
        label: node.label,
      );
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
      final (charExpr, defaultMsg) = _predicateToExprWithDefaultMessage(
        node.predicate,
      );
      final max = node.max == unbounded ? null : node.max;
      final customMsg = defaultMsg != null && node.message == defaultMsg
          ? null
          : node.message;
      return RepeatExpr(
        charExpr,
        node.min,
        max,
        asString: true,
        message: customMsg,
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

    if (node is WorkbenchOptionalDefaultParser) {
      final inner = node.delegate;
      if (inner is OptionalParser) {
        return OptionalExpr(
          convertNode(inner.delegate),
          defaultValue: node.defaultValue,
        );
      }
      return OptionalExpr(convertNode(inner), defaultValue: node.defaultValue);
    }

    if (node is OptionalParser) {
      final inner = node.delegate;
      if (inner is SkipParser &&
          inner.before is EpsilonParser &&
          inner.delegate is SeparatedRepeatingParser &&
          inner.after is OptionalParser) {
        final sepRep = inner.delegate as SeparatedRepeatingParser;
        final afterOpt = inner.after as OptionalParser;
        if (sepRep.min == 1 && afterOpt.delegate.isEqualTo(sepRep.separator)) {
          final max = sepRep.max == unbounded ? null : sepRep.max;
          return SeparatedExpr(
            convertNode(sepRep.delegate),
            convertNode(sepRep.separator),
            min: 0,
            max: max,
            optionalSeparatorAtEnd: true,
          );
        }
      }
      return OptionalExpr(convertNode(inner));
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
            _defaultWhitespacePredicate,
          );
      final rightIsWs =
          node.right is SingleCharacterParser &&
          (node.right as SingleCharacterParser).predicate.isEqualTo(
            _defaultWhitespacePredicate,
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
      final afterNode = node.after;
      if (!hasBefore && afterNode is EndOfInputParser) {
        final customMsg = afterNode.message == 'end of input expected'
            ? null
            : afterNode.message;
        return ModifierExpr(
          convertNode(node.delegate),
          GrammarModifier.end,
          message: customMsg,
        );
      }
      if (!hasBefore &&
          node.delegate is SeparatedRepeatingParser &&
          afterNode is OptionalParser) {
        final sepRep = node.delegate as SeparatedRepeatingParser;
        if (afterNode.delegate.isEqualTo(sepRep.separator)) {
          final max = sepRep.max == unbounded ? null : sepRep.max;
          return SeparatedExpr(
            convertNode(sepRep.delegate),
            convertNode(sepRep.separator),
            min: sepRep.min,
            max: max,
            optionalSeparatorAtEnd: true,
          );
        }
      }
      if (!hasBefore && !hasAfter) {
        return convertNode(node.delegate);
      }
      return ModifierExpr(
        convertNode(node.delegate),
        GrammarModifier.skip,
        before: hasBefore ? convertNode(node.before) : null,
        after: hasAfter ? convertNode(afterNode) : null,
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
      final joiner = identical(node.failureJoiner, selectFirst)
          ? ChoiceFailureJoiner.selectFirst
          : identical(node.failureJoiner, selectFarthest)
          ? ChoiceFailureJoiner.selectFarthest
          : identical(node.failureJoiner, selectFarthestJoined)
          ? ChoiceFailureJoiner.selectFarthestJoined
          : ChoiceFailureJoiner.selectLast;
      return items.length == 1
          ? items.first
          : ChoiceExpr(items, failureJoiner: joiner);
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

    if (node is DelegateParser) {
      return convertNode(node.delegate);
    }

    return const BuiltinCharExpr(BuiltinChar.any);
  }
}

GrammarExpr _predicateToExpr(CharacterPredicate predicate) =>
    _predicateToExprWithDefaultMessage(predicate).$1;

final _predicateCache = Expando<(GrammarExpr, String?)>();

(GrammarExpr, String?) _predicateToExprWithDefaultMessage(
  CharacterPredicate predicate,
) {
  final cached = _predicateCache[predicate];
  if (cached != null) return cached;
  final computed = _computePredicateToExprWithDefaultMessage(predicate);
  _predicateCache[predicate] = computed;
  return computed;
}

(GrammarExpr, String?) _computePredicateToExprWithDefaultMessage(
  CharacterPredicate predicate,
) {
  for (final (canonical, kind, defaultMsg) in _canonicalPredicates) {
    if (predicate.isEqualTo(canonical)) {
      return (BuiltinCharExpr(kind), defaultMsg);
    }
  }

  // Stream ranges across the full BMP (0x0000..0xFFFF) so arbitrary Unicode
  // character classes such as `[\u0300-\u036f]` or `[\u0100-\u04ff\u0600-\ufffd]`
  // are reconstructed faithfully without heuristic probes.
  final matchedRanges = <(int, int)>[];
  final excludedRanges = <(int, int)>[];
  var matchedCount = 0;
  var excludedCount = 0;

  var inMatch = predicate.test(0);
  var runStart = 0;
  for (var code = 1; code <= 0xFFFF; code++) {
    final m = predicate.test(code);
    if (m != inMatch) {
      if (inMatch) {
        matchedRanges.add((runStart, code - 1));
        matchedCount += code - runStart;
      } else {
        excludedRanges.add((runStart, code - 1));
        excludedCount += code - runStart;
      }
      inMatch = m;
      runStart = code;
    }
  }
  if (inMatch) {
    matchedRanges.add((runStart, 0xFFFF));
    matchedCount += 0xFFFF - runStart + 1;
  } else {
    excludedRanges.add((runStart, 0xFFFF));
    excludedCount += 0xFFFF - runStart + 1;
  }

  if (matchedCount == 0) {
    return (const FailureExpr('empty character class'), null);
  }
  if (excludedCount == 0) {
    return (
      const BuiltinCharExpr(BuiltinChar.any),
      (any() as SingleCharacterParser).message,
    );
  }
  if (matchedCount == 1) {
    final ch = String.fromCharCode(matchedRanges.first.$1);
    return (StringLiteralExpr(ch), (char(ch) as SingleCharacterParser).message);
  }
  if (excludedCount < matchedCount) {
    final pat = '^${_rangesToPattern(excludedRanges)}';
    String? defaultMsg;
    try {
      final p = patternParser(pat);
      if (p is SingleCharacterParser) defaultMsg = p.message;
    } on FormatException {
      defaultMsg = null;
    }
    return (CharClassExpr(pat), defaultMsg);
  }
  final pat = _rangesToPattern(matchedRanges);
  String? defaultMsg;
  try {
    final p = patternParser(pat);
    if (p is SingleCharacterParser) defaultMsg = p.message;
  } on FormatException {
    defaultMsg = null;
  }
  return (CharClassExpr(pat), defaultMsg);
}

String _rangesToPattern(List<(int, int)> ranges) {
  final buffer = StringBuffer();
  for (final (start, end) in ranges) {
    if (end - start >= 2) {
      buffer
        ..write(escapeCharClassCode(start))
        ..write('-')
        ..write(escapeCharClassCode(end));
    } else if (end - start == 1) {
      buffer
        ..write(escapeCharClassCode(start))
        ..write(escapeCharClassCode(end));
    } else {
      buffer.write(escapeCharClassCode(start));
    }
  }
  return buffer.toString();
}

String _sanitizeRuleName(String raw) {
  final cleaned = raw.replaceAll(_invalidRuleNameChars, '_');
  if (cleaned.isEmpty) return 'rule';
  final first = cleaned.codeUnitAt(0);
  if ((first >= 0x30 && first <= 0x39) || first == 0x2D) {
    return 'r_$cleaned';
  }
  return cleaned;
}
