part of 'compiler.dart';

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
  int activeDepth = 0;
  int outerStartUs = 0;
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
  }) : positionHits = (collectProgress || collectBacktrack)
           ? List<int>.filled(inputLength + 1, 0)
           : const <int>[];

  final int inputLength;
  final int maxSteps;
  final bool collectTrace;
  final int maxTraceEntries;
  final bool collectProfile;
  final bool collectBacktrack;
  final bool collectProgress;
  final int maxProgressEntries;

  final Stopwatch stopwatch = Stopwatch();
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

  void recordFailure(Failure failure) {
    final failPos = failure.position;
    if (failPos > farthestFailurePos) {
      farthestFailurePos = failPos;
      diagnoseEntries.clear();
    }
    if (failPos == farthestFailurePos && diagnoseEntries.length < 32) {
      final loc = failure.location;
      diagnoseEntries.add(
        DiagnoseEntry(
          position: failPos,
          line: loc.line,
          column: loc.column,
          message: failure.message,
          stack: List<String>.of(diagnoseStack),
        ),
      );
    }
  }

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
  final isLeaf = parser.children.isEmpty;
  final label = isLabeled ? parser.label : describeParser(parser);

  return parser.callCC((continuation, context) {
    final s = holder.session;
    if (s == null) return continuation(context);

    if (++s.steps > s.maxSteps) {
      throw const _StepBudgetExceeded();
    }

    if (!isTracked && !isRule) {
      if (isLeaf) {
        final leafResult = continuation(context);
        if (leafResult is Failure) {
          s.recordFailure(leafResult);
        }
        return leafResult;
      }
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

    _ProfileAccumulator? profAcc;
    if (isTracked && s.collectProfile) {
      profAcc = s.profileByParser.putIfAbsent(
        parser,
        () => _ProfileAccumulator(label, isRule),
      );
      profAcc.count++;
      if (profAcc.activeDepth == 0) {
        profAcc.outerStartUs = s.stopwatch.elapsedMicroseconds;
      }
      profAcc.activeDepth++;
    }

    Result<P>? result;
    try {
      result = continuation(context);
      return result;
    } finally {
      if (profAcc != null) {
        profAcc.activeDepth--;
        if (profAcc.activeDepth == 0) {
          profAcc.elapsedMicroseconds +=
              s.stopwatch.elapsedMicroseconds - profAcc.outerStartUs;
        }
        if (result is Success) {
          profAcc.successCount++;
        } else {
          profAcc.failureCount++;
        }
      }

      if (isRule) {
        if (result is Failure) {
          s.recordFailure(result);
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

/// Runs [compiled] against [input] (optionally starting at [ruleName] or
/// executing [customParser], e.g. an optimized parser graph) with static lint
/// gating, a dynamic activation step budget, and single-pass fused trace,
/// diagnose, profile, backtrack, and progress collection.
///
/// The instrumented parser graph is cached per `(ruleName, labeledOnlyTrace)`
/// on [compiled] (and via an [Expando] for [customParser]), and clean
/// (uninstrumented) parse timing is measured separately when execution
/// completes within [maxSteps].
PlaygroundResult runPlayground(
  CompiledGrammar compiled,
  String input, {
  String? ruleName,
  Parser<Object?>? customParser,
  int maxSteps = 100000,
  bool collectTrace = true,
  bool labeledOnlyTrace = true,
  int maxTraceEntries = 3000,
  bool collectProfile = true,
  bool collectBacktrack = true,
  bool collectProgress = true,
  int maxProgressEntries = 5000,
  bool measureCleanTime = true,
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

  final cached = customParser != null
      ? compiled._getOrBuildCustomInstrumented(customParser, labeledOnlyTrace)
      : compiled._getOrBuildInstrumented(ruleName, labeledOnlyTrace);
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

  session.stopwatch.start();
  Result<Object?>? result;
  var stepLimitExceeded = false;
  cached.session = session;
  try {
    result = cached.instrumented.parse(input);
  } on _StepBudgetExceeded {
    stepLimitExceeded = true;
  } finally {
    cached.session = null;
    session.stopwatch.stop();
  }

  final traceTree = [for (final b in session.rootTraceBuilders) b.build()];
  final profileEntries = session.buildProfileEntries();
  final backtrackEntries = session.buildBacktrackEntries();

  if (stepLimitExceeded) {
    return PlaygroundResult(
      succeeded: false,
      stepLimitExceeded: true,
      elapsedMicroseconds: session.stopwatch.elapsedMicroseconds,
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
  int elapsedMicroseconds;
  if (measureCleanTime) {
    final cleanSw = Stopwatch()..start();
    cached.cleanParser.parse(input);
    cleanSw.stop();
    elapsedMicroseconds = cleanSw.elapsedMicroseconds;
  } else {
    elapsedMicroseconds = session.stopwatch.elapsedMicroseconds;
  }

  final finalResult = result!;
  if (finalResult is Success<Object?>) {
    return PlaygroundResult(
      succeeded: true,
      elapsedMicroseconds: elapsedMicroseconds,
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
    elapsedMicroseconds: elapsedMicroseconds,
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
    children: [for (final child in children) child.build()],
  );
}

String _previewValue(Object? value) {
  final text = value.toString().replaceAll('\n', r'\n').replaceAll('\r', r'\r');
  if (text.length <= 60) return text;
  return '${text.substring(0, 57)}...';
}
