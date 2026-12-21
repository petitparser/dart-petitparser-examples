import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';

import 'compiler.dart';
import 'decompiler.dart';
import 'model.dart';
import 'optimizer_model.dart';
import 'peg/peg_printer.dart';

export 'optimizer_model.dart';

/// Bucketed replacement for PetitParser's O(N²) `RemoveDuplicate` rule.
///
/// Groups parser nodes by `(runtimeType, children.length, shallowKey)` before
/// calling `isEqualTo`, slashing `optimizeGrammar` runtime on large grammars
/// like `dart.json` by ~15–20× with identical deduplication results.
final _duplicateBucketsCache = Expando<Map<Object, List<Parser>>>();

final class _FastRemoveDuplicate extends OptimizeRule {
  const new();

  static Object? _leafKey(Parser parser) => switch (parser) {
    StringParser() => parser.literal,
    SingleCharacterParser() => parser.message,
    LabeledParser() => parser.label,
    RepeatingParser() => (parser.min, parser.max),
    FailureParser() => parser.message,
    FlattenParser() => parser.message,
    EndOfInputParser() => parser.message,
    WorkbenchPickParser() => parser.index,
    WorkbenchPermuteParser() => parser.indexes.length,
    ActionMarkerParser() => (parser.kind, parser.code),
    CommentMarkerParser() => parser.comment,
    WorkbenchOptionalDefaultParser() => parser.defaultValue,
    _ => null,
  };

  static Object _bucketKey(Parser parser) {
    final children = parser.children;
    final childHint = children.isEmpty
        ? null
        : (children.first.runtimeType, _leafKey(children.first));
    return (parser.runtimeType, children.length, _leafKey(parser), childHint);
  }

  static Map<Object, List<Parser>> _bucketsFor(Analyzer analyzer) {
    var buckets = _duplicateBucketsCache[analyzer];
    if (buckets != null) return buckets;
    buckets = <Object, List<Parser>>{};
    for (final parser in analyzer.parsers) {
      final key = _bucketKey(parser);
      final bucket = buckets.putIfAbsent(key, () => []);
      bucket.add(parser);
    }
    _duplicateBucketsCache[analyzer] = buckets;
    return buckets;
  }

  @override
  void run<R>(Analyzer analyzer, Parser<R> parser, ReplaceParser<R> replace) {
    final bucket = _bucketsFor(analyzer)[_bucketKey(parser)];
    if (bucket == null || bucket.length < 2) return;
    for (final other in bucket) {
      if (identical(other, parser)) return;
      if (other is Parser<R> &&
          !identical(other, parser) &&
          parser.isEqualTo(other)) {
        replace(parser, other);
        return;
      }
    }
  }
}

bool _isDuplicateRule(OptimizeRule rule) {
  final a = char('a');
  final b = char('a');
  final probe = seq2(a, b);
  final analyzer = Analyzer(probe);
  var replaced = false;
  rule.run<String>(analyzer, b, (source, target) {
    if (identical(source, b) && identical(target, a)) {
      replaced = true;
    }
  });
  return replaced;
}

final List<OptimizeRule> _fastAllOptimizerRules =
    List<OptimizeRule>.unmodifiable([
      for (final rule in allOptimizerRules)
        if (_isDuplicateRule(rule)) const _FastRemoveDuplicate() else rule,
    ]);

final class _RemoveSettableOnly extends OptimizeRule {
  const new();

  @override
  void run<R>(Analyzer analyzer, Parser<R> parser, ReplaceParser<R> replace) {
    if (parser is SettableParser<R>) {
      final seen = <Parser<R>>{parser};
      var target = parser.delegate;
      while (target is SettableParser<R> && seen.add(target)) {
        target = target.delegate;
      }
      if (target != parser) {
        replace(parser, target);
      }
    }
  }
}

/// Lazily filters `allOptimizerRules` to keep `LabeledParser` boundaries
/// intact without relying on `runtimeType.toString()` (safe under dart2js).
final List<OptimizeRule> _labelPreservingRules = () {
  final probe = char('a').labeled('probe');
  final analyzer = Analyzer(probe);
  final kept = <OptimizeRule>[];
  for (final rule in allOptimizerRules) {
    var strippedLabel = false;
    rule.run<String>(analyzer, probe, (a, b) {
      if (a == probe && b != probe) {
        strippedLabel = true;
      }
    });
    if (!strippedLabel) {
      kept.add(_isDuplicateRule(rule) ? const _FastRemoveDuplicate() : rule);
    }
  }
  kept.add(const _RemoveSettableOnly());
  return List<OptimizeRule>.unmodifiable(kept);
}();

