import 'package:meta/meta.dart';
import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';

import 'compiler.dart';
import 'dart_exporter.dart';
import 'decompiler.dart';
import 'java_exporter.dart';
import 'kotlin_exporter.dart';
import 'model.dart';
import 'peg/peg_printer.dart';

/// A single node rewrite performed by `optimize()`.
@immutable
final class OptimizationChange {
  /// Creates an [OptimizationChange].
  const new({
    this.ruleName,
    required this.beforeDescription,
    required this.afterDescription,
    required this.reason,
  });

  /// Owning production rule name, if determinable.
  final String? ruleName;

  /// Concise description of the parser node before optimization.
  final String beforeDescription;

  /// Concise description of the replacement parser node after optimization.
  final String afterDescription;

  /// Human-readable explanation of what this rewrite does.
  final String reason;
}

/// Before/after comparison for a single grammar rule during optimization.
@immutable
final class RuleOptimizationDiff {
  /// Creates a [RuleOptimizationDiff].
  const new({
    required this.ruleName,
    required this.beforeRule,
    required this.afterRule,
    required this.beforePeg,
    required this.afterPeg,
    required this.changed,
    this.reasons = const [],
  });

  /// Rule name.
  final String ruleName;

  /// Original rule (or `null` if synthesized by deduplication).
  final GrammarRule? beforeRule;

  /// Optimized rule (or `null` if eliminated/inlined).
  final GrammarRule? afterRule;

  /// Formatted PEG text before optimization.
  final String beforePeg;

  /// Formatted PEG text after optimization.
  final String afterPeg;

  /// Whether the rule body changed, was added, or was removed.
  final bool changed;

  /// Human-readable explanations of the optimizations applied to this rule.
  final List<String> reasons;
}

/// Result of running PetitParser's `optimize()` on a [CompiledGrammar].
final class OptimizationResult {
  /// Creates an [OptimizationResult].
  const new({
    required this.beforeModel,
    required this.optimizedModel,
    required this.optimizedParser,
    required this.beforeNodeCount,
    required this.afterNodeCount,
    required this.fullyInlinedNodeCount,
    required this.changes,
    required this.ruleDiffs,
  });

  /// Original grammar model before optimization.
  final GrammarModel beforeModel;

  /// Decompiled grammar model of [optimizedParser].
  final GrammarModel optimizedModel;

  /// Live optimized parser graph.
  final Parser<Object?> optimizedParser;

  /// Number of reachable parser nodes before optimization.
  final int beforeNodeCount;

  /// Number of reachable parser nodes in [optimizedParser].
  final int afterNodeCount;

  /// Number of reachable parser nodes after full `optimize()` including label
  /// removal (`RemoveDelegate`).
  final int fullyInlinedNodeCount;

  /// Individual node rewrites reported by `optimize()`.
  final List<OptimizationChange> changes;

  /// Rule-by-rule PEG & AST diffs between [beforeModel] and [optimizedModel].
  final List<RuleOptimizationDiff> ruleDiffs;

  /// Number of rules whose definition simplified, was added, or was removed.
  int get simplifiedRuleCount => ruleDiffs.where((d) => d.changed).length;

  /// Exports [optimizedModel] as idiomatic Dart 3 `GrammarDefinition` source.
  String exportDart({
    String? className,
    bool includeImports = true,
    bool includeActions = true,
  }) => exportDartGrammar(
    optimizedModel,
    className: className,
    includeImports: includeImports,
    includeActions: includeActions,
  );

  /// Exports [optimizedModel] as idiomatic Java PetitParser
  /// `GrammarDefinition` source.
  String exportJava({
    String? className,
    bool includeImports = true,
    bool includeActions = true,
  }) => exportJavaGrammar(
    optimizedModel,
    className: className,
    includeImports: includeImports,
    includeActions: includeActions,
  );

  /// Exports [optimizedModel] as idiomatic Kotlin PetitParser
  /// `GrammarDefinition` source.
  String exportKotlin({
    String? className,
    bool includeImports = true,
    bool includeActions = true,
  }) => exportKotlinGrammar(
    optimizedModel,
    className: className,
    includeImports: includeImports,
    includeActions: includeActions,
  );
}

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
      kept.add(rule);
    }
  }
  kept.add(const _RemoveSettableOnly());
  return List<OptimizeRule>.unmodifiable(kept);
}();

