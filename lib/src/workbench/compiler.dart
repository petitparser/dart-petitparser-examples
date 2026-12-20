import 'package:collection/collection.dart';
import 'package:meta/meta.dart';
import 'package:petitparser/debug.dart';
import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';

import 'diagnostics.dart';
import 'model.dart';

const _pickListEq = ListEquality<int>();

/// Transparent [DelegateParser] that carries a host-language [ActionExpr]
/// through compilation, `optimize()` (untouched by `RemoveDelegate`), and
/// decompilation without altering live Playground parsing.
@internal
final class ActionMarkerParser extends DelegateParser<Object?, Object?> {
  /// Creates an [ActionMarkerParser].
  new(super.delegate, this.kind, this.code, {this.arity, this.message});

  /// Action kind.
  final ActionKind kind;

  /// Target-language code or type expression.
  final TargetCode code;

  /// Optional explicit arity for `@map`.
  final int? arity;

  /// Optional failure message for `@where`.
  final String? message;

  @override
  Result<Object?> parseOn(Context context) => delegate.parseOn(context);

  @override
  int fastParseOn(String buffer, int position) =>
      delegate.fastParseOn(buffer, position);

  @override
  ActionMarkerParser copy() =>
      ActionMarkerParser(delegate, kind, code, arity: arity, message: message);

  @override
  bool hasEqualProperties(ActionMarkerParser other) =>
      super.hasEqualProperties(other) &&
      kind == other.kind &&
      code == other.code &&
      arity == other.arity &&
      message == other.message;

  @override
  String toString() => '${super.toString()}[@${kind.name}]';
}

/// Transparent [DelegateParser] that carries an inline [CommentExpr] through
/// compilation, optimization, and decompilation.
@internal
final class CommentMarkerParser extends DelegateParser<Object?, Object?> {
  /// Creates a [CommentMarkerParser].
  new(super.delegate, this.comment);

  /// Preserved comment text.
  final String comment;

  @override
  Result<Object?> parseOn(Context context) => delegate.parseOn(context);

  @override
  int fastParseOn(String buffer, int position) =>
      delegate.fastParseOn(buffer, position);

  @override
  CommentMarkerParser copy() => CommentMarkerParser(delegate, comment);

  @override
  bool hasEqualProperties(CommentMarkerParser other) =>
      super.hasEqualProperties(other) && comment == other.comment;

  @override
  String toString() => '${super.toString()}[/* $comment */]';
}

/// Safe live-executable [DelegateParser] implementing `@pick(index)` in the
/// Workbench Playground while preserving [index] across optimization.
@internal
final class WorkbenchPickParser extends DelegateParser<Object?, Object?> {
  /// Creates a [WorkbenchPickParser].
  new(super.delegate, this.index);

  /// Element index (supports negative indices from the end).
  final int index;

  @override
  Result<Object?> parseOn(Context context) {
    final result = delegate.parseOn(context);
    if (result is Failure) return result;
    final value = result.value;
    if (value is List) {
      final resolved = index < 0 ? value.length + index : index;
      if (resolved >= 0 && resolved < value.length) {
        return result.success(value[resolved]);
      }
      return result.failure(
        'pick index $index out of range (length ${value.length})',
      );
    }
    return result.failure('pick expects a List value');
  }

  @override
  int fastParseOn(String buffer, int position) =>
      delegate.fastParseOn(buffer, position);

  @override
  WorkbenchPickParser copy() => WorkbenchPickParser(delegate, index);

  @override
  bool hasEqualProperties(WorkbenchPickParser other) =>
      super.hasEqualProperties(other) && index == other.index;

  @override
  String toString() => '${super.toString()}[@pick($index)]';
}

/// Safe live-executable [DelegateParser] implementing `@permute(indexes)` in
/// the Workbench Playground while preserving [indexes] across optimization.
@internal
final class WorkbenchPermuteParser extends DelegateParser<Object?, Object?> {
  /// Creates a [WorkbenchPermuteParser].
  new(super.delegate, List<int> indexes)
    : indexes = List<int>.of(indexes, growable: false);

  /// Element indices (supports negative indices from the end).
  final List<int> indexes;

  @override
  Result<Object?> parseOn(Context context) {
    final result = delegate.parseOn(context);
    if (result is Failure) return result;
    final value = result.value;
    if (value is List) {
      final out = <Object?>[];
      for (final idx in indexes) {
        final resolved = idx < 0 ? value.length + idx : idx;
        if (resolved < 0 || resolved >= value.length) {
          return result.failure(
            'permute index $idx out of range (length ${value.length})',
          );
        }
        out.add(value[resolved]);
      }
      return result.success(out);
    }
    return result.failure('permute expects a List value');
  }

  @override
  int fastParseOn(String buffer, int position) =>
      delegate.fastParseOn(buffer, position);

  @override
  WorkbenchPermuteParser copy() => WorkbenchPermuteParser(delegate, indexes);

  @override
  bool hasEqualProperties(WorkbenchPermuteParser other) =>
      super.hasEqualProperties(other) &&
      _pickListEq.equals(indexes, other.indexes);

  @override
  String toString() => '${super.toString()}[@permute(${indexes.join(', ')})]';
}

final _ruleAnalysisCache = Expando<Map<String, RuleAnalysis?>>();
final _ownerByParserCache = Expando<Map<Parser, String>>();
final _ruleLintCountsCache = Expando<Map<String, int>>();
final _ruleNullableCache = Expando<Map<String, bool>>();

