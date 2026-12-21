import 'package:collection/collection.dart';
import 'package:meta/meta.dart';
import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';

import 'diagnostics.dart';
import 'model.dart';
import 'peg/peg_lexer.dart';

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
  final String code;

  /// Optional explicit arity for `.map`.
  final int? arity;

  /// Optional failure message for `.where`.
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
  String toString() => '${super.toString()}[.${kind.name}]';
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

/// Safe live-executable [DelegateParser] implementing `.pick(index)` in the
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
  int fastParseOn(String buffer, int position) {
    final result = parseOn(Context(buffer, position));
    return result is Failure ? -1 : result.position;
  }

  @override
  WorkbenchPickParser copy() => WorkbenchPickParser(delegate, index);

  @override
  bool hasEqualProperties(WorkbenchPickParser other) =>
      super.hasEqualProperties(other) && index == other.index;

  @override
  String toString() => '${super.toString()}[.pick($index)]';
}

/// Safe live-executable [DelegateParser] implementing `.permute(indexes)` in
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
  int fastParseOn(String buffer, int position) {
    final result = parseOn(Context(buffer, position));
    return result is Failure ? -1 : result.position;
  }

  @override
  WorkbenchPermuteParser copy() => WorkbenchPermuteParser(delegate, indexes);

  @override
  bool hasEqualProperties(WorkbenchPermuteParser other) =>
      super.hasEqualProperties(other) &&
      _pickListEq.equals(indexes, other.indexes);

  @override
  String toString() => '${super.toString()}[.permute(${indexes.join(', ')})]';
}