/// Optimizes a cloned copy of [compiled]'s parser graph via `optimize()`,
/// decompiles the optimized graph back into a [GrammarModel], and computes
/// node-count metrics and rule-by-rule diffs.
///
/// When [removeLabels] is `false` (default), rule [LabeledParser] boundaries
/// are preserved so every original rule name maps cleanly in the side-by-side
/// PEG/railroad diff and exported Dart 3 code. When `true`, all default
/// `allOptimizerRules` (including delegate/label removal) are applied.
OptimizationResult optimizeGrammar(
  CompiledGrammar compiled, {
  bool removeLabels = false,
}) {
  final cloned = transformParser(compiled.parser, <P>(p) => p);
  final beforeNodes = allParser(cloned).toList();
  final beforeNodeCount = beforeNodes.length;

  // Map each node in `cloned` to its nearest enclosing rule label for
  // attributing `optimize()` rewrites.
  final ownerOf = Map<Parser, String>.identity();
  final ruleNames = compiled.rules.keys.toSet();
  void indexOwners(Parser root) {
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

    walk(root, compiled.startRule);
  }

  indexOwners(cloned);

  final changes = <OptimizationChange>[];
  final selectedRules = removeLabels
      ? allOptimizerRules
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
          ruleName: owner,
          beforeDescription: describeParser(source),
          afterDescription: describeParser(target),
          reason: reason,
        ),
      );
    },
  );

  final afterNodeCount = allParser(optimized).length;

  // Also measure full optimization node count (with RemoveDelegate) on a
  // separate clone so users can see the fully inlined graph size.
  final int fullyInlinedNodeCount;
  if (removeLabels) {
    fullyInlinedNodeCount = afterNodeCount;
  } else {
    final fullClone = transformParser(compiled.parser, <P>(p) => p);
    final fullyOptimized = optimize(fullClone);
    fullyInlinedNodeCount = allParser(fullyOptimized).length;
  }

  final originalOrder = [for (final r in compiled.model.rules) r.name];
  final beforeMap = {for (final r in compiled.model.rules) r.name: r};
  final rawOptimizedModel = decompileParser(
    optimized,
    name: compiled.model.name,
    preferredRuleOrder: originalOrder,
  );
  final optimizedModel = _restoreModelMetadata(
    rawOptimizedModel,
    compiled.model,
    beforeMap,
  );

  // Build rule-by-rule diffs comparing canonical decompiled-before vs
  // decompiled-after (using source PEG for before when available, and checking
  // structural equality cleanly).
  final afterMap = {for (final r in optimizedModel.rules) r.name: r};
  final seen = <String>{};
  final orderedNames = <String>[
    for (final r in compiled.model.rules)
      if (seen.add(r.name)) r.name,
    for (final r in optimizedModel.rules)
      if (seen.add(r.name)) r.name,
  ];

  // Also decompile the unoptimized cloned-before parser (before optimize()) so
  // we can detect true semantic/structural simplifications rather than cosmetic
  // differences from parameterized rule expansion.
  final canonicalBefore = _restoreModelMetadata(
    decompileParser(
      compiled.parser,
      name: compiled.model.name,
      preferredRuleOrder: originalOrder,
    ),
    compiled.model,
    beforeMap,
  );
  final canonicalBeforeMap = {for (final r in canonicalBefore.rules) r.name: r};

  final ruleDiffs = <RuleOptimizationDiff>[];
  for (final name in orderedNames) {
    final beforeRule = canonicalBeforeMap[name] ?? beforeMap[name];
    final afterRule = afterMap[name];
    // Skip parameterized macro rules that are not standalone compiled rules.
    if (canonicalBeforeMap[name] == null &&
        beforeMap[name]?.parameters.isNotEmpty == true &&
        afterRule == null) {
      continue;
    }
    final beforePeg = beforeRule == null ? '' : printPegRule(beforeRule);
    final afterPeg = afterRule == null ? '' : printPegRule(afterRule);
    final changed = beforePeg != afterPeg;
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
    fullyInlinedNodeCount: fullyInlinedNodeCount,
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
    final updatedRules = <GrammarRule>[];
    var replaced = false;
    for (final rule in model.rules) {
      if (rule.name == ruleName) {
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
        final helper = result.optimizedModel.ruleByName(expr.name);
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
    return 'Collapsed nested @flatten wrappers';
  }
  if (source is FlattenParser) {
    return 'Removed redundant @flatten on a parser that already returns a String';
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
  if (source is SequenceParser && target is StringParser) {
    return 'Merged consecutive literals into a single string literal';
  }
  if (source is OptionalParser) {
    return 'Removed redundant ? optional wrapper on a nullable expression';
  }
  if (source is SkipParser) {
    return 'Removed no-op @skip wrapper';
  }
  if (source is TrimmingParser && target is TrimmingParser) {
    return 'Collapsed duplicate nested @trim wrappers';
  }
  if (source.isEqualTo(target)) {
    return 'Deduplicated identical sub-expression into a shared rule';
  }
  return 'Simplified ${describeParser(source)} → ${describeParser(target)}';
}

GrammarModel _restoreModelMetadata(
  GrammarModel decompiled,
  GrammarModel original,
  Map<String, GrammarRule> originalRules,
) => GrammarModel(
  name: original.name,
  definitionName: original.definitionName,
  defaultLanguage: original.defaultLanguage,
  headers: original.headers,
  members: original.members,
  docComment: original.docComment,
  startRule: decompiled.startRule,
  rules: [
    for (final rule in decompiled.rules)
      if (originalRules[rule.name] case final orig?)
        rule.copyWith(
          docComment: orig.docComment,
          type: orig.type,
          generic: orig.generic,
        )
      else
        rule,
  ],
);