/// Compiled, statically analyzed representation of a [GrammarModel].
final class CompiledGrammar {
  /// Creates a [CompiledGrammar].
  const new({
    required this.model,
    required this.startRule,
    required this.parser,
    required this.rules,
    required this.analyzer,
    required this.lintIssues,
    required this.diagnostics,
  });

  /// Source grammar model.
  final GrammarModel model;

  /// Name of the effective start rule.
  final String startRule;

  /// Root compiled parser.
  final Parser<Object?> parser;

  /// Map of declared non-parameterized rule names to their labeled parsers.
  final Map<String, LabeledParser<Object?>> rules;

  /// Static grammar analyzer built over [parser].
  final Analyzer analyzer;

  /// All lint issues reported by `linter(parser)`.
  final List<LinterIssue> lintIssues;

  /// Combined import and compilation diagnostics.
  final List<ImportDiagnostic> diagnostics;

  /// Whether executing [parser] is free of fatal lint errors.
  bool get isSafeToRun =>
      !lintIssues.any((issue) => issue.type == LinterType.error);

  /// Returns static analysis details for [ruleName], or `null` if unavailable.
  ///
  /// Results are memoized per [CompiledGrammar] instance so repeated lookups
  /// during interactive editing remain fast on large grammars.
  RuleAnalysis? analyzeRule(String ruleName) {
    final cache = _ruleAnalysisCache[this] ??= <String, RuleAnalysis?>{};
    if (cache.containsKey(ruleName)) return cache[ruleName];
    final target = rules[ruleName];
    if (target == null) return cache[ruleName] = null;
    final inRootGraph = analyzer.parsers.contains(target);
    final ruleAnalyzer = inRootGraph ? analyzer : Analyzer(target);
    final ruleIssues = inRootGraph ? lintIssues : linter(target);
    final nullable = ruleAnalyzer.isNullable(target);
    final first = _formatTerminalSet(ruleAnalyzer.firstSet(target));
    final follow = _formatTerminalSet(ruleAnalyzer.followSet(target));
    final cycle = ruleAnalyzer
        .cycleSet(target)
        .map((p) => p is LabeledParser ? p.label : describeParser(p))
        .toList();
    final scopedIssues = <LinterIssue>[];
    final reachable = ruleAnalyzer.allChildren(target);
    for (final issue in ruleIssues) {
      if (issue.parser == target || reachable.contains(issue.parser)) {
        scopedIssues.add(issue);
      }
    }
    return cache[ruleName] = RuleAnalysis(
      ruleName: ruleName,
      isNullable: nullable,
      firstSet: first,
      followSet: follow,
      cycleSet: cycle,
      lintIssues: scopedIssues,
    );
  }

  /// Returns whether [ruleName] is nullable using the root [analyzer] without
  /// computing FIRST/FOLLOW sets.
  bool isRuleNullable(String ruleName) {
    final cache = _ruleNullableCache[this] ??= <String, bool>{};
    return cache.putIfAbsent(ruleName, () {
      final target = rules[ruleName];
      if (target == null) return false;
      if (analyzer.parsers.contains(target)) {
        return analyzer.isNullable(target);
      }
      return false;
    });
  }

  /// Returns the nearest enclosing production rule name owning [target], or
  /// `null` if [target] does not belong to any declared rule.
  ///
  /// Walks each labeled production independently and stops at nested rule
  /// boundaries so issues inside a callee are attributed to that callee rather
  /// than to `start` or an arbitrary caller.
  String? owningRuleOf(Parser target) {
    var ownerByParser = _ownerByParserCache[this];
    if (ownerByParser == null) {
      ownerByParser = Map<Parser, String>.identity();
      for (final entry in rules.entries) {
        final ruleName = entry.key;
        final root = entry.value;
        ownerByParser[root] = ruleName;
        final visited = Set<Parser>.identity()..add(root);
        void walk(Parser node) {
          for (final child in node.children) {
            if (!visited.add(child)) continue;
            if (child is LabeledParser && rules.containsKey(child.label)) {
              // Stop at nested production rule boundaries.
              continue;
            }
            ownerByParser!.putIfAbsent(child, () => ruleName);
            walk(child);
          }
        }

        walk(root);
      }

      // Cover any nodes reachable from the root parser not yet indexed.
      final fallbackRule = startRule.isEmpty ? null : startRule;
      if (fallbackRule != null) {
        final visited = Set<Parser>.identity();
        void walkFallback(Parser node, String? currentRule) {
          if (!visited.add(node)) return;
          final rule = node is LabeledParser && rules.containsKey(node.label)
              ? node.label
              : currentRule;
          if (rule != null) {
            ownerByParser!.putIfAbsent(node, () => rule);
          }
          for (final child in node.children) {
            walkFallback(child, rule);
          }
        }

        walkFallback(parser, fallbackRule);
      }
      _ownerByParserCache[this] = ownerByParser;
    }
    return ownerByParser[target];
  }

  /// Returns the number of root-graph [lintIssues] directly owned by
  /// [ruleName], computed once per [CompiledGrammar].
  int ruleLintCount(String ruleName) {
    var counts = _ruleLintCountsCache[this];
    if (counts == null) {
      counts = <String, int>{};
      for (final issue in lintIssues) {
        final owner = owningRuleOf(issue.parser);
        if (owner != null) {
          counts[owner] = (counts[owner] ?? 0) + 1;
        }
      }
      _ruleLintCountsCache[this] = counts;
    }
    return counts[ruleName] ?? 0;
  }
}