/// Compiled, statically analyzed representation of a [GrammarModel].
final class CompiledGrammar {
  /// Creates a [CompiledGrammar].
  new({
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

  /// All lint issues reported across [LinterType.error], [LinterType.warning],
  /// and [LinterType.info].
  final List<LinterIssue> lintIssues;

  /// Combined import and compilation diagnostics.
  final List<ImportDiagnostic> diagnostics;

  final Map<String, RuleAnalysis?> _ruleAnalysisCache = {};
  Map<Parser, String>? _ownerByParserCache;
  Map<String, int>? _ruleLintCountsWarnErrCache;
  Map<String, int>? _ruleLintCountsAllCache;
  final Map<String, bool> _ruleNullableCache = {};
  final Map<(String?, bool), _InstrumentedTarget> _playgroundCache = {};

  /// Whether executing [parser] is free of fatal lint errors.
  bool get isSafeToRun =>
      !lintIssues.any((issue) => issue.type == LinterType.error);

  /// Returns static analysis details for [ruleName], or `null` if unavailable.
  ///
  /// Results are memoized per [CompiledGrammar] instance so repeated lookups
  /// during interactive editing remain fast on large grammars.
  RuleAnalysis? analyzeRule(String ruleName) {
    if (_ruleAnalysisCache.containsKey(ruleName)) {
      return _ruleAnalysisCache[ruleName];
    }
    final target = rules[ruleName];
    if (target == null) return _ruleAnalysisCache[ruleName] = null;
    final inRootGraph = analyzer.parsers.contains(target);
    final ruleAnalyzer = inRootGraph ? analyzer : Analyzer(target);
    final ruleIssues = inRootGraph ? lintIssues : _runLinter(ruleAnalyzer);
    final nullable = ruleAnalyzer.isNullable(target);
    final firstEntries = _collectTerminalSetEntries(
      ruleAnalyzer.firstSet(target),
      owningRuleOf,
    );
    final followEntries = _collectTerminalSetEntries(
      ruleAnalyzer.followSet(target),
      owningRuleOf,
    );
    final first = [for (final entry in firstEntries) entry.label];
    final follow = [for (final entry in followEntries) entry.label];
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
    return _ruleAnalysisCache[ruleName] = RuleAnalysis(
      ruleName: ruleName,
      isNullable: nullable,
      firstSet: first,
      followSet: follow,
      firstEntries: firstEntries,
      followEntries: followEntries,
      cycleSet: cycle,
      lintIssues: scopedIssues,
    );
  }

  /// Returns whether [ruleName] is nullable, handling both reachable and
  /// standalone/unreachable rules accurately without computing FIRST/FOLLOW.
  bool isRuleNullable(String ruleName) =>
      _ruleNullableCache.putIfAbsent(ruleName, () {
        final target = rules[ruleName];
        if (target == null) return false;
        if (analyzer.parsers.contains(target)) {
          return analyzer.isNullable(target);
        }
        return Analyzer(target).isNullable(target);
      });

  /// Returns the nearest enclosing production rule name owning [target], or
  /// `null` if [target] does not belong to any declared rule.
  ///
  /// Walks each labeled production independently and stops at nested rule
  /// boundaries so issues inside a callee are attributed to that callee rather
  /// than to `start` or an arbitrary caller.
  String? owningRuleOf(Parser target) {
    var ownerByParser = _ownerByParserCache;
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
      _ownerByParserCache = ownerByParser;
    }
    return ownerByParser[target];
  }

  /// Returns the number of root-graph [lintIssues] directly owned by
  /// [ruleName].
  ///
  /// By default (`includeInfo: false`), counts only [LinterType.error] and
  /// [LinterType.warning] issues; pass `includeInfo: true` to include
  /// [LinterType.info] hints as well.
  int ruleLintCount(String ruleName, {bool includeInfo = false}) {
    if (includeInfo) {
      var counts = _ruleLintCountsAllCache;
      if (counts == null) {
        counts = <String, int>{};
        for (final issue in lintIssues) {
          final owner = owningRuleOf(issue.parser);
          if (owner != null) {
            counts[owner] = (counts[owner] ?? 0) + 1;
          }
        }
        _ruleLintCountsAllCache = counts;
      }
      return counts[ruleName] ?? 0;
    }
    var counts = _ruleLintCountsWarnErrCache;
    if (counts == null) {
      counts = <String, int>{};
      for (final issue in lintIssues) {
        if (issue.type == LinterType.info) continue;
        final owner = owningRuleOf(issue.parser);
        if (owner != null) {
          counts[owner] = (counts[owner] ?? 0) + 1;
        }
      }
      _ruleLintCountsWarnErrCache = counts;
    }
    return counts[ruleName] ?? 0;
  }

  _InstrumentedTarget _getOrBuildInstrumented(
    String? ruleName,
    bool labeledOnly,
  ) => _playgroundCache.putIfAbsent((ruleName, labeledOnly), () {
    final target = ruleName == null ? parser : (rules[ruleName] ?? parser);
    final ruleNames = rules.keys.toSet();
    final holder = _InstrumentedTarget(target);
    holder.instrumented = _buildFusedInstrumentedParser(
      target,
      holder: holder,
      ruleNames: ruleNames,
      labeledOnly: labeledOnly,
    );
    return holder;
  });
}

/// Runs all [allLinterRules] (including [LinterType.info]) directly over an
/// existing [Analyzer] without building a duplicate [Analyzer].
List<LinterIssue> _runLinter(Analyzer analyzer) {
  final issues = <LinterIssue>[];
  for (final node in analyzer.parsers) {
    for (final rule in allLinterRules) {
      rule.run(analyzer, node, issues.add);
    }
  }
  return issues;
}

/// A terminal entry in a production's FIRST or FOLLOW set linked back to its
/// owning production rule(s).
@immutable
final class TerminalSetEntry {
  /// Creates a [TerminalSetEntry].
  const new({required this.label, this.rules = const []});

  /// Formatted terminal description (e.g. `'+'`, `digit`, `eof`).
  final String label;

  /// Owning production rule names in encounter order.
  final List<String> rules;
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
    this.firstEntries = const [],
    this.followEntries = const [],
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

  /// Terminal entries in the FIRST set with owning production rule names.
  final List<TerminalSetEntry> firstEntries;

  /// Terminal entries in the FOLLOW set with owning production rule names.
  final List<TerminalSetEntry> followEntries;

  /// Labels/descriptions of parsers in the left-recursion cycle set.
  final List<String> cycleSet;

  /// Lint issues attributable to this rule or its reachable children.
  final List<LinterIssue> lintIssues;
}

/// A single entry recorded by trace instrumentation during playground execution.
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

/// A farthest-failure diagnostic entry recorded on parse failure.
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

  /// Clean (uninstrumented) parse elapsed time in microseconds (or instrumented
  /// elapsed time if [stepLimitExceeded]).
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

  /// Per-rule profiling statistics, sorted by elapsed time.
  final List<ProfileEntry> profileEntries;

  /// Redundant re-parse hotspots, sorted by duplicates.
  final List<BacktrackEntry> backtrackEntries;