Map<Parser, String> _indexRuleOwners(
  Parser root,
  String startRule,
  Set<String> ruleNames,
) {
  final ownerOf = Map<Parser, String>.identity();
  final visited = Set<Parser>.identity();
  void walk(Parser node, String? currentRule) {
    if (!visited.add(node)) return;
    final rule = node is LabeledParser && ruleNames.contains(node.label)
        ? node.label
        : currentRule;
    if (rule != null) {
      ownerOf[node] = rule;
    }
    for (final child in node.children) {
      walk(child, rule);
    }
  }

  walk(root, startRule);
  return ownerOf;
}

final _optimizedRuleParserCache = Expando<Map<String, Parser<Object?>>>();

/// Returns a cached, label-preserving optimized parser for [ruleName].
///
/// Reuses the labeled rule node inside [opt]'s optimized parser when reachable;
/// otherwise clones [compiled]'s rule parser and optimizes it with the fast
/// label-preserving rule set.
Parser<Object?> optimizeRuleParser(
  CompiledGrammar compiled,
  OptimizationResult opt,
  String ruleName,
) {
  if (ruleName == compiled.startRule) return opt.optimizedParser;
  var cache = _optimizedRuleParserCache[opt];
  if (cache == null) {
    cache = <String, Parser<Object?>>{};
    final ruleNames = compiled.rules.keys.toSet();
    final visited = Set<Parser>.identity();
    void index(Parser node) {
      if (!visited.add(node)) return;
      if (node is LabeledParser<Object?> &&
          ruleNames.contains(node.label) &&
          !cache!.containsKey(node.label)) {
        cache[node.label] = node;
      }
      for (final child in node.children) {
        index(child);
      }
    }

    index(opt.optimizedParser);
    _optimizedRuleParserCache[opt] = cache;
  }
  final existing = cache[ruleName];
  if (existing != null) return existing;
  final target = compiled.rules[ruleName];
  if (target == null) return opt.optimizedParser;
  final cloned = transformParser(target, <P>(p) => p);
  final optimized = optimize(cloned, rules: _labelPreservingRules);
  cache[ruleName] = optimized;
  return optimized;
}