/// Static FIRST/FOLLOW/cycle analysis summary for a single production rule.
@immutable
final class RuleAnalysis {
  /// Creates a [RuleAnalysis].
  const new({
    required this.ruleName,
    required this.isNullable,
    required this.firstSet,
    required this.followSet,
    required this.cycleSet,
    required this.lintIssues,
  });

  /// Production name.
  final String ruleName;

  /// Whether the rule can succeed without consuming input.
  final bool isNullable;

  /// Formatted terminal labels in the FIRST set (excluding `ε`).
  final List<String> firstSet;

  /// Formatted terminal labels in the FOLLOW set (excluding `ε`).
  final List<String> followSet;

  /// Labels/descriptions of parsers in the left-recursion cycle set.
  final List<String> cycleSet;

  /// Lint issues attributable to this rule or its reachable children.
  final List<LinterIssue> lintIssues;
}

/// A single entry recorded by `trace()` during playground execution.
@immutable
final class TraceEntry {
  /// Creates a [TraceEntry].
  const new({
    required this.label,
    required this.isRule,
    required this.level,
    required this.start,
    required this.stop,
    required this.succeeded,
    this.message,
    this.valuePreview,
  });

  /// Rule label or parser description.
  final String label;

  /// Whether this entry corresponds to a labeled production rule.
  final bool isRule;

  /// Nesting depth in the trace tree.
  final int level;

  /// Start character offset in the input buffer.
  final int start;

  /// End character offset in the input buffer (equals [start] on failure).
  final int stop;

  /// Whether this activation succeeded.
  final bool succeeded;

  /// Failure message if [succeeded] is `false`.
  final String? message;

  /// Truncated preview of the matched value if [succeeded] is `true`.
  final String? valuePreview;
}

/// A farthest-failure diagnostic entry recorded by `diagnose()`.
@immutable
final class DiagnoseEntry {
  /// Creates a [DiagnoseEntry].
  const new({
    required this.position,
    required this.line,
    required this.column,
    required this.message,
    required this.stack,
  });

  /// Zero-based character offset of the failure.
  final int position;

  /// 1-based line number.
  final int line;

  /// 1-based column number.
  final int column;

  /// Failure message.
  final String message;

  /// Active rule/parser call stack from outermost down to failing parser.
  final List<String> stack;
}

/// Result of running a [CompiledGrammar] against sample input.
@immutable
final class PlaygroundResult {
  /// Creates a [PlaygroundResult].
  const new({
    required this.succeeded,
    this.blockedByLintErrors = false,
    this.stepLimitExceeded = false,
    required this.elapsedMicroseconds,
    required this.steps,
    this.value,
    this.matchedPosition,
    this.failureMessage,
    this.failurePosition,
    this.failureLocation,
    this.traceEntries = const [],
    this.traceTree = const [],
    this.traceTruncated = false,
    this.diagnoseEntries = const [],
    this.profileEntries = const [],
    this.backtrackEntries = const [],
    this.progressEntries = const [],
    this.positionHits = const [],
  });

  /// Whether parsing succeeded.
  final bool succeeded;

  /// Whether execution was aborted before running due to fatal lint errors.
  final bool blockedByLintErrors;

  /// Whether execution exceeded the activation step budget.
  final bool stepLimitExceeded;

  /// Elapsed execution time in microseconds.
  final int elapsedMicroseconds;

  /// Total parser activations recorded by the step guard.
  final int steps;

  /// Matched value when [succeeded] is `true`.
  final Object? value;

  /// End character offset consumed when [succeeded] is `true`.
  final int? matchedPosition;

  /// Failure message when [succeeded] is `false`.
  final String? failureMessage;

  /// Failure offset when [succeeded] is `false`.
  final int? failurePosition;

  /// 1-based `(line, column)` failure location when [succeeded] is `false`.
  final ({int line, int column})? failureLocation;

  /// Collected trace events (completed exit events in tree order).
  final List<TraceEntry> traceEntries;

  /// Hierarchical collapsible trace tree rooted at top-level activations.
  final List<TraceNode> traceTree;

  /// Whether [traceEntries] was capped at `maxTraceEntries`.
  final bool traceTruncated;

  /// Farthest-failure call stacks recorded on failure.
  final List<DiagnoseEntry> diagnoseEntries;

  /// Per-rule profiling statistics from `profile()`, sorted by elapsed time.
  final List<ProfileEntry> profileEntries;

  /// Redundant re-parse hotspots from `backtrack()`, sorted by duplicates.
  final List<BacktrackEntry> backtrackEntries;

  /// Cursor position progression steps from `progress()`.
  final List<ProgressEntry> progressEntries;

  /// Activation counts per character offset (`0..input.length`) for heatmap
  /// visualization.
  final List<int> positionHits;
}

const _maxMacroDepth = 32;

