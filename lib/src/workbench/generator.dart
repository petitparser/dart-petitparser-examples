import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:more/graph.dart';
import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';

import 'compiler.dart';

/// A sample string synthesized from a grammar production rule.
@immutable
final class GeneratedExample {
  /// Creates a [GeneratedExample].
  const new({
    required this.text,
    required this.verified,
    required this.seed,
    required this.attempts,
  });

  /// Generated input string.
  final String text;

  /// Whether the target parser accepted [text].
  final bool verified;

  /// RNG seed used to synthesize this example.
  final int seed;

  /// Number of synthesis attempts required.
  final int attempts;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GeneratedExample &&
          text == other.text &&
          verified == other.verified &&
          seed == other.seed &&
          attempts == other.attempts;

  @override
  int get hashCode => Object.hash(text, verified, seed, attempts);

  @override
  String toString() =>
      'GeneratedExample(${verified ? 'valid' : 'unverified'}, "$text")';
}

const _infDepth = 1 << 28;

final class _PreparedGenerator {
  const new({
    required this.target,
    required this.generator,
    required this.guarded,
    required this.guard,
  });

  final Parser<Object?> target;
  final _ParserGenerator generator;
  final Parser<Object?> guarded;
  final _StepGuard guard;
}

_PreparedGenerator? _prepareGenerator(
  CompiledGrammar compiled, {
  String? ruleName,
  required int maxDepth,
  required int maxRepeat,
  required int maxLookaheadRetries,
  required int maxVerificationSteps,
}) {
  final target = _resolveTarget(compiled, ruleName);
  if (target == null) return null;

  final poolCache = <CharacterPredicate, List<int>>{};
  final cyclicNodes = _computeCyclicNodes(target);
  final minDepths = _computeMinDepths(target, cyclicNodes, poolCache);
  if ((minDepths[target] ?? _infDepth) >= _infDepth) {
    return null;
  }

  final generator = _ParserGenerator(
    cyclicNodes: cyclicNodes,
    minDepths: minDepths,
    maxDepth: math.max(1, maxDepth),
    maxRepeat: math.max(0, maxRepeat),
    maxLookaheadRetries: math.max(1, maxLookaheadRetries),
    poolCache: poolCache,
  );
  final (guarded, guard) = _buildVerifier(target, maxVerificationSteps);
  return _PreparedGenerator(
    target: target,
    generator: generator,
    guarded: guarded,
    guard: guard,
  );
}

/// Synthesizes a single valid sample string for [ruleName] (or
/// [CompiledGrammar.startRule]) using seeded random generation.
///
/// Uses minimum-depth dynamic programming across [ChoiceParser] branches so
/// recursive productions terminate cleanly once `depth >= maxDepth`, applies
/// character-predicate subtraction for common `!endChar any` patterns, and
/// falls back to bounded generate-and-verify retries for general lookaheads.
GeneratedExample? generateExample(
  CompiledGrammar compiled, {
  String? ruleName,
  int seed = 42,
  int maxDepth = 6,
  int maxRepeat = 4,
  int maxLookaheadRetries = 16,
  int maxVerificationSteps = 50000,
}) {
  final prepared = _prepareGenerator(
    compiled,
    ruleName: ruleName,
    maxDepth: maxDepth,
    maxRepeat: maxRepeat,
    maxLookaheadRetries: maxLookaheadRetries,
    maxVerificationSteps: maxVerificationSteps,
  );
  if (prepared == null) return null;

  const maxCandidateAttempts = 8;
  GeneratedExample? fallback;
  for (var attempt = 1; attempt <= maxCandidateAttempts; attempt++) {
    final attemptSeed = seed + (attempt - 1) * 7919;
    final rng = math.Random(attemptSeed);
    final candidate = prepared.generator.generate(prepared.target, rng);
    if (candidate == null) continue;
    final ok = _verifyWithGuard(prepared.guarded, prepared.guard, candidate);
    final example = GeneratedExample(
      text: candidate,
      verified: ok,
      seed: attemptSeed,
      attempts: attempt,
    );
    if (ok) return example;
    fallback ??= example;
  }
  return fallback;
}