/// Optimizes a cloned copy of [compiled]'s parser graph via `optimize()`,
/// decompiles the optimized graph back into a [GrammarModel], and computes
/// node-count metrics and rule-by-rule diffs.
///
/// When [removeLabels] is `false` (default), rule [LabeledParser] boundaries
/// are preserved so every original rule name maps cleanly in the side-by-side
/// PEG/railroad diff and exported Dart 3 code. Parameterized rules from
/// [compiled]'s model are preserved in [OptimizationResult.optimizedModel].
OptimizationResult optimizeGrammar(
  CompiledGrammar compiled, {
  bool removeLabels = false,
}) {
  final cloned = transformParser(compiled.parser, <P>(p) => p);
  final beforeNodeCount = allParser(cloned).length;

  // Map each node in `cloned` to its nearest enclosing rule label for
  // attributing `optimize()` rewrites.
  final ruleNames = compiled.rules.keys.toSet();
  final ownerOf = _indexRuleOwners(cloned, compiled.startRule, ruleNames);

  final changes = <OptimizationChange>[];
  final selectedRules = removeLabels
      ? _fastAllOptimizerRules
      : _labelPreservingRules;

  final optimized = optimize(
    cloned,
    rules: selectedRules,
    callback: (source, target) {
      final owner = ownerOf[source];
      if (owner != null) {
        ownerOf[target] = owner;
      }
      final reason = _describeOptimization(source, target);
      if (reason == null) return;
      changes.add(
        OptimizationChange(
          index: changes.length,
          ruleName: owner,
          beforeDescription: describeParser(source),
          afterDescription: describeParser(target),
          reason: reason,
        ),
      );
    },
  );

  final afterNodeCount = allParser(optimized).length;

  final originalOrder = [for (final r in compiled.model.rules) r.name];
  final beforeMap = {for (final r in compiled.model.rules) r.name: r};
  final rawOptimizedModel = decompileParser(
    optimized,
    name: compiled.model.name,
    preferredRuleOrder: originalOrder,
    ruleNames: ruleNames,
  );
  final optimizedModel = _restoreModelMetadata(
    rawOptimizedModel,
    compiled.model,
    beforeMap,
    includeParameterized: true,
  );

  final afterMap = {for (final r in optimizedModel.rules) r.name: r};
  final seen = <String>{};
  final orderedNames = <String>[
    for (final r in compiled.model.rules)
      if (seen.add(r.name)) r.name,
    for (final r in optimizedModel.rules)
      if (seen.add(r.name)) r.name,
  ];

  // Decompile the unoptimized before-parser so we detect true semantic and
  // structural simplifications rather than cosmetic differences from macro
  // expansion.
  final canonicalBefore = _restoreModelMetadata(
    decompileParser(
      compiled.parser,
      name: compiled.model.name,
      preferredRuleOrder: originalOrder,
      ruleNames: ruleNames,
    ),
    compiled.model,
    beforeMap,
    includeParameterized: false,
  );
  final canonicalBeforeMap = {for (final r in canonicalBefore.rules) r.name: r};

  final ruleDiffs = <RuleOptimizationDiff>[];
  for (final name in orderedNames) {
    // Skip parameterized macro rules in diffs (they are preserved verbatim).
    if (beforeMap[name]?.parameters.isNotEmpty == true) {
      continue;
    }
    final beforeRule = canonicalBeforeMap[name] ?? beforeMap[name];
    final afterRule = afterMap[name];
    final changed = beforeRule != afterRule;
    final String beforePeg;
    final String afterPeg;
    if (!changed) {
      final peg = beforeRule == null ? '' : printPegRule(beforeRule);
      beforePeg = peg;
      afterPeg = peg;
    } else {
      beforePeg = beforeRule == null ? '' : printPegRule(beforeRule);
      afterPeg = afterRule == null ? '' : printPegRule(afterRule);
    }
    final ruleReasons = <String>[];
    for (final change in changes) {
      if (change.ruleName == name && !ruleReasons.contains(change.reason)) {
        ruleReasons.add(change.reason);
      }
    }
    if (changed && ruleReasons.isEmpty) {
      if (beforeRule == null && afterRule != null) {
        ruleReasons.add(
          'Extracted shared sub-expression into reusable helper rule',
        );
      } else if (beforeRule != null && afterRule == null) {
        ruleReasons.add('Removed unreachable rule not referenced from start');
      } else {
        ruleReasons.add('Simplified rule expression');
      }
    }
    ruleDiffs.add(
      RuleOptimizationDiff(
        ruleName: name,
        beforeRule: beforeRule,
        afterRule: afterRule,
        beforePeg: beforePeg,
        afterPeg: afterPeg,
        changed: changed,
        reasons: ruleReasons,
      ),
    );
  }

  return OptimizationResult(
    beforeModel: compiled.model,
    optimizedModel: optimizedModel,
    optimizedParser: optimized,
    beforeNodeCount: beforeNodeCount,
    afterNodeCount: afterNodeCount,
    changes: changes,
    ruleDiffs: ruleDiffs,
  );
}

/// Applies the optimization for a single [ruleName] from [result] to [model].
///
/// Any newly synthesized helper rules transitively referenced by the optimized
/// rule body are also appended so applying a single rule never introduces
/// undefined references.
GrammarModel applyRuleOptimization(
  GrammarModel model,
  OptimizationResult result,
  String ruleName,
) {
  RuleOptimizationDiff? diff;
  for (final d in result.ruleDiffs) {
    if (d.ruleName == ruleName) {
      diff = d;
      break;
    }
  }
  if (diff == null || !diff.changed) return model;

  final afterRule = diff.afterRule;
  if (afterRule != null) {
    return _applyRuleWithHelpers(model, result.optimizedModel, afterRule);
  }

  // Removing an eliminated/unreachable rule only when nothing else references it.
  final remaining = [
    for (final r in model.rules)
      if (r.name != ruleName) r,
  ];
  var stillReferenced = false;
  void checkRefs(GrammarExpr expr) {
    if (stillReferenced) return;
    if (expr is RefExpr && expr.name == ruleName) {
      stillReferenced = true;
      return;
    }
    for (final child in expr.childExpressions) {
      checkRefs(child);
    }
  }

  for (final rule in remaining) {
    checkRefs(rule.expression);
  }
  if (stillReferenced) return model;
  return model.copyWith(rules: remaining);
}