/// Compiles [model] into a live, labeled, linted [CompiledGrammar].
CompiledGrammar compileGrammar(GrammarModel model, {String? startRule}) {
  final diagnostics = <ImportDiagnostic>[...model.diagnostics];
  final effectiveStart = startRule ?? model.effectiveStartRule;
  if (effectiveStart == null || model.rules.isEmpty) {
    final emptyParser = failure<Object?>(message: 'empty grammar');
    final analyzer = Analyzer(emptyParser);
    return CompiledGrammar(
      model: model,
      startRule: effectiveStart ?? '',
      parser: emptyParser,
      rules: const {},
      analyzer: analyzer,
      lintIssues: linter(emptyParser),
      diagnostics: [
        ...diagnostics,
        const ImportDiagnostic(
          DiagnosticSeverity.error,
          'Grammar defines no rules.',
        ),
      ],
    );
  }

  final ruleMap = <String, GrammarRule>{};
  for (final rule in model.rules) {
    if (ruleMap.containsKey(rule.name)) {
      diagnostics.add(
        ImportDiagnostic(
          DiagnosticSeverity.warning,
          'Duplicate rule definition "${rule.name}"; using the first.',
          ruleName: rule.name,
        ),
      );
      continue;
    }
    ruleMap[rule.name] = rule;
  }

  final placeholders = <String, SettableParser<Object?>>{
    for (final entry in ruleMap.entries)
      if (entry.value.parameters.isEmpty) entry.key: undefined<Object?>(),
  };

  final compiler = _ExprCompiler(
    ruleMap: ruleMap,
    placeholders: placeholders,
    diagnostics: diagnostics,
  );

  for (final entry in placeholders.entries) {
    final rule = ruleMap[entry.key];
    if (rule == null) continue;
    final body = compiler.compile(
      rule.expression,
      currentRule: rule.name,
      env: const {},
      depth: 0,
    );
    entry.value.set(body.labeled(rule.name));
  }

  final rootPlaceholder = placeholders[effectiveStart];
  final rawRoot =
      rootPlaceholder ??
      failure<Object?>(message: 'Undefined start rule "$effectiveStart"');
  final resolved = resolve<Object?>(rawRoot);

  final labeledRules = <String, LabeledParser<Object?>>{};
  for (final parser in allParser(resolved)) {
    if (parser is LabeledParser && ruleMap.containsKey(parser.label)) {
      labeledRules.putIfAbsent(parser.label, () => parser);
    }
  }
  // Also resolve standalone/unreachable rules so Playground, Examples, and
  // First/Follow can run and inspect any declared rule directly.
  for (final entry in placeholders.entries) {
    if (labeledRules.containsKey(entry.key)) continue;
    final standalone = resolve<Object?>(entry.value);
    if (standalone is LabeledParser<Object?>) {
      labeledRules[entry.key] = standalone;
    } else {
      labeledRules[entry.key] = standalone.labeled(entry.key);
    }
  }

  final analyzer = Analyzer(resolved);
  final issues = linter(resolved);
  return CompiledGrammar(
    model: model,
    startRule: effectiveStart,
    parser: resolved,
    rules: labeledRules,
    analyzer: analyzer,
    lintIssues: issues,
    diagnostics: diagnostics,
  );
}

final class _ExprCompiler {
  new({
    required this.ruleMap,
    required this.placeholders,
    required this.diagnostics,
  });

  final Map<String, GrammarRule> ruleMap;
  final Map<String, SettableParser<Object?>> placeholders;
  final List<ImportDiagnostic> diagnostics;
  final Set<String> _reportedUndefined = {};