/// Synthesizes up to [count] distinct sample strings for [ruleName] (or
/// [CompiledGrammar.startRule]).
List<GeneratedExample> generateExamples(
  CompiledGrammar compiled, {
  String? ruleName,
  int count = 5,
  int seed = 42,
  int maxDepth = 6,
  int maxRepeat = 4,
  int maxLookaheadRetries = 16,
  int maxVerificationSteps = 50000,
}) {
  if (count <= 0) return const [];
  final prepared = _prepareGenerator(
    compiled,
    ruleName: ruleName,
    maxDepth: maxDepth,
    maxRepeat: maxRepeat,
    maxLookaheadRetries: maxLookaheadRetries,
    maxVerificationSteps: maxVerificationSteps,
  );
  if (prepared == null) return const [];

  final verified = <GeneratedExample>[];
  final unverified = <GeneratedExample>[];
  final seen = <String>{};
  final maxTrials = math.max(count * 32, 96);
  final maxConsecutiveStale = math.max(count * 10, 32);
  var staleTrials = 0;

  for (var trial = 0; trial < maxTrials && verified.length < count; trial++) {
    final trialSeed = seed + trial * 104729;
    final rng = math.Random(trialSeed);
    final candidate = prepared.generator.generate(prepared.target, rng);
    if (candidate == null || !seen.add(candidate)) {
      if (++staleTrials >= maxConsecutiveStale) break;
      continue;
    }
    staleTrials = 0;
    final ok = _verifyWithGuard(prepared.guarded, prepared.guard, candidate);
    final example = GeneratedExample(
      text: candidate,
      verified: ok,
      seed: trialSeed,
      attempts: trial + 1,
    );
    if (ok) {
      verified.add(example);
    } else if (unverified.length < count) {
      unverified.add(example);
    }
  }

  if (verified.length >= count) return verified;
  final combined = [...verified];
  for (final extra in unverified) {
    if (combined.length >= count) break;
    combined.add(extra);
  }
  return combined;
}

Parser<Object?>? _resolveTarget(CompiledGrammar compiled, String? ruleName) {
  if (compiled.model.rules.isEmpty) return null;
  if (ruleName == null) return compiled.parser;
  return compiled.rules[ruleName];
}

final class _VerifyBudgetExceeded implements Exception {
  const new();
}

final class _StepGuard {
  int steps = 0;
}

(Parser<Object?>, _StepGuard) _buildVerifier(
  Parser<Object?> target,
  int maxSteps,
) {
  final guard = _StepGuard();
  final guarded = transformParser(
    target,
    <P>(parser) => parser.callCC((continuation, context) {
      if (++guard.steps > maxSteps) throw const _VerifyBudgetExceeded();
      return continuation(context);
    }),
  );
  return (guarded, guard);
}

bool _verifyWithGuard(Parser<Object?> guarded, _StepGuard guard, String text) {
  guard.steps = 0;
  try {
    final result = guarded.parse(text);
    return result is Success && result.position == text.length;
  } on _VerifyBudgetExceeded {
    return false;
  }
}

/// Computes the set of parser nodes that participate in a recursion cycle
/// using `tarjanStronglyConnected` from `package:more/graph.dart`.
Set<Parser> _computeCyclicNodes(Parser root) {
  final cyclic = Set<Parser>.identity();
  for (final component in tarjanStronglyConnected<Parser>(
    allParser(root),
    successorsOf: (p) => p.children,
    vertexStrategy: StorageStrategy<Parser>.identity(),
  )) {
    if (component.length > 1 ||
        (component.length == 1 &&
            component.first.children.any(
              (c) => identical(c, component.first),
            ))) {
      cyclic.addAll(component);
    }
  }
  return cyclic;
}

/// Computes minimum recursion depth required for each parser node to produce a
/// finite terminal string via bottom-up fixed-point relaxation.
Map<Parser, int> _computeMinDepths(
  Parser root,
  Set<Parser> cyclicNodes,
  Map<CharacterPredicate, List<int>> poolCache,
) {
  final nodes = allParser(root).toList();
  final depths = Map<Parser, int>.identity();
  for (final node in nodes) {
    depths[node] = _infDepth;
  }

  for (var iter = 0; iter <= nodes.length + 1; iter++) {
    var changed = false;
    for (final node in nodes) {
      final next = _nodeMinDepth(node, depths, cyclicNodes, poolCache);
      if (next < (depths[node] ?? _infDepth)) {
        depths[node] = next;
        changed = true;
      }
    }
    if (!changed) break;
  }
  return depths;
}