GrammarModel _applyRuleWithHelpers(
  GrammarModel model,
  GrammarModel sourceModel,
  GrammarRule afterRule,
) {
  final updatedRules = <GrammarRule>[];
  var replaced = false;
  for (final rule in model.rules) {
    if (rule.name == afterRule.name) {
      updatedRules.add(afterRule);
      replaced = true;
    } else {
      updatedRules.add(rule);
    }
  }
  if (!replaced) {
    updatedRules.add(afterRule);
  }

  // Bring along any transitively referenced synthesized helper rules.
  final existingNames = {for (final r in updatedRules) r.name};
  final queue = <GrammarExpr>[afterRule.expression];
  while (queue.isNotEmpty) {
    final expr = queue.removeLast();
    if (expr is RefExpr && !existingNames.contains(expr.name)) {
      final helper = sourceModel.ruleByName(expr.name);
      if (helper != null) {
        existingNames.add(helper.name);
        updatedRules.add(helper);
        queue.add(helper.expression);
      }
    }
    queue.addAll(expr.childExpressions);
  }
  return model.copyWith(rules: updatedRules);
}

final class _SingleChangeRule extends OptimizeRule {
  const new(
    this._inner, {
    required this.ownerOf,
    required this.target,
    required this.targetOccurrence,
    required this.state,
  });

  final OptimizeRule _inner;
  final Map<Parser, String> ownerOf;
  final OptimizationChange target;
  final int targetOccurrence;
  final _SingleChangeState state;

  @override
  void run<R>(Analyzer analyzer, Parser<R> parser, ReplaceParser<R> replace) {
    if (state.applied) return;
    _inner.run<R>(analyzer, parser, (source, replacement) {
      if (state.applied) return;
      if (source is SettableParser) return;
      final owner = ownerOf[source];
      final reason = _describeOptimization(source, replacement);
      if (reason == null) return;
      if (owner != target.ruleName ||
          reason != target.reason ||
          describeParser(source) != target.beforeDescription ||
          describeParser(replacement) != target.afterDescription) {
        return;
      }
      if (state.matchCount == targetOccurrence) {
        state.applied = true;
        if (owner != null) {
          ownerOf[replacement] = owner;
        }
        replace(source, replacement);
      } else {
        state.matchCount++;
      }
    });
  }
}

final class _SingleChangeState {
  bool applied = false;
  int matchCount = 0;
}

/// Applies the single [OptimizationChange] at [changeIndex] from [result] to
/// [compiled]'s grammar model.
///
/// Replays a cloned parser graph with [changeIndex]'s rewrite isolated. If a
/// chained rewrite prevents the individual rewrite from matching directly,
/// falls back to [applyRuleOptimization] for that change's owning rule.
GrammarModel applyOptimizationChange(
  CompiledGrammar compiled,
  OptimizationResult result,
  int changeIndex, {
  bool removeLabels = false,
}) {
  if (changeIndex < 0 || changeIndex >= result.changes.length) {
    return compiled.model;
  }
  final target = result.changes[changeIndex];
  var targetOccurrence = 0;
  for (var i = 0; i < changeIndex; i++) {
    final c = result.changes[i];
    if (c.ruleName == target.ruleName &&
        c.reason == target.reason &&
        c.beforeDescription == target.beforeDescription &&
        c.afterDescription == target.afterDescription) {
      targetOccurrence++;
    }
  }

  final cloned = transformParser(compiled.parser, <P>(p) => p);
  final ruleNames = compiled.rules.keys.toSet();
  final ownerOf = _indexRuleOwners(cloned, compiled.startRule, ruleNames);

  // Strip settable wrappers first so owner mapping matches `optimizeGrammar`.
  final unwrapped = optimize(
    cloned,
    rules: const [_RemoveSettableOnly()],
    callback: (source, replacement) {
      final owner = ownerOf[source];
      if (owner != null) {
        ownerOf[replacement] = owner;
      }
    },
  );

  final state = _SingleChangeState();
  final baseRules = removeLabels
      ? _fastAllOptimizerRules
      : _labelPreservingRules;
  final wrappedRules = [
    for (final rule in baseRules)
      if (rule is! _RemoveSettableOnly)
        _SingleChangeRule(
          rule,
          ownerOf: ownerOf,
          target: target,
          targetOccurrence: targetOccurrence,
          state: state,
        ),
  ];

  final optimized = optimize(unwrapped, rules: wrappedRules);
  if (!state.applied) {
    final ruleName = target.ruleName;
    if (ruleName != null) {
      return applyRuleOptimization(compiled.model, result, ruleName);
    }
    return compiled.model;
  }

  final originalOrder = [for (final r in compiled.model.rules) r.name];
  final beforeMap = {for (final r in compiled.model.rules) r.name: r};
  final rawModel = decompileParser(
    optimized,
    name: compiled.model.name,
    preferredRuleOrder: originalOrder,
    ruleNames: ruleNames,
  );
  final restored = _restoreModelMetadata(
    rawModel,
    compiled.model,
    beforeMap,
    includeParameterized: true,
  );
  final ruleName = target.ruleName;
  if (ruleName == null) return restored;
  final updatedRule = restored.ruleByName(ruleName);
  if (updatedRule == null) {
    return applyRuleOptimization(compiled.model, result, ruleName);
  }
  return _applyRuleWithHelpers(compiled.model, restored, updatedRule);
}