  Parser<Object?> compile(
    GrammarExpr expr, {
    required String currentRule,
    required Map<String, Parser<Object?>> env,
    required int depth,
  }) {
    if (depth > _maxMacroDepth) {
      diagnostics.add(
        ImportDiagnostic(
          DiagnosticSeverity.error,
          'Maximum parameterized rule expansion depth exceeded.',
          ruleName: currentRule,
        ),
      );
      return failure<Object?>(message: 'macro expansion limit exceeded');
    }

    switch (expr) {
      case RefExpr(:final name, :final arguments):
        if (arguments.isEmpty) {
          final bound = env[name];
          if (bound != null) return bound;
          final target = placeholders[name];
          if (target != null) return target;
        }
        final rule = ruleMap[name];
        if (rule == null) {
          if (_reportedUndefined.add('$currentRule:$name')) {
            diagnostics.add(
              ImportDiagnostic(
                DiagnosticSeverity.error,
                'Undefined rule "$name".',
                ruleName: currentRule,
              ),
            );
          }
          return failure<Object?>(message: 'Undefined rule "$name"');
        }
        if (rule.parameters.isEmpty) {
          return placeholders[name] ??
              failure<Object?>(message: 'Undefined rule "$name"');
        }
        if (arguments.length != rule.parameters.length) {
          diagnostics.add(
            ImportDiagnostic(
              DiagnosticSeverity.error,
              'Rule "$name" expects ${rule.parameters.length} argument(s), '
              'got ${arguments.length}.',
              ruleName: currentRule,
            ),
          );
          return failure<Object?>(message: 'Argument count mismatch for $name');
        }
        final nextEnv = <String, Parser<Object?>>{...env};
        for (var i = 0; i < rule.parameters.length; i++) {
          nextEnv[rule.parameters[i].name] = compile(
            arguments[i],
            currentRule: currentRule,
            env: env,
            depth: depth + 1,
          );
        }
        return compile(
          rule.expression,
          currentRule: rule.name,
          env: nextEnv,
          depth: depth + 1,
        );

      case StringLiteralExpr(:final value, :final ignoreCase):
        if (value.isEmpty) return epsilonWith<String>('');
        if (value.length == 1 && !ignoreCase) return char(value);
        return string(value, ignoreCase: ignoreCase);

      case CharClassExpr(:final pattern):
        try {
          return patternParser(pattern);
        } on FormatException catch (error) {
          diagnostics.add(
            ImportDiagnostic(
              DiagnosticSeverity.error,
              'Invalid character class [$pattern]: ${error.message}',
              ruleName: currentRule,
            ),
          );
          return failure<Object?>(
            message: 'invalid character class [$pattern]',
          );
        }

      case BuiltinCharExpr(:final kind):
        return switch (kind) {
          BuiltinChar.any => any(),
          BuiltinChar.digit => digit(),
          BuiltinChar.letter => letter(),
          BuiltinChar.word => word(),
          BuiltinChar.whitespace => whitespace(),
          BuiltinChar.uppercase => uppercase(),
          BuiltinChar.lowercase => lowercase(),
          BuiltinChar.newline => newline(),
          BuiltinChar.eof => endOfInput(),
          BuiltinChar.epsilon => epsilon(),
          BuiltinChar.position => position(),
        };

      case FailureExpr(:final message):
        return failure<Object?>(message: message);

      case SequenceExpr(:final children):
        if (children.isEmpty) return epsilon();
        if (children.length == 1) {
          return compile(
            children.first,
            currentRule: currentRule,
            env: env,
            depth: depth + 1,
          );
        }
        return [
          for (final child in children)
            compile(
              child,
              currentRule: currentRule,
              env: env,
              depth: depth + 1,
            ),
        ].toSequenceParser();

      case ChoiceExpr(:final children):
        if (children.isEmpty) return failure<Object?>(message: 'empty choice');
        if (children.length == 1) {
          return compile(
            children.first,
            currentRule: currentRule,
            env: env,
            depth: depth + 1,
          );
        }
        final compiled = [
          for (final child in children)
            compile(
              child,
              currentRule: currentRule,
              env: env,
              depth: depth + 1,
            ),
        ];
        if (compiled.every((p) => p is Parser<String>)) {
          return compiled.cast<Parser<String>>().toChoiceParser();
        }
        return compiled.toChoiceParser();

      case RepeatExpr(
        :final child,
        :final min,
        :final max,
        :final mode,
        :final limit,
      ):
        if (max != null && min > max) {
          diagnostics.add(
            ImportDiagnostic(
              DiagnosticSeverity.error,
              'Invalid repeat bounds {$min,$max} (min > max).',
              ruleName: currentRule,
            ),
          );
          return failure<Object?>(message: 'invalid repeat bounds {$min,$max}');
        }
        final inner = compile(
          child,
          currentRule: currentRule,
          env: env,
          depth: depth + 1,
        );
        final effectiveMax = max ?? unbounded;
        if (mode == RepeatMode.possessive) {
          return inner.repeat(min, effectiveMax);
        }
        final limitParser = limit == null
            ? endOfInput()
            : compile(
                limit,
                currentRule: currentRule,
                env: env,
                depth: depth + 1,
              );
        return mode == RepeatMode.greedy
            ? inner.repeatGreedy(limitParser, min, effectiveMax)
            : inner.repeatLazy(limitParser, min, effectiveMax);

      case SeparatedExpr(
        :final element,
        :final separator,
        :final min,
        :final max,
      ):
        if (max != null && min > max) {
          diagnostics.add(
            ImportDiagnostic(
              DiagnosticSeverity.error,
              'Invalid separated repeat bounds {$min,$max} (min > max).',
              ruleName: currentRule,
            ),
          );
          return failure<Object?>(
            message: 'invalid separated repeat bounds {$min,$max}',
          );
        }
        final elemParser = compile(
          element,
          currentRule: currentRule,
          env: env,
          depth: depth + 1,
        );
        final sepParser = compile(
          separator,
          currentRule: currentRule,
          env: env,
          depth: depth + 1,
        );
        return elemParser.repeatSeparated(sepParser, min, max ?? unbounded);

      case OptionalExpr(:final child):
        return compile(
          child,
          currentRule: currentRule,
          env: env,
          depth: depth + 1,
        ).optional();

      case LookaheadExpr(:final child, :final positive):
        final inner = compile(
          child,
          currentRule: currentRule,
          env: env,
          depth: depth + 1,
        );
        return positive ? inner.and() : inner.not();

      case ModifierExpr(
        :final child,
        :final kind,
        :final before,
        :final after,
        :final label,
        :final message,
      ):
        final inner = compile(
          child,
          currentRule: currentRule,
          env: env,
          depth: depth + 1,
        );
        return switch (kind) {
          GrammarModifier.trim => inner.trim(
            before == null
                ? null
                : compile(
                    before,
                    currentRule: currentRule,
                    env: env,
                    depth: depth + 1,
                  ),
            after == null
                ? null
                : compile(
                    after,
                    currentRule: currentRule,
                    env: env,
                    depth: depth + 1,
                  ),
          ),
          GrammarModifier.flatten => inner.flatten(message: message),
          GrammarModifier.token => inner.token(),
          GrammarModifier.end =>
            message == null ? inner.end() : inner.end(message: message),
          GrammarModifier.skip => inner.skip(
            before: before == null
                ? null
                : compile(
                    before,
                    currentRule: currentRule,
                    env: env,
                    depth: depth + 1,
                  ),
            after: after == null
                ? null
                : compile(
                    after,
                    currentRule: currentRule,
                    env: env,
                    depth: depth + 1,
                  ),
          ),
          GrammarModifier.label => inner.labeled(label ?? currentRule),
        };

      case PickExpr(:final child, :final index):
        return WorkbenchPickParser(
          compile(child, currentRule: currentRule, env: env, depth: depth + 1),
          index,
        );

      case PermuteExpr(:final child, :final indexes):
        return WorkbenchPermuteParser(
          compile(child, currentRule: currentRule, env: env, depth: depth + 1),
          indexes,
        );

      case CommentExpr(:final child, :final comment):
        return CommentMarkerParser(
          compile(child, currentRule: currentRule, env: env, depth: depth + 1),
          comment,
        );

      case ActionExpr(
        :final child,
        :final kind,
        :final code,
        :final arity,
        :final message,
      ):
        return ActionMarkerParser(
          compile(child, currentRule: currentRule, env: env, depth: depth + 1),
          kind,
          code,
          arity: arity,
          message: message,
        );
    }
  }
}