int _nodeMinDepth(
  Parser node,
  Map<Parser, int> depths,
  Set<Parser> cyclicNodes,
  Map<CharacterPredicate, List<int>> poolCache,
) {
  int d(Parser child) => depths[child] ?? _infDepth;
  List<int> poolFor(CharacterPredicate predicate) => poolCache.putIfAbsent(
    predicate,
    () => _samplePoolForPredicate(predicate),
  );

  if (node is FailureParser) return _infDepth;
  if (node is StringParser ||
      node is EndOfInputParser ||
      node is EpsilonParser ||
      node is NewlineParser ||
      node is PositionParser) {
    return 0;
  }
  if (node is SingleCharacterParser) {
    return poolFor(node.predicate).isEmpty ? _infDepth : 0;
  }
  if (node is RepeatingCharacterParser) {
    if (node.min == 0) return 0;
    return poolFor(node.predicate).isEmpty ? _infDepth : 0;
  }
  if (node is OptionalParser) return 0;
  if (node is NotParser) return 0;
  if (node is AndParser) return d(node.delegate);
  if (node is LabeledParser) {
    final child = node.children.firstOrNull;
    if (child == null) return 0;
    final cd = d(child);
    if (cd >= _infDepth) return _infDepth;
    return cyclicNodes.contains(node) ? cd + 1 : cd;
  }
  if (node is SettableParser) {
    final child = node.delegate;
    final cd = d(child);
    if (cd >= _infDepth) return _infDepth;
    return (child is! LabeledParser && cyclicNodes.contains(node))
        ? cd + 1
        : cd;
  }
  if (node is ChoiceParser) {
    var best = _infDepth;
    for (final child in node.children) {
      final cd = d(child);
      if (cd < best) best = cd;
    }
    return best;
  }
  if (node is SeparatedRepeatingParser) {
    if (node.min == 0) return 0;
    final elemDepth = d(node.delegate);
    if (elemDepth >= _infDepth) return _infDepth;
    if (node.min == 1) return elemDepth;
    final sepDepth = d(node.separator);
    if (sepDepth >= _infDepth) return _infDepth;
    return math.max(elemDepth, sepDepth);
  }
  if (node is TrimmingParser) {
    return d(node.delegate);
  }
  if (node is SkipParser) {
    final bd = d(node.before);
    final dd = d(node.delegate);
    final ad = d(node.after);
    if (bd >= _infDepth || dd >= _infDepth || ad >= _infDepth) {
      return _infDepth;
    }
    return math.max(bd, math.max(dd, ad));
  }
  if (node is SequentialParser) {
    var worst = 0;
    for (final child in node.children) {
      final cd = d(child);
      if (cd >= _infDepth) return _infDepth;
      if (cd > worst) worst = cd;
    }
    return worst;
  }
  if (node is RepeatingParser) {
    if (node.min == 0) return 0;
    return d(node.delegate);
  }
  if (node is DelegateParser) {
    return d(node.delegate);
  }
  return 0;
}

final class _ParserGenerator {
  new({
    required this.cyclicNodes,
    required this.minDepths,
    required this.maxDepth,
    required this.maxRepeat,
    required this.maxLookaheadRetries,
    required this._poolCache,
  });

  final Set<Parser> cyclicNodes;
  final Map<Parser, int> minDepths;
  final int maxDepth;
  final int maxRepeat;
  final int maxLookaheadRetries;
  final Map<CharacterPredicate, List<int>> _poolCache;

  static const _hardCallLimit = 8000;
  int _calls = 0;
  bool _prevEndedWithRightTrim = false;

  String? generate(Parser root, math.Random rng) {
    _calls = 0;
    _prevEndedWithRightTrim = false;
    return _gen(root, rng, 0);
  }

