import 'package:meta/meta.dart';
import 'package:petitparser/petitparser.dart';

import 'model.dart';

/// A single node rewrite performed by `optimize()`.
@immutable
final class OptimizationChange {
  /// Creates an [OptimizationChange].
  const new({
    this.index = -1,
    this.ruleName,
    required this.beforeDescription,
    required this.afterDescription,
    required this.reason,
  });

  /// Zero-based index of this rewrite within [OptimizationResult.changes],
  /// or `-1` if constructed outside `optimizeGrammar`.
  final int index;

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

/// Result of running PetitParser's `optimize()` on a compiled grammar.
final class OptimizationResult {
  /// Creates an [OptimizationResult].
  const new({
    required this.beforeModel,
    required this.optimizedModel,
    required this.optimizedParser,
    required this.beforeNodeCount,
    required this.afterNodeCount,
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

  /// Individual node rewrites reported by `optimize()`.
  final List<OptimizationChange> changes;

  /// Rule-by-rule PEG & AST diffs between [beforeModel] and [optimizedModel].
  final List<RuleOptimizationDiff> ruleDiffs;

  /// Number of rules whose definition simplified, was added, or was removed.
  int get simplifiedRuleCount => ruleDiffs.where((d) => d.changed).length;
}