/// Normalizes a PEG character-class body [classBody] (which may contain
/// backslash escapes such as `\n`, `\r`, `\t`, `\xNN`, `\uNNNN`, `\-`, `\^`,
/// `\]`, `\\`) into the raw string argument expected by PetitParser's
/// `pattern(...)`, or returns `null` if the class represents a single literal
/// `'^'` character (which must be matched with `char('^')` because `pattern`
/// interprets a leading `'^'` as negation).
///
/// Throws a [FormatException] if [classBody] is empty or contains an inverted
/// character range (`start > end`).
String? normalizeCharClassPattern(String classBody) {
  if (classBody.isEmpty) {
    throw const FormatException('Empty character class');
  }
  var index = 0;
  final isNegated = classBody.startsWith('^');
  if (isNegated) index = 1;

  int readUnit() {
    final ch = classBody.codeUnitAt(index++);
    if (ch == 0x5C && index < classBody.length) {
      final esc = classBody.codeUnitAt(index++);
      return switch (esc) {
        0x6E => 0x0A, // \n
        0x72 => 0x0D, // \r
        0x74 => 0x09, // \t
        0x66 => 0x0C, // \f
        0x62 => 0x08, // \b
        0x76 => 0x0B, // \v
        0x30 => 0x00, // \0
        0x78 when index + 2 <= classBody.length => int.parse(
          classBody.substring(index, index += 2),
          radix: 16,
        ),
        0x75 when index + 4 <= classBody.length => int.parse(
          classBody.substring(index, index += 4),
          radix: 16,
        ),
        _ => esc,
      };
    }
    return ch;
  }

  final singles = StringBuffer();
  final ranges = <(int, int)>[];
  while (index < classBody.length) {
    final start = readUnit();
    if (index + 1 < classBody.length && classBody.codeUnitAt(index) == 0x2D) {
      index++; // skip '-'
      final stop = readUnit();
      if (start > stop) {
        throw FormatException(
          'Invalid range "${String.fromCharCode(start)}-'
          '${String.fromCharCode(stop)}" (start > end)',
        );
      }
      ranges.add((start, stop));
    } else {
      singles.writeCharCode(start);
    }
  }

  // Re-encode safely for PetitParser's pattern(): literal '-' goes at the end
  // (or start when paired only with '^'), literal '^' never goes at index 0
  // unless negating, and no backslash escapes remain.
  final normalized = StringBuffer();
  if (isNegated) normalized.write('^');
  var hasDash = false;
  var hasCaret = false;
  for (final code in singles.toString().codeUnits) {
    if (code == 0x2D) {
      hasDash = true;
    } else if (code == 0x5E && normalized.isEmpty) {
      hasCaret = true;
    } else {
      normalized.writeCharCode(code);
    }
  }
  for (final (start, stop) in ranges) {
    if (!isNegated && normalized.isEmpty && start == 0x5E) {
      if (stop == 0x5E) {
        hasCaret = true;
      } else {
        normalized
          ..writeCharCode(0x5F)
          ..write('-')
          ..writeCharCode(stop);
        hasCaret = true;
      }
    } else {
      normalized
        ..writeCharCode(start)
        ..write('-')
        ..writeCharCode(stop);
    }
  }
  if (!isNegated && normalized.isEmpty && hasCaret) {
    if (hasDash) {
      // Leading '-' is literal in PetitParser pattern(), keeping '^' off idx 0.
      return '-^';
    }
    // Single literal '^' cannot be represented by pattern('^').
    return null;
  }
  if (hasCaret) normalized.write('^');
  if (hasDash) normalized.write('-');
  return normalized.toString();
}

/// Compiles a PEG character-class body [classBody] into a PetitParser character
/// parser.
Parser<String> patternParser(String classBody) {
  final normalized = normalizeCharClassPattern(classBody);
  if (normalized == null) return char('^');
  return pattern(normalized);
}

final class _StepBudgetExceeded implements Exception {
  const new();
}