  String? _gen(Parser node, math.Random rng, int depth) {
    if (++_calls > _hardCallLimit) return null;

    if (node is FailureParser) return null;
    if (node is EndOfInputParser ||
        node is EpsilonParser ||
        node is PositionParser) {
      return '';
    }
    if (node is NewlineParser) return '\n';

    if (node is StringIgnoreCaseParser) {
      final lit = node.literal;
      if (lit.isEmpty) return '';
      final out = StringBuffer();
      for (final code in lit.codeUnits) {
        final ch = String.fromCharCode(code);
        out.write(rng.nextBool() ? ch.toLowerCase() : ch.toUpperCase());
      }
      return out.toString();
    }

    if (node is StringParser) return node.literal;

    if (node is SingleCharacterParser) {
      final pool = _poolFor(node.predicate);
      if (pool.isEmpty) return null;
      return String.fromCharCode(pool[rng.nextInt(pool.length)]);
    }

    if (node is RepeatingCharacterParser) {
      final pool = _poolFor(node.predicate);
      final count = _chooseRepeatCount(
        node.min,
        node.max,
        depth,
        rng,
        allowAtMaxDepth: true,
      );
      if (count > 0 && pool.isEmpty) return null;
      final out = StringBuffer();
      for (var i = 0; i < count; i++) {
        out.writeCharCode(pool[rng.nextInt(pool.length)]);
      }
      return out.toString();
    }

    if (node is LabeledParser) {
      final child = node.children.firstOrNull;
      if (child == null) return '';
      final nextDepth = cyclicNodes.contains(node) ? depth + 1 : depth;
      return _gen(child, rng, nextDepth);
    }

    if (node is SettableParser) {
      final child = node.delegate;
      final nextDepth = (child is! LabeledParser && cyclicNodes.contains(node))
          ? depth + 1
          : depth;
      return _gen(child, rng, nextDepth);
    }

    if (node is OptionalParser) {
      final isTerminal = (minDepths[node.delegate] ?? 1) == 0;
      if (depth >= maxDepth && !isTerminal) return '';
      if (rng.nextInt(3) == 0) return '';
      return _gen(node.delegate, rng, depth) ?? '';
    }

    if (node is AndParser || node is NotParser) {
      // Zero-width predicates emit no text on their own; sequence-level
      // handling enforces them against following siblings.
      return '';
    }

    if (node is ChoiceParser) {
      return _genChoice(node, rng, depth);
    }

    if (node is SeparatedRepeatingParser) {
      final isTerminal =
          (minDepths[node.delegate] ?? 1) == 0 &&
          (minDepths[node.separator] ?? 1) == 0;
      final count = _chooseRepeatCount(
        node.min,
        node.max,
        depth,
        rng,
        allowAtMaxDepth: isTerminal,
      );
      if (count == 0) return '';
      final out = StringBuffer();
      for (var i = 0; i < count; i++) {
        if (i > 0) {
          final sep = _gen(node.separator, rng, depth);
          if (sep == null) return null;
          out.write(sep);
        }
        final elem = _gen(node.delegate, rng, depth);
        if (elem == null) return null;
        out.write(elem);
      }
      return out.toString();
    }

    if (node is TrimmingParser) {
      final prevTrimmed = _prevEndedWithRightTrim;
      _prevEndedWithRightTrim = false;
      final inner = _gen(node.delegate, rng, depth);
      if (inner == null) return null;
      final canPadLeft = node.left.accept(' ');
      final padLeft =
          (inner.isNotEmpty && prevTrimmed && canPadLeft) ||
          (depth == 0 && rng.nextInt(5) == 0 && canPadLeft);
      if (node.right.accept(' ') && inner.isNotEmpty) {
        _prevEndedWithRightTrim = true;
      }
      return padLeft ? ' $inner' : inner;
    }

    if (node is SkipParser) {
      final before = _gen(node.before, rng, depth);
      if (before == null) return null;
      final middle = _gen(node.delegate, rng, depth);
      if (middle == null) return null;
      final after = _gen(node.after, rng, depth);
      if (after == null) return null;
      return '$before$middle$after';
    }

    if (node is SequentialParser) {
      return _genSequence(node.children, rng, depth);
    }

    if (node is LimitedRepeatingParser) {
      final isTerminal = (minDepths[node.delegate] ?? 1) == 0;
      final count = _chooseRepeatCount(
        node.min,
        node.max,
        depth,
        rng,
        allowAtMaxDepth: isTerminal,
      );
      if (count == 0) return '';
      final forbiddenPred = _extractSingleCharPredicate(node.limit);
      final out = StringBuffer();
      for (var i = 0; i < count; i++) {
        String? part;
        if (forbiddenPred != null && node.delegate is SingleCharacterParser) {
          part = _genSubtractedChar(
            (node.delegate as SingleCharacterParser).predicate,
            forbiddenPred,
            rng,
          );
        } else {
          final soFar = out.toString();
          for (var retry = 0; retry < maxLookaheadRetries; retry++) {
            final candidate = _gen(node.delegate, rng, depth);
            if (candidate == null) break;
            if (candidate.isEmpty) {
              part = candidate;
              break;
            }
            if (!node.limit.accept(candidate) &&
                !_createsLimitMatch(soFar, candidate, node.limit)) {
              part = candidate;
              break;
            }
          }
        }
        if (part == null) {
          if (i >= node.min) break;
          return null;
        }
        out.write(part);
      }
      return out.toString();
    }

    if (node is RepeatingParser) {
      final isTerminal = (minDepths[node.delegate] ?? 1) == 0;
      final count = _chooseRepeatCount(
        node.min,
        node.max,
        depth,
        rng,
        allowAtMaxDepth: isTerminal,
      );
      final out = StringBuffer();
      for (var i = 0; i < count; i++) {
        final part = _gen(node.delegate, rng, depth);
        if (part == null) {
          if (i >= node.min) break;
          return null;
        }
        out.write(part);
      }
      return out.toString();
    }

    if (node is DelegateParser) {
      return _gen(node.delegate, rng, depth);
    }

    return '';
  }