  /// Cursor position progression steps.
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
      lintIssues: _runLinter(analyzer),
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
  final issues = _runLinter(analyzer);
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
        if (value.length == 1) {
          return char(value, ignoreCase: ignoreCase);
        }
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
        :final asString,
        :final message,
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
        if (asString) {
          if (inner is Parser<String>) {
            return inner.repeatString(min, effectiveMax, message: message);
          }
          return inner.repeat(min, effectiveMax).flatten(message: message);
        }
        if (mode == RepeatMode.possessive) {
          // Preserve `<String>` so PetitParser's `CharacterRepeater` optimizer
          // fires on `FlattenParser(PossessiveRepeatingParser<String>(...))`.
          if (inner is Parser<String>) {
            return inner.repeat(min, effectiveMax);
          }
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
        if (inner is Parser<String>) {
          return mode == RepeatMode.greedy
              ? inner.repeatGreedy(limitParser, min, effectiveMax)
              : inner.repeatLazy(limitParser, min, effectiveMax);
        }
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
/// backslash escapes such as `\n`, `\r`, `\t`, `\xNN`, `\uNNNN`, `\u{...}`,
/// `\-`, `\^`, `\]`, `\\`) into the raw string argument expected by
/// PetitParser's `pattern(...)`, or returns `null` if the class represents a
/// single literal `'^'` character (which must be matched with `char('^')`
/// because `pattern` interprets a leading `'^'` as negation).
///
/// Throws a [FormatException] if [classBody] is empty, an empty negation
/// (`[^]`), or contains an inverted character range (`start > end`).
String? normalizeCharClassPattern(String classBody) {
  if (classBody.isEmpty) {
    throw const FormatException('Empty character class');
  }
  var index = 0;
  final isNegated = classBody.startsWith('^');
  if (isNegated) {
    index = 1;
    if (index >= classBody.length) {
      throw const FormatException('Empty negated character class');
    }
  }

  int readUnit() {
    final ch = classBody.codeUnitAt(index++);
    if (ch == 0x5C && index < classBody.length) {
      final esc = classBody.codeUnitAt(index++);
      if (esc == 0x75 &&
          index < classBody.length &&
          classBody.codeUnitAt(index) == 0x7B /* { */ ) {
        final close = classBody.indexOf('}', index + 1);
        if (close > index + 1) {
          final hex = classBody.substring(index + 1, close);
          index = close + 1;
          final codePoint = int.parse(hex, radix: 16);
          if (codePoint > 0xFFFF) {
            throw FormatException(
              'Code point U+${codePoint.toRadixString(16).toUpperCase()} '
              'exceeds BMP (0xFFFF) in character class',
            );
          }
          return codePoint;
        }
      }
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

  // Re-encode safely for PetitParser's pattern():
  // - literal '-' goes at the end (or start when paired only with '^'),
  // - ranges starting at '-' (0x2D) split off '-' into `hasDash` so a preceding
  //   character never forms `prev--stop` (parsed as invalid `prev..-`),
  // - literal '^' never goes at index 0 unless negating, and
  // - no backslash escapes remain.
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
  for (final (rawStart, stop) in ranges) {
    var start = rawStart;
    if (start == 0x2D) {
      hasDash = true;
      if (stop == 0x2D) continue;
      start = 0x2E;
      if (start == stop) {
        normalized.writeCharCode(start);
        continue;
      }
    }
    if (!isNegated && normalized.isEmpty && start == 0x5E) {
      if (stop == 0x5E) {
        hasCaret = true;
      } else if (stop == 0x5F) {
        normalized.writeCharCode(0x5F);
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

final class _InstrumentedTarget {
  new(this.cleanParser);

  final Parser<Object?> cleanParser;
  late final Parser<Object?> instrumented;
  _PlaygroundSession? session;
}

final class _ProfileAccumulator {
  new(this.label, this.isRule);

  final String label;
  final bool isRule;
  int count = 0;
  int successCount = 0;
  int failureCount = 0;
  int elapsedMicroseconds = 0;
}

final class _BacktrackAccumulator {
  new(this.label, this.isRule);

  final String label;
  final bool isRule;
  int count = 0;
  final Map<int, int> hitsByPosition = {};
}

final class _PlaygroundSession {
  new({
    required this.inputLength,
    required this.maxSteps,
    required this.collectTrace,
    required this.maxTraceEntries,
    required this.collectProfile,
    required this.collectBacktrack,
    required this.collectProgress,
    required this.maxProgressEntries,
  }) : positionHits = List<int>.filled(inputLength + 1, 0);

  final int inputLength;
  final int maxSteps;
  final bool collectTrace;
  final int maxTraceEntries;
  final bool collectProfile;
  final bool collectBacktrack;
  final bool collectProgress;
  final int maxProgressEntries;

  int steps = 0;
  int traceCount = 0;
  bool traceTruncated = false;
  int progressStep = 0;
  int farthestFailurePos = -1;

  final List<TraceEntry> traceEntries = [];
  final List<_TraceBuilder> rootTraceBuilders = [];
  final List<_TraceBuilder> traceStack = [];
  final Map<Parser, _ProfileAccumulator> profileByParser =
      Map<Parser, _ProfileAccumulator>.identity();
  final Map<Parser, _BacktrackAccumulator> backtrackByParser =
      Map<Parser, _BacktrackAccumulator>.identity();
  final Map<Parser, Set<int>> seenAtPos = Map<Parser, Set<int>>.identity();
  final List<int> positionHits;
  final List<ProgressEntry> progressEntries = [];
  final List<String> diagnoseStack = [];
  final List<DiagnoseEntry> diagnoseEntries = [];

  List<ProfileEntry> buildProfileEntries() {
    if (!collectProfile || profileByParser.isEmpty) return const [];
    final entries = <ProfileEntry>[
      for (final acc in profileByParser.values)
        if (acc.count > 0)
          ProfileEntry(
            label: acc.label,
            isRule: acc.isRule,
            count: acc.count,
            successCount: acc.successCount,
            failureCount: acc.failureCount,
            elapsedMicroseconds: acc.elapsedMicroseconds,
          ),
    ];
    entries.sort((a, b) {
      final byTime = b.elapsedMicroseconds.compareTo(a.elapsedMicroseconds);
      return byTime != 0 ? byTime : b.count.compareTo(a.count);
    });
    return entries;
  }

  List<BacktrackEntry> buildBacktrackEntries() {
    if (!collectBacktrack || backtrackByParser.isEmpty) return const [];
    final entries = <BacktrackEntry>[];
    for (final acc in backtrackByParser.values) {
      final unique = acc.hitsByPosition.length;
      final duplicates = acc.count - unique;
      if (duplicates <= 0) continue;
      var maxHits = 0;
      var worstPos = 0;
      for (final entry in acc.hitsByPosition.entries) {
        if (entry.value > maxHits) {
          maxHits = entry.value;
          worstPos = entry.key;
        }
      }
      entries.add(
        BacktrackEntry(
          label: acc.label,
          isRule: acc.isRule,
          count: acc.count,
          uniquePositions: unique,
          duplicateCount: duplicates,
          maxHits: maxHits,
          worstPosition: worstPos,
        ),
      );
    }
    entries.sort((a, b) {
      final byDup = b.duplicateCount.compareTo(a.duplicateCount);
      return byDup != 0 ? byDup : b.maxHits.compareTo(a.maxHits);
    });
    return entries;
  }
}

/// Builds a single fused instrumentation wrapper around [target] cached on
/// [CompiledGrammar], reading per-run configuration and collectors from
/// `holder.session`.
Parser<Object?> _buildFusedInstrumentedParser(
  Parser<Object?> target, {
  required _InstrumentedTarget holder,
  required Set<String> ruleNames,
  required bool labeledOnly,
}) => transformParser(target, <P>(parser) {
  final isLabeled = parser is LabeledParser<P>;
  final isRule = isLabeled && ruleNames.contains(parser.label);
  final isTracked = labeledOnly ? isRule : parser is! ContinuationParser;
  final label = isLabeled ? parser.label : describeParser(parser);

  return parser.callCC((continuation, context) {
    final s = holder.session;
    if (s == null) return continuation(context);

    if (++s.steps > s.maxSteps) {
      throw const _StepBudgetExceeded();
    }

    if (!isTracked && !isRule) {
      return continuation(context);
    }

    final pos = context.position;
    if (isTracked) {
      if (s.collectProgress || s.collectBacktrack) {
        if (pos >= 0 && pos < s.positionHits.length) {
          final visited = s.seenAtPos.putIfAbsent(parser, () => <int>{});
          if (visited.add(pos)) {
            if (s.positionHits[pos] == 0) {
              s.positionHits[pos] = 1;
            }
          } else {
            s.positionHits[pos] = s.positionHits[pos] == 0
                ? 2
                : s.positionHits[pos] + 1;
          }
        }
        if (s.collectProgress &&
            s.progressEntries.length < s.maxProgressEntries) {
          s.progressEntries.add(
            ProgressEntry(
              step: s.progressStep,
              position: pos,
              label: label,
              isRule: isRule,
            ),
          );
        }
        s.progressStep++;
      }

      if (s.collectBacktrack) {
        final bt = s.backtrackByParser.putIfAbsent(
          parser,
          () => _BacktrackAccumulator(label, isRule),
        );
        bt.count++;
        bt.hitsByPosition[pos] = (bt.hitsByPosition[pos] ?? 0) + 1;
      }
    }

    _TraceBuilder? traceBuilder;
    if (isTracked && s.collectTrace) {
      if (s.traceCount >= s.maxTraceEntries) {
        s.traceTruncated = true;
        traceBuilder = _TraceBuilder.truncated();
        s.traceStack.add(traceBuilder);
      } else {
        s.traceCount++;
        traceBuilder = _TraceBuilder(
          label: label,
          isRule: isRule,
          level: s.traceStack.length,
          start: pos,
        );
        if (s.traceStack.isEmpty) {
          s.rootTraceBuilders.add(traceBuilder);
        } else {
          final parent = s.traceStack.last;
          if (!parent.isTruncated) {
            parent.children.add(traceBuilder);
          }
        }
        s.traceStack.add(traceBuilder);
      }
    }

    if (isRule) {
      s.diagnoseStack.add(label);
    }

    Stopwatch? profSw;
    _ProfileAccumulator? profAcc;
    if (isTracked && s.collectProfile) {
      profAcc = s.profileByParser.putIfAbsent(
        parser,
        () => _ProfileAccumulator(label, isRule),
      );
      profAcc.count++;
      profSw = Stopwatch()..start();
    }

    Result<P>? result;
    try {
      result = continuation(context);
      return result;
    } finally {
      if (profSw != null && profAcc != null) {
        profSw.stop();
        profAcc.elapsedMicroseconds += profSw.elapsedMicroseconds;
        if (result is Success) {
          profAcc.successCount++;
        } else {
          profAcc.failureCount++;
        }
      }

      if (isRule) {
        if (result is Failure) {
          final failPos = result.position;
          if (failPos > s.farthestFailurePos) {
            s.farthestFailurePos = failPos;
            s.diagnoseEntries.clear();
          }
          if (failPos == s.farthestFailurePos &&
              s.diagnoseEntries.length < 32) {
            final loc = result.location;
            s.diagnoseEntries.add(
              DiagnoseEntry(
                position: failPos,
                line: loc.line,
                column: loc.column,
                message: result.message,
                stack: List<String>.of(s.diagnoseStack),
              ),
            );
          }
        }
        if (s.diagnoseStack.isNotEmpty) {
          s.diagnoseStack.removeLast();
        }
      }

      if (traceBuilder != null) {
        if (s.traceStack.isNotEmpty) {
          s.traceStack.removeLast();
        }
        if (!traceBuilder.isTruncated) {
          if (result != null) {
            traceBuilder
              ..stop = result.position
              ..succeeded = result is Success
              ..message = result is Failure ? result.message : null
              ..valuePreview = result is Success
                  ? _previewValue(result.value)
                  : null;
          } else {
            traceBuilder
              ..stop = pos
              ..succeeded = false
              ..message = 'aborted (step limit exceeded)';
          }
          s.traceEntries.add(
            TraceEntry(
              label: traceBuilder.label,
              isRule: traceBuilder.isRule,
              level: traceBuilder.level,
              start: traceBuilder.start,
              stop: traceBuilder.stop,
              succeeded: traceBuilder.succeeded,
              message: traceBuilder.message,
              valuePreview: traceBuilder.valuePreview,
            ),
          );
        }
      }
    }
  });
});

/// Runs [compiled] (or a single named rule [ruleName]) against [input] with
/// static lint gating, a dynamic activation step budget, and single-pass fused
/// trace, diagnose, profile, backtrack, and progress collection.
///
/// The instrumented parser graph is cached per `(ruleName, labeledOnlyTrace)`
/// on [compiled], and clean (uninstrumented) parse timing is measured
/// separately when execution completes within [maxSteps].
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

  final cached = compiled._getOrBuildInstrumented(ruleName, labeledOnlyTrace);
  final session = _PlaygroundSession(
    inputLength: input.length,
    maxSteps: maxSteps,
    collectTrace: collectTrace,
    maxTraceEntries: maxTraceEntries,
    collectProfile: collectProfile,
    collectBacktrack: collectBacktrack,
    collectProgress: collectProgress,
    maxProgressEntries: maxProgressEntries,
  );

  final fallbackSw = Stopwatch()..start();
  Result<Object?>? result;
  var stepLimitExceeded = false;
  cached.session = session;
  try {
    result = cached.instrumented.parse(input);
  } on _StepBudgetExceeded {
    stepLimitExceeded = true;
  } finally {
    cached.session = null;
    fallbackSw.stop();
  }

  final traceTree = [for (final b in session.rootTraceBuilders) b.build()];
  final profileEntries = session.buildProfileEntries();
  final backtrackEntries = session.buildBacktrackEntries();

  if (stepLimitExceeded) {
    return PlaygroundResult(
      succeeded: false,
      stepLimitExceeded: true,
      elapsedMicroseconds: fallbackSw.elapsedMicroseconds,
      steps: session.steps,
      failureMessage:
          'Execution aborted after exceeding $maxSteps parser steps '
          '(possible exponential backtracking or runaway recursion).',
      failurePosition: 0,
      failureLocation: (line: 1, column: 1),
      traceEntries: session.traceEntries,
      traceTree: traceTree,
      traceTruncated: session.traceTruncated,
      diagnoseEntries: session.diagnoseEntries,
      profileEntries: profileEntries,
      backtrackEntries: backtrackEntries,
      progressEntries: session.progressEntries,
      positionHits: session.positionHits,
    );
  }

  // Time clean (uninstrumented) parse now that we know it terminates safely.
  final cleanSw = Stopwatch()..start();
  cached.cleanParser.parse(input);
  cleanSw.stop();

  final finalResult = result!;
  if (finalResult is Success<Object?>) {
    return PlaygroundResult(
      succeeded: true,
      elapsedMicroseconds: cleanSw.elapsedMicroseconds,
      steps: session.steps,
      value: finalResult.value,
      matchedPosition: finalResult.position,
      traceEntries: session.traceEntries,
      traceTree: traceTree,
      traceTruncated: session.traceTruncated,
      profileEntries: profileEntries,
      backtrackEntries: backtrackEntries,
      progressEntries: session.progressEntries,
      positionHits: session.positionHits,
    );
  }

  final failureResult = finalResult as Failure;
  return PlaygroundResult(
    succeeded: false,
    elapsedMicroseconds: cleanSw.elapsedMicroseconds,
    steps: session.steps,
    failureMessage: failureResult.message,
    failurePosition: failureResult.position,
    failureLocation: failureResult.location,
    traceEntries: session.traceEntries,
    traceTree: traceTree,
    traceTruncated: session.traceTruncated,
    diagnoseEntries: session.diagnoseEntries,
    profileEntries: profileEntries,
    backtrackEntries: backtrackEntries,
    progressEntries: session.progressEntries,
    positionHits: session.positionHits,
  );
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
  if (parser is WorkbenchPickParser) return '.pick(${parser.index})';
  if (parser is WorkbenchPermuteParser) {
    return '.permute(${parser.indexes.join(', ')})';
  }
  if (parser is ActionMarkerParser) return '.${parser.kind.name}';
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

List<TerminalSetEntry> _collectTerminalSetEntries(
  Iterable<Parser> parsers,
  String? Function(Parser) ownerOf,
) {
  final order = <String>[];
  final rulesByLabel = <String, List<String>>{};
  for (final parser in parsers) {
    if (parser == Analyzer.sentinel) continue;
    final label = describeParser(parser);
    final rules = rulesByLabel.putIfAbsent(label, () {
      order.add(label);
      return <String>[];
    });
    final owner = ownerOf(parser);
    if (owner != null && !rules.contains(owner)) {
      rules.add(owner);
    }
  }
  return [
    for (final label in order)
      TerminalSetEntry(
        label: label,
        rules: List<String>.unmodifiable(rulesByLabel[label]!),
      ),
  ];
}

/// A source span within a PEG grammar with 0-based line/column and line snippet.
@immutable
final class PegSourceLocation {
  /// Creates a [PegSourceLocation].
  const new({
    required this.start,
    required this.end,
    required this.line,
    required this.column,
    required this.snippet,
  });

  /// Inclusive UTF-16 start offset in the full source string.
  final int start;

  /// Exclusive UTF-16 end offset in the full source string.
  final int end;

  /// Zero-based line number of [start].
  final int line;

  /// Zero-based column offset of [start] within its line.
  final int column;

  /// Trimmed source text of the line containing [start].
  final String snippet;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PegSourceLocation &&
          start == other.start &&
          end == other.end &&
          line == other.line &&
          column == other.column &&
          snippet == other.snippet;

  @override
  int get hashCode => Object.hash(start, end, line, column, snippet);

  @override
  String toString() =>
      'PegSourceLocation(line: $line, column: $column, '
      'range: $start..$end, snippet: "$snippet")';
}

PegSourceLocation _sourceLocationAt(
  String source,
  int start,
  int end,
  int line,
) {
  final lineStart = start <= 0 ? 0 : source.lastIndexOf('\n', start - 1) + 1;
  final rawLineEnd = source.indexOf('\n', start);
  var lineEnd = rawLineEnd < 0 ? source.length : rawLineEnd;
  if (lineEnd > lineStart && source.codeUnitAt(lineEnd - 1) == 0x0D /* \r */ ) {
    lineEnd--;
  }
  return PegSourceLocation(
    start: start,
    end: end,
    line: line,
    column: start - lineStart,
    snippet: source.substring(lineStart, lineEnd).trim(),
  );
}

/// Finds all references to [targetRule] inside [enclosingRule]'s body in PEG
/// [source], returning each match's exact offset, line/column, and line snippet.
List<PegSourceLocation> findRuleReferencesInRule(
  String source,
  String enclosingRule,
  String targetRule, {
  List<PegRuleDefinition>? definitions,
}) {
  final defs = definitions ?? scanPegRuleDefinitions(source);
  final idx = defs.indexWhere((d) => d.name == enclosingRule);
  if (idx < 0) return const [];
  final def = defs[idx];
  final endOffset = idx + 1 < defs.length
      ? defs[idx + 1].offset
      : source.length;
  final slice = source.substring(def.offset, endOffset);
  final tokens = lexPeg(slice);

  final matches = <PegSourceLocation>[];
  var seenAssign = false;
  for (final tok in tokens) {
    if (tok.kind == PegTokenKind.assign) {
      seenAssign = true;
      continue;
    }
    if (!seenAssign) continue;
    if ((tok.kind == PegTokenKind.ref || tok.kind == PegTokenKind.builtin) &&
        tok.text(slice) == targetRule) {
      matches.add(
        _sourceLocationAt(
          source,
          def.offset + tok.start,
          def.offset + tok.end,
          def.line + tok.line,
        ),
      );
    }
  }
  return matches;
}

/// Finds all tokens inside [ruleName]'s body in PEG [source] that compile to
/// [terminalLabel] (as formatted by [describeParser]), falling back to `.end`
/// or `.trim` modifiers when no direct terminal token matched.
List<PegSourceLocation> findTerminalTokensInRule(
  String source,
  String ruleName,
  String terminalLabel, {
  List<PegRuleDefinition>? definitions,
}) {
  final defs = definitions ?? scanPegRuleDefinitions(source);
  final idx = defs.indexWhere((d) => d.name == ruleName);
  if (idx < 0) return const [];
  final def = defs[idx];
  final endOffset = idx + 1 < defs.length
      ? defs[idx + 1].offset
      : source.length;
  final slice = source.substring(def.offset, endOffset);
  final tokens = lexPeg(slice);

  var seenAssign = false;
  final matches = <PegSourceLocation>[];
  final fallbacks = <PegSourceLocation>[];
  for (final tok in tokens) {
    if (tok.kind == PegTokenKind.assign) {
      seenAssign = true;
      continue;
    }
    if (!seenAssign) continue;
    final tokText = tok.text(slice);
    var matched = false;
    switch (tok.kind) {
      case PegTokenKind.string:
        final decoded = _decodePegStringToken(tokText);
        if (decoded != null) {
          final (value, ignoreCase) = decoded;
          if (value.isNotEmpty) {
            final label = describeParser(
              value.length == 1
                  ? char(value, ignoreCase: ignoreCase)
                  : string(value, ignoreCase: ignoreCase),
            );
            matched = label == terminalLabel;
          }
        }
      case PegTokenKind.charClass:
        if (tokText.length >= 2 &&
            tokText.startsWith('[') &&
            tokText.endsWith(']')) {
          try {
            final label = describeParser(
              patternParser(tokText.substring(1, tokText.length - 1)),
            );
            matched = label == terminalLabel;
          } on FormatException {
            matched = tokText == terminalLabel;
          }
        }
      case PegTokenKind.builtin:
        matched = _builtinTerminalLabel(tokText) == terminalLabel;
      case PegTokenKind.dotMember:
        if ((terminalLabel == 'eof' && tokText == 'end') ||
            (terminalLabel == 'whitespace' && tokText == 'trim')) {
          fallbacks.add(
            _sourceLocationAt(
              source,
              def.offset + tok.start,
              def.offset + tok.end,
              def.line + tok.line,
            ),
          );
        }
      default:
        break;
    }
    if (matched) {
      matches.add(
        _sourceLocationAt(
          source,
          def.offset + tok.start,
          def.offset + tok.end,
          def.line + tok.line,
        ),
      );
    }
  }
  return matches.isNotEmpty ? matches : fallbacks;
}

/// Finds the first token inside [ruleName]'s body in PEG [source] that
/// compiles to [terminalLabel] (as formatted by [describeParser]), returning
/// its character span and zero-based line number, or `null` if not found.
({int start, int end, int line})? findTerminalTokenInRule(
  String source,
  String ruleName,
  String terminalLabel, {
  List<PegRuleDefinition>? definitions,
}) {
  final matches = findTerminalTokensInRule(
    source,
    ruleName,
    terminalLabel,
    definitions: definitions,
  );
  if (matches.isEmpty) return null;
  final first = matches.first;
  return (start: first.start, end: first.end, line: first.line);
}

String _builtinTerminalLabel(String builtinName) => switch (builtinName) {
  'any' => 'input',
  'word' => 'letter or digit',
  'uppercase' => 'uppercase letter',
  'lowercase' => 'lowercase letter',
  _ => builtinName,
};

(String, bool)? _decodePegStringToken(String raw) {
  final ignoreCase = raw.endsWith('i') && raw.length >= 3;
  final core = ignoreCase ? raw.substring(0, raw.length - 1) : raw;
  if (core.length < 2) return null;
  final quote = core.codeUnitAt(0);
  if ((quote != 0x27 && quote != 0x22) ||
      core.codeUnitAt(core.length - 1) != quote) {
    return null;
  }
  final out = StringBuffer();
  var i = 1;
  final limit = core.length - 1;
  while (i < limit) {
    final c = core.codeUnitAt(i++);
    if (c != 0x5C /* \ */ || i >= limit) {
      out.writeCharCode(c);
      continue;
    }
    final esc = core[i++];
    switch (esc) {
      case 'n':
        out.write('\n');
      case 'r':
        out.write('\r');
      case 't':
        out.write('\t');
      case 'f':
        out.write('\f');
      case 'b':
        out.write('\b');
      case 'v':
        out.write('\v');
      case '0':
        out.writeCharCode(0);
      case 'x' when i + 2 <= limit:
        final code = int.tryParse(core.substring(i, i + 2), radix: 16);
        if (code != null) {
          out.writeCharCode(code);
          i += 2;
        } else {
          out.write('x');
        }
      case 'u' when i < limit && core[i] == '{':
        final close = core.indexOf('}', i + 1);
        if (close > i + 1 && close <= limit) {
          final code = int.tryParse(core.substring(i + 1, close), radix: 16);
          if (code != null) {
            out.writeCharCode(code);
            i = close + 1;
            break;
          }
        }
        out.write('u');
      case 'u' when i + 4 <= limit:
        final code = int.tryParse(core.substring(i, i + 4), radix: 16);
        if (code != null) {
          out.writeCharCode(code);
          i += 4;
        } else {
          out.write('u');
        }
      default:
        out.write(esc);
    }
  }
  return (out.toString(), ignoreCase);
}

String _previewValue(Object? value) {
  final text = value.toString().replaceAll('\n', r'\n').replaceAll('\r', r'\r');
  if (text.length <= 60) return text;
  return '${text.substring(0, 57)}...';
}