/// Runs [compiled] (or a single named rule [ruleName]) against [input] with
/// static lint gating, a dynamic activation step budget, and optional
/// `trace()`, `diagnose()`, `profile()`, `backtrack()`, and `progress()`
/// collection.
PlaygroundResult runPlayground(
  CompiledGrammar compiled,
  String input, {
  String? ruleName,
  int maxSteps = 100000,
  bool collectTrace = true,
  bool labeledOnlyTrace = true,
  int maxTraceEntries = 3000,
  bool collectProfile = true,
  bool collectBacktrack = true,
  bool collectProgress = true,
  int maxProgressEntries = 5000,
}) {
  final target = ruleName == null
      ? compiled.parser
      : (compiled.rules[ruleName] ?? compiled.parser);
  final targetIssues = ruleName == null
      ? compiled.lintIssues
      : (compiled.analyzeRule(ruleName)?.lintIssues ?? compiled.lintIssues);
  final blocking = targetIssues.where((i) => i.type == LinterType.error);
  if (blocking.isNotEmpty) {
    final first = blocking.first;
    return PlaygroundResult(
      succeeded: false,
      blockedByLintErrors: true,
      elapsedMicroseconds: 0,
      steps: 0,
      failureMessage:
          'Blocked by lint error (${first.title}): '
          '${first.description}',
      failurePosition: 0,
      failureLocation: (line: 1, column: 1),
    );
  }

  final ruleNames = compiled.rules.keys.toSet();
  bool isTrackedRule(Parser p) =>
      p is LabeledParser && ruleNames.contains(p.label);
  // Never instrument synthetic ContinuationParser wrappers added by the step
  // guard or outer debug combinators.
  bool isOriginalParser(Parser p) => p is! ContinuationParser;
  final filterPredicate = labeledOnlyTrace ? isTrackedRule : isOriginalParser;

  var steps = 0;

  // Step-budget guard wraps every node.
  var instrumented = transformParser(
    target,
    <P>(parser) => parser.callCC((continuation, context) {
      if (++steps > maxSteps) {
        throw const _StepBudgetExceeded();
      }
      return continuation(context);
    }),
  );

  final traceEntries = <TraceEntry>[];
  final rootTraceBuilders = <_TraceBuilder>[];
  final traceStack = <_TraceBuilder>[];
  var traceTruncated = false;
  var traceCount = 0;

  if (collectTrace) {
    instrumented = trace(
      instrumented,
      predicate: filterPredicate,
      output: (event) {
        final parser = event.parser;
        final isRule = isTrackedRule(parser);
        final label = parser is LabeledParser
            ? parser.label
            : describeParser(parser);
        final result = event.result;
        if (result == null) {
          // Enter event (pre-order)
          if (traceCount >= maxTraceEntries) {
            traceTruncated = true;
            traceStack.add(_TraceBuilder.truncated());
            return;
          }
          traceCount++;
          final builder = _TraceBuilder(
            label: label,
            isRule: isRule,
            level: event.level,
            start: event.context.position,
          );
          if (traceStack.isEmpty) {
            rootTraceBuilders.add(builder);
          } else {
            final parent = traceStack.last;
            if (!parent.isTruncated) {
              parent.children.add(builder);
            }
          }
          traceStack.add(builder);
        } else {
          // Exit event (post-order)
          final builder = traceStack.isNotEmpty
              ? traceStack.removeLast()
              : null;
          if (builder != null && !builder.isTruncated) {
            builder
              ..stop = result.position
              ..succeeded = result is Success
              ..message = result is Failure ? result.message : null
              ..valuePreview = result is Success
                  ? _previewValue(result.value)
                  : null;
            traceEntries.add(
              TraceEntry(
                label: builder.label,
                isRule: builder.isRule,
                level: builder.level,
                start: builder.start,
                stop: builder.stop,
                succeeded: builder.succeeded,
                message: builder.message,
                valuePreview: builder.valuePreview,
              ),
            );
          }
        }
      },
    );
  }

  final backtrackEntries = <BacktrackEntry>[];
  if (collectBacktrack) {
    instrumented = backtrack(
      instrumented,
      predicate: filterPredicate,
      output: (frame) {
        final parser = frame.parser;
        final isRule = isTrackedRule(parser);
        final label = parser is LabeledParser
            ? parser.label
            : describeParser(parser);
        backtrackEntries.add(
          BacktrackEntry(
            label: label,
            isRule: isRule,
            count: frame.count,
            uniquePositions: frame.uniquePositions,
            duplicateCount: frame.duplicateCount,
            maxHits: frame.maxHits,
            worstPosition: frame.worstPosition,
          ),
        );
      },
    );
  }

  final progressEntries = <ProgressEntry>[];
  final positionHits = List<int>.filled(input.length + 1, 0);
  final seenAtPos = Map<Parser, Set<int>>.identity();
  var progressStep = 0;
  if (collectProgress || collectBacktrack) {
    instrumented = progress(
      instrumented,
      predicate: filterPredicate,
      output: (frame) {
        final pos = frame.position;
        if (pos >= 0 && pos < positionHits.length) {
          final visited = seenAtPos.putIfAbsent(frame.parser, () => <int>{});
          if (visited.add(pos)) {
            if (positionHits[pos] == 0) {
              positionHits[pos] = 1;
            }
          } else {
            positionHits[pos] = positionHits[pos] == 0
                ? 2
                : positionHits[pos] + 1;
          }
        }
        if (collectProgress && progressEntries.length < maxProgressEntries) {
          final parser = frame.parser;
          final isRule = isTrackedRule(parser);
          final label = parser is LabeledParser
              ? parser.label
              : describeParser(parser);
          progressEntries.add(
            ProgressEntry(
              step: progressStep,
              position: pos,
              label: label,
              isRule: isRule,
            ),
          );
        }
        progressStep++;
      },
    );
  }

  final diagnoseEntries = <DiagnoseEntry>[];
  instrumented = diagnose(
    instrumented,
    predicate: isTrackedRule,
    output: (frame) {
      final loc = frame.location;
      diagnoseEntries.add(
        DiagnoseEntry(
          position: frame.position,
          line: loc.line,
          column: loc.column,
          message: frame.failure.message,
          stack: [
            for (final p in frame.stack)
              if (p is LabeledParser) p.label else describeParser(p),
          ],
        ),
      );
    },
  );

  final stopwatch = Stopwatch()..start();
  try {
    final result = instrumented.parse(input);
    stopwatch.stop();
    final traceTree = [for (final b in rootTraceBuilders) b.build()];
    final profileEntries = collectProfile
        ? _collectProfile(
            target,
            input,
            maxSteps: maxSteps,
            isTrackedRule: isTrackedRule,
            predicate: filterPredicate,
          )
        : const <ProfileEntry>[];

    if (result is Success<Object?>) {
      return PlaygroundResult(
        succeeded: true,
        elapsedMicroseconds: stopwatch.elapsedMicroseconds,
        steps: steps,
        value: result.value,
        matchedPosition: result.position,
        traceEntries: traceEntries,
        traceTree: traceTree,
        traceTruncated: traceTruncated,
        profileEntries: profileEntries,
        backtrackEntries: backtrackEntries,
        progressEntries: progressEntries,
        positionHits: positionHits,
      );
    }
    final loc = result.location;
    return PlaygroundResult(
      succeeded: false,
      elapsedMicroseconds: stopwatch.elapsedMicroseconds,
      steps: steps,
      failureMessage: result.message,
      failurePosition: result.position,
      failureLocation: loc,
      traceEntries: traceEntries,
      traceTree: traceTree,
      traceTruncated: traceTruncated,
      diagnoseEntries: diagnoseEntries,
      profileEntries: profileEntries,
      backtrackEntries: backtrackEntries,
      progressEntries: progressEntries,
      positionHits: positionHits,
    );
  } on _StepBudgetExceeded {
    stopwatch.stop();
    final traceTree = [for (final b in rootTraceBuilders) b.build()];
    return PlaygroundResult(
      succeeded: false,
      stepLimitExceeded: true,
      elapsedMicroseconds: stopwatch.elapsedMicroseconds,
      steps: steps,
      failureMessage:
          'Execution aborted after exceeding $maxSteps parser steps '
          '(possible exponential backtracking or runaway recursion).',
      failurePosition: 0,
      failureLocation: (line: 1, column: 1),
      traceEntries: traceEntries,
      traceTree: traceTree,
      traceTruncated: traceTruncated,
      backtrackEntries: backtrackEntries,
      progressEntries: progressEntries,
      positionHits: positionHits,
    );
  }
}