  String? _genChoice(ChoiceParser node, math.Random rng, int depth) {
    final viable = <Parser>[];
    var bestMin = _infDepth;
    for (final child in node.children) {
      final d = minDepths[child] ?? _infDepth;
      if (d < _infDepth) {
        viable.add(child);
        if (d < bestMin) bestMin = d;
      }
    }
    if (viable.isEmpty) return null;

    final List<Parser> candidates;
    if (depth >= maxDepth) {
      candidates = [
        for (final c in viable)
          if ((minDepths[c] ?? _infDepth) == bestMin) c,
      ];
    } else {
      final withinBudget = [
        for (final c in viable)
          if (depth + (minDepths[c] ?? _infDepth) <= maxDepth) c,
      ];
      candidates = withinBudget.isNotEmpty ? withinBudget : viable;
    }

    final startIdx = rng.nextInt(candidates.length);
    for (var offset = 0; offset < candidates.length; offset++) {
      final choice = candidates[(startIdx + offset) % candidates.length];
      final res = _gen(choice, rng, depth);
      if (res != null) return res;
    }
    return null;
  }

  String? _genSequence(List<Parser> children, math.Random rng, int depth) {
    final out = StringBuffer();
    var i = 0;
    while (i < children.length) {
      final current = children[i];

      if (current is NotParser && i + 1 < children.length) {
        final next = _unwrapTransparent(children[i + 1]);
        final forbiddenPred = _extractSingleCharPredicate(current.delegate);
        if (forbiddenPred != null && next is SingleCharacterParser) {
          final ch = _genSubtractedChar(next.predicate, forbiddenPred, rng);
          if (ch == null) return null;
          out.write(ch);
          i += 2;
          continue;
        }

        final remaining = children.sublist(i + 1);
        String? tail;
        for (var retry = 0; retry < maxLookaheadRetries; retry++) {
          final candidate = _genSequence(remaining, rng, depth);
          if (candidate == null) continue;
          if (!_acceptBounded(current.delegate, candidate)) {
            tail = candidate;
            break;
          }
        }
        if (tail == null) return null;
        out.write(tail);
        return out.toString();
      }

      if (current is AndParser && i + 1 < children.length) {
        final remaining = children.sublist(i + 1);
        String? tail;
        for (var retry = 0; retry < maxLookaheadRetries; retry++) {
          final candidate = _genSequence(remaining, rng, depth);
          if (candidate == null) continue;
          if (_acceptBounded(current.delegate, candidate)) {
            tail = candidate;
            break;
          }
        }
        if (tail == null) {
          final remainingParser = remaining.length == 1
              ? remaining.first
              : remaining.toSequenceParser();
          for (var retry = 0; retry < maxLookaheadRetries; retry++) {
            final candidate = _gen(current.delegate, rng, depth);
            if (candidate == null) continue;
            final res = _parseBounded(remainingParser, candidate);
            if (res is Success && res.position == candidate.length) {
              tail = candidate;
              break;
            }
          }
        }
        if (tail == null) return null;
        out.write(tail);
        return out.toString();
      }

      final part = _gen(current, rng, depth);
      if (part == null) return null;
      out.write(part);
      i++;
    }
    return out.toString();
  }

  int _chooseRepeatCount(
    int min,
    int max,
    int depth,
    math.Random rng, {
    bool allowAtMaxDepth = false,
  }) {
    final cappedMax = max == unbounded
        ? math.max(min, maxRepeat)
        : math.min(max, math.max(min, maxRepeat));
    if ((!allowAtMaxDepth && depth >= maxDepth) || cappedMax <= min) return min;
    return min + rng.nextInt(cappedMax - min + 1);
  }

  List<int> _poolFor(CharacterPredicate predicate) => _poolCache.putIfAbsent(
    predicate,
    () => _samplePoolForPredicate(predicate),
  );