String? _describeOptimization(Parser source, Parser target) {
  if (source is SettableParser) return null;
  if ((source is FlattenParser || source is RepeatingParser) &&
      target is RepeatingCharacterParser) {
    return 'Specialized character repetition into a faster character repeater';
  }
  if (source is FlattenParser &&
      source.delegate is SequentialParser &&
      target is StringParser) {
    return 'Merged consecutive literals into a single string literal';
  }
  if (source is FlattenParser &&
      source.delegate is FlattenParser &&
      target is FlattenParser) {
    return 'Collapsed nested .flatten() wrappers';
  }
  if (source is FlattenParser) {
    return 'Removed redundant .flatten() on a parser that already returns a String';
  }
  if (source is ChoiceParser && target is SingleCharacterParser) {
    return 'Merged character choice alternatives into a single character class';
  }
  if (source is ChoiceParser && target is ChoiceParser) {
    if (target.children.length > source.children.length) {
      return 'Flattened nested choice alternatives';
    }
    if (target.children.length < source.children.length) {
      return 'Pruned unreachable choice branch(es)';
    }
  }
  if (source is ChoiceParser) {
    return 'Collapsed single-branch choice';
  }
  if (source is OptionalParser) {
    return 'Removed redundant ? optional wrapper on a nullable expression';
  }
  if (source is SkipParser) {
    return 'Removed no-op .skip() wrapper';
  }
  if (source is TrimmingParser && target is TrimmingParser) {
    return 'Collapsed duplicate nested .trim() wrappers';
  }
  if (source.isEqualTo(target)) {
    return 'Deduplicated identical sub-expression into a shared rule';
  }
  return 'Simplified ${describeParser(source)} → ${describeParser(target)}';
}

GrammarModel _restoreModelMetadata(
  GrammarModel decompiled,
  GrammarModel original,
  Map<String, GrammarRule> originalRules, {
  required bool includeParameterized,
}) {
  final restoredByName = <String, GrammarRule>{};
  final syntheticRules = <GrammarRule>[];
  for (final rule in decompiled.rules) {
    if (originalRules[rule.name] case final orig?) {
      restoredByName[rule.name] = rule.copyWith(
        docComment: orig.docComment,
        type: orig.type,
        generic: orig.generic,
      );
    } else {
      syntheticRules.add(rule);
    }
  }

  final mergedRules = <GrammarRule>[];
  final seen = <String>{};
  for (final orig in original.rules) {
    if (!seen.add(orig.name)) continue;
    if (restoredByName[orig.name] case final restored?) {
      mergedRules.add(restored);
    } else if (includeParameterized && orig.parameters.isNotEmpty) {
      mergedRules.add(orig);
    }
  }
  mergedRules.addAll(syntheticRules);

  return GrammarModel(
    name: original.name,
    definitionName: original.definitionName,
    language: original.language,
    headers: original.headers,
    members: original.members,
    docComment: original.docComment,
    startRule: decompiled.startRule,
    rules: mergedRules,
  );
}