List<ProfileEntry> _collectProfile(
  Parser<Object?> target,
  String input, {
  required int maxSteps,
  required bool Function(Parser) isTrackedRule,
  required bool Function(Parser)? predicate,
}) {
  var steps = 0;
  final entries = <ProfileEntry>[];
  final guarded = transformParser(
    target,
    <P>(parser) => parser.callCC((continuation, context) {
      if (++steps > maxSteps) throw const _StepBudgetExceeded();
      return continuation(context);
    }),
  );
  final profiled = profile(
    guarded,
    predicate: predicate,
    output: (frame) {
      if (frame.count == 0) return;
      final parser = frame.parser;
      final isRule = isTrackedRule(parser);
      final label = parser is LabeledParser
          ? parser.label
          : describeParser(parser);
      entries.add(
        ProfileEntry(
          label: label,
          isRule: isRule,
          count: frame.count,
          successCount: frame.successCount,
          failureCount: frame.failureCount,
          elapsedMicroseconds: frame.elapsed.inMicroseconds,
        ),
      );
    },
  );
  try {
    profiled.parse(input);
  } on _StepBudgetExceeded {
    return const [];
  }
  entries.sort((a, b) {
    final byTime = b.elapsedMicroseconds.compareTo(a.elapsedMicroseconds);
    return byTime != 0 ? byTime : b.count.compareTo(a.count);
  });
  return entries;
}

final class _TraceBuilder {
  new({
    required this.label,
    required this.isRule,
    required this.level,
    required this.start,
  }) : isTruncated = false,
       stop = start;

  new truncated()
    : label = '',
      isRule = false,
      level = 0,
      start = 0,
      stop = 0,
      isTruncated = true;

  final String label;
  final bool isRule;
  final int level;
  final int start;
  final bool isTruncated;
  int stop;
  bool succeeded = false;
  String? message;
  String? valuePreview;
  final List<_TraceBuilder> children = [];

  TraceNode build() => TraceNode(
    label: label,
    isRule: isRule,
    level: level,
    start: start,
    stop: stop,
    succeeded: succeeded,
    message: message,
    valuePreview: valuePreview,
    children: [for (final c in children) c.build()],
  );
}

/// Formats a parser into a concise, readable terminal or node description.
String describeParser(Parser parser) {
  if (parser is LabeledParser) return parser.label;
  if (parser is StringParser) {
    final lit = parser.literal
        .replaceAll('\n', r'\n')
        .replaceAll('\r', r'\r')
        .replaceAll('\t', r'\t');
    return parser is StringIgnoreCaseParser ? "'$lit'i" : "'$lit'";
  }
  if (parser is EndOfInputParser) return 'eof';
  if (parser is EpsilonParser) return 'ε';
  if (parser is NewlineParser) return 'newline';
  if (parser is PositionParser) return 'position';
  if (parser is WorkbenchPickParser) return '@pick(${parser.index})';
  if (parser is WorkbenchPermuteParser) {
    return '@permute(${parser.indexes.join(', ')})';
  }
  if (parser is ActionMarkerParser) return '@${parser.kind.name}';
  if (parser is CommentMarkerParser) return '/* ${parser.comment} */';
  if (parser is FailureParser) return "failure('${parser.message}')";
  if (parser is SingleCharacterParser) {
    final msg = parser.message;
    if (msg.endsWith(' expected')) {
      return msg.substring(0, msg.length - ' expected'.length);
    }
    return msg;
  }
  if (parser == Analyzer.sentinel) return 'ε';
  return parser.toString();
}

List<String> _formatTerminalSet(Iterable<Parser> parsers) {
  final result = <String>[];
  final seen = <String>{};
  for (final parser in parsers) {
    if (parser == Analyzer.sentinel) continue;
    final label = describeParser(parser);
    if (seen.add(label)) {
      result.add(label);
    }
  }
  return result;
}

String _previewValue(Object? value) {
  final text = value.toString().replaceAll('\n', r'\n').replaceAll('\r', r'\r');
  if (text.length <= 60) return text;
  return '${text.substring(0, 57)}...';
}