  String? _genSubtractedChar(
    CharacterPredicate allowed,
    bool Function(int code) forbidden,
    math.Random rng,
  ) {
    final filtered = _samplePoolForTest(
      (code) => allowed.test(code) && !forbidden(code),
    );
    if (filtered.isEmpty) return null;
    return String.fromCharCode(filtered[rng.nextInt(filtered.length)]);
  }
}

const _lookaheadStepBudget = 5000;

bool _acceptBounded(Parser parser, String input) =>
    _parseBounded(parser, input) is Success;

Result<Object?>? _parseBounded(Parser parser, String input) {
  final (guarded, guard) = _buildVerifier(parser, _lookaheadStepBudget);
  try {
    return guarded.parse(input);
  } on _VerifyBudgetExceeded {
    return null;
  } finally {
    guard.steps = 0;
  }
}

bool _createsLimitMatch(String prefix, String candidate, Parser limit) {
  if (prefix.isEmpty) return false;
  final start = math.max(0, prefix.length - 8);
  final combined = '${prefix.substring(start)}$candidate';
  final prefixLen = prefix.length - start;
  for (var i = 0; i < prefixLen; i++) {
    if (_acceptBounded(limit, combined.substring(i))) {
      return true;
    }
  }
  return false;
}

Parser _unwrapTransparent(Parser parser) {
  var current = parser;
  while (current is LabeledParser ||
      current is SettableParser ||
      current is MapParser ||
      current is CastParser ||
      current is FlattenParser ||
      current is TokenParser ||
      current is PickParser ||
      current is PermuteParser ||
      current is ActionMarkerParser ||
      current is CommentMarkerParser ||
      current is WorkbenchPickParser ||
      current is WorkbenchPermuteParser) {
    final child = current.children.firstOrNull;
    if (child == null) break;
    current = child;
  }
  return current;
}

bool Function(int code)? _extractSingleCharPredicate(Parser parser) {
  final p = _unwrapTransparent(parser);
  if (p is SingleCharacterParser) {
    return p.predicate.test;
  }
  if (p is StringIgnoreCaseParser && p.literal.length == 1) {
    final lower = p.literal.toLowerCase().codeUnitAt(0);
    final upper = p.literal.toUpperCase().codeUnitAt(0);
    return (code) => code == lower || code == upper;
  }
  if (p is StringParser && p.literal.length == 1) {
    final target = p.literal.codeUnitAt(0);
    return (code) => code == target;
  }
  if (p is NewlineParser) {
    return (code) => code == 0x0A || code == 0x0D;
  }
  if (p is ChoiceParser) {
    final subs = <bool Function(int)>[];
    for (final child in p.children) {
      final pred = _extractSingleCharPredicate(child);
      if (pred == null) return null;
      subs.add(pred);
    }
    if (subs.isEmpty) return null;
    return (code) => subs.any((fn) => fn(code));
  }
  return null;
}

List<int> _samplePoolForPredicate(CharacterPredicate predicate) =>
    _samplePoolForTest(predicate.test);

List<int> _samplePoolForTest(bool Function(int code) test) {
  final friendly = <int>[];
  for (var code = 0x30; code <= 0x39; code++) {
    if (test(code)) friendly.add(code);
  }
  for (var code = 0x61; code <= 0x7A; code++) {
    if (test(code)) friendly.add(code);
  }
  for (var code = 0x41; code <= 0x5A; code++) {
    if (test(code)) friendly.add(code);
  }
  if (friendly.isNotEmpty) return friendly;

  final printable = <int>[];
  for (var code = 0x20; code <= 0x7E; code++) {
    if (test(code)) printable.add(code);
  }
  if (printable.isNotEmpty) return printable;

  final control = <int>[];
  for (final code in const [0x0A, 0x09, 0x0D]) {
    if (test(code)) control.add(code);
  }
  if (control.isNotEmpty) return control;

  for (var code = 0x00; code <= 0x1F; code++) {
    if (test(code)) control.add(code);
  }
  if (test(0x7F)) control.add(0x7F);
  if (control.isNotEmpty) return control;

  final latin1 = <int>[];
  for (var code = 0xA0; code <= 0xFF; code++) {
    if (test(code)) latin1.add(code);
  }
  if (latin1.isNotEmpty) return latin1;
  for (var code = 0x80; code <= 0x9F; code++) {
    if (test(code)) latin1.add(code);
  }
  if (latin1.isNotEmpty) return latin1;

  final unicode = <int>[];
  for (var code = 0x0100; code <= 0xFFFF && unicode.length < 32; code++) {
    if (test(code)) unicode.add(code);
  }
  return unicode;
}
