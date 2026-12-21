import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'escaping.dart';

/// A hierarchical node in a collapsible parse trace tree.
@immutable
final class TraceNode {
  /// Creates a [TraceNode].
  const new({
    required this.label,
    required this.isRule,
    required this.level,
    required this.start,
    required this.stop,
    required this.succeeded,
    this.message,
    this.valuePreview,
    this.children = const [],
  });

  /// Rule label or parser description.
  final String label;

  /// Whether this node corresponds to a labeled production rule.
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

  /// Nested child activations invoked while evaluating this node.
  final List<TraceNode> children;
}

/// Per-parser profiling statistics collected during playground execution.
@immutable
final class ProfileEntry {
  /// Creates a [ProfileEntry].
  const new({
    required this.label,
    required this.isRule,
    required this.count,
    required this.successCount,
    required this.failureCount,
    required this.elapsedMicroseconds,
  });

  /// Rule label or parser description.
  final String label;

  /// Whether this entry corresponds to a labeled production rule.
  final bool isRule;

  /// Total number of parser activations.
  final int count;

  /// Number of successful activations.
  final int successCount;

  /// Number of failed activations.
  final int failureCount;

  /// Total elapsed time in microseconds (inclusive of children).
  final int elapsedMicroseconds;
}

/// Per-parser redundant re-parsing hotspot collected during playground execution.
@immutable
final class BacktrackEntry {
  /// Creates a [BacktrackEntry].
  const new({
    required this.label,
    required this.isRule,
    required this.count,
    required this.uniquePositions,
    required this.duplicateCount,
    required this.maxHits,
    required this.worstPosition,
  });

  /// Rule label or parser description.
  final String label;

  /// Whether this entry corresponds to a labeled production rule.
  final bool isRule;

  /// Total activations of this parser.
  final int count;

  /// Distinct input positions visited by this parser.
  final int uniquePositions;

  /// Redundant activations at previously visited positions.
  final int duplicateCount;

  /// Highest activation count at any single input position.
  final int maxHits;

  /// Input offset with the highest activation count.
  final int worstPosition;
}

/// A single activation step recorded during playground execution.
@immutable
final class ProgressEntry {
  /// Creates a [ProgressEntry].
  const new({
    required this.step,
    required this.position,
    required this.label,
    required this.isRule,
  });

  /// Zero-based activation sequence number.
  final int step;

  /// Zero-based character offset in the input buffer.
  final int position;

  /// Rule label or parser description.
  final String label;

  /// Whether this activation corresponds to a labeled production rule.
  final bool isRule;
}

const _progressSvgStyles = '''
.pg-chart-svg { font-family: "JetBrains Mono", ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 11px; }
.pg-grid { stroke: #e2e8f0; stroke-width: 1; }
.pg-axis { stroke: #94a3b8; stroke-width: 1.2; }
.pg-axis-label { fill: #64748b; font-size: 10px; }
.pg-peak-line { stroke: #0e5f8e; stroke-width: 1; stroke-dasharray: 4 3; opacity: 0.7; }
.pg-seg-fwd { fill: none; stroke: #0e5f8e; stroke-width: 2; stroke-linecap: round; }
.pg-seg-back { fill: none; stroke: #d9534f; stroke-width: 2.2; stroke-linecap: round; }
.pg-dot { fill: #0e5f8e; stroke: #ffffff; stroke-width: 1; cursor: pointer; }
.pg-dot-back { fill: #d9534f; }
.pg-dot:hover { r: 5; }
''';

/// Renders an interactive SVG chart plotting cursor position over activation
/// steps from [ProgressEntry] data.
///
/// Forward segments are drawn in blue and backtracking drops in crimson so
/// stalls, peaks, and exponential backtracking are immediately visible.
String renderProgressChartSvg(
  List<ProgressEntry> entries, {
  required int inputLength,
  double width = 640,
  double height = 220,
}) {
  if (entries.isEmpty) {
    return '<svg class="pg-chart-svg" xmlns="http://www.w3.org/2000/svg" '
        'viewBox="0 0 ${_fmt(width)} 64" width="${_fmt(width)}" height="64">'
        '<style>$_progressSvgStyles</style>'
        '<text x="16" y="36" fill="#64748b">No progress events captured</text>'
        '</svg>';
  }

  final sampled = _downsampleProgress(entries, maxPoints: 360);
  const padLeft = 46.0;
  const padRight = 18.0;
  const padTop = 22.0;
  const padBottom = 30.0;
  final plotW = math.max(80.0, width - padLeft - padRight);
  final plotH = math.max(60.0, height - padTop - padBottom);

  var maxStep = entries.last.step;
  if (maxStep <= 0) maxStep = 1;
  var peakPos = 0;
  for (final e in entries) {
    if (e.position > peakPos) peakPos = e.position;
  }
  final maxPos = math.max(1, math.max(inputLength, peakPos));

  double xOf(int step) => padLeft + (step / maxStep) * plotW;
  double yOf(int pos) => padTop + plotH - (pos / maxPos) * plotH;

  final out = StringBuffer()
    ..writeln(
      '<svg class="pg-chart-svg" xmlns="http://www.w3.org/2000/svg" '
      'viewBox="0 0 ${_fmt(width)} ${_fmt(height)}" '
      'width="${_fmt(width)}" height="${_fmt(height)}">',
    )
    ..writeln('<style>$_progressSvgStyles</style>');

  // Horizontal grid lines (4 ticks)
  for (var i = 0; i <= 4; i++) {
    final pos = (maxPos * i / 4).round();
    final y = yOf(pos);
    out
      ..writeln(
        '<line class="pg-grid" x1="${_fmt(padLeft)}" y1="${_fmt(y)}" '
        'x2="${_fmt(padLeft + plotW)}" y2="${_fmt(y)}"/>',
      )
      ..writeln(
        '<text class="pg-axis-label" x="${_fmt(padLeft - 6)}" y="${_fmt(y + 3.5)}" '
        'text-anchor="end">$pos</text>',
      );
  }

  // Axes
  out
    ..writeln(
      '<line class="pg-axis" x1="${_fmt(padLeft)}" y1="${_fmt(padTop)}" '
      'x2="${_fmt(padLeft)}" y2="${_fmt(padTop + plotH)}"/>',
    )
    ..writeln(
      '<line class="pg-axis" x1="${_fmt(padLeft)}" y1="${_fmt(padTop + plotH)}" '
      'x2="${_fmt(padLeft + plotW)}" y2="${_fmt(padTop + plotH)}"/>',
    )
    ..writeln(
      '<text class="pg-axis-label" x="${_fmt(padLeft)}" y="${_fmt(height - 8)}">'
      'step 0</text>',
    )
    ..writeln(
      '<text class="pg-axis-label" x="${_fmt(padLeft + plotW / 2)}" '
      'y="${_fmt(height - 8)}" text-anchor="middle">'
      'activations (${entries.length})</text>',
    )
    ..writeln(
      '<text class="pg-axis-label" x="${_fmt(padLeft + plotW)}" '
      'y="${_fmt(height - 8)}" text-anchor="end">step $maxStep</text>',
    );

  // Peak position marker
  final peakY = yOf(peakPos);
  out
    ..writeln(
      '<line class="pg-peak-line" x1="${_fmt(padLeft)}" y1="${_fmt(peakY)}" '
      'x2="${_fmt(padLeft + plotW)}" y2="${_fmt(peakY)}"/>',
    )
    ..writeln(
      '<text class="pg-axis-label" x="${_fmt(padLeft + plotW)}" '
      'y="${_fmt(math.max(12.0, peakY - 4))}" text-anchor="end">'
      'peak pos $peakPos/$inputLength</text>',
    );

  // Segments: blue for forward/flat, crimson for backtrack drops
  for (var i = 1; i < sampled.length; i++) {
    final prev = sampled[i - 1];
    final curr = sampled[i];
    final isBack = curr.position < prev.position;
    final cls = isBack ? 'pg-seg-back' : 'pg-seg-fwd';
    out.writeln(
      '<line class="$cls" x1="${_fmt(xOf(prev.step))}" y1="${_fmt(yOf(prev.position))}" '
      'x2="${_fmt(xOf(curr.step))}" y2="${_fmt(yOf(curr.position))}"/>',
    );
  }

  // Interactive clickable markers
  final dotStep = sampled.length > 120 ? (sampled.length / 120).ceil() : 1;
  for (var i = 0; i < sampled.length; i++) {
    final curr = sampled[i];
    final isBack = i > 0 && curr.position < sampled[i - 1].position;
    final isPeak = curr.position == peakPos;
    if (i != 0 &&
        i != sampled.length - 1 &&
        !isBack &&
        !isPeak &&
        i % dotStep != 0) {
      continue;
    }
    final cls = isBack ? 'pg-dot pg-dot-back' : 'pg-dot';
    final ruleAttr = curr.isRule
        ? ' data-rule="${escapeHtmlAttr(curr.label)}"'
        : '';
    out.writeln(
      '<circle class="$cls" cx="${_fmt(xOf(curr.step))}" '
      'cy="${_fmt(yOf(curr.position))}" r="3.2" '
      'data-step="${curr.step}" data-pos="${curr.position}"$ruleAttr>'
      '<title>step ${curr.step}: pos ${curr.position} — ${escapeHtmlAttr(curr.label)}</title>'
      '</circle>',
    );
  }

  out.writeln('</svg>');
  return out.toString();
}

List<ProgressEntry> _downsampleProgress(
  List<ProgressEntry> entries, {
  required int maxPoints,
}) {
  if (entries.length <= maxPoints) return entries;
  final result = <ProgressEntry>[entries.first];
  final bucketSize = (entries.length - 2) / (maxPoints - 2);
  for (var i = 1; i < maxPoints - 1; i++) {
    final start = (1 + (i - 1) * bucketSize).floor();
    final end = math.min(entries.length - 1, (1 + i * bucketSize).floor());
    if (start >= end) continue;
    // Keep the point with largest movement (peak or backtrack trough) in bucket.
    var best = entries[start];
    final prevPos = result.last.position;
    var bestDelta = (best.position - prevPos).abs();
    for (var j = start + 1; j < end; j++) {
      final delta = (entries[j].position - prevPos).abs();
      if (delta > bestDelta) {
        best = entries[j];
        bestDelta = delta;
      }
    }
    result.add(best);
  }
  result.add(entries.last);
  return result;
}

/// Renders 1:1 character-preserving HTML overlaying backtracking heat levels
/// (`wb-heat-1` through `wb-heat-5`) onto [input] from per-offset [positionHits].
///
/// Contiguous runs sharing the same heat bucket are merged into a single
/// `<span>` element to keep DOM size small while preserving exact character
/// alignment with a transparent `<textarea>` overlay.
String renderBacktrackHeatmapHtml(String input, List<int> positionHits) {
  if (input.isEmpty) return '';
  var maxHits = 1;
  for (var i = 0; i < input.length && i < positionHits.length; i++) {
    if (positionHits[i] > maxHits) maxHits = positionHits[i];
  }
  if (maxHits <= 1) {
    return escapeHtmlText(input);
  }

  int bucketOf(int idx) {
    final hits = idx < positionHits.length ? positionHits[idx] : 0;
    if (hits <= 1) return 0;
    final ratio = (hits - 1) / (maxHits - 1);
    return (ratio * 4).round().clamp(0, 4) + 1;
  }

  final out = StringBuffer();
  var runStart = 0;
  var runBucket = bucketOf(0);
  for (var i = 1; i <= input.length; i++) {
    final nextBucket = i < input.length ? bucketOf(i) : -1;
    if (nextBucket != runBucket) {
      final segment = escapeHtmlText(input.substring(runStart, i));
      if (runBucket == 0) {
        out.write(segment);
      } else {
        out
          ..write('<span class="wb-heat wb-heat-')
          ..write(runBucket)
          ..write('">')
          ..write(segment)
          ..write('</span>');
      }
      runStart = i;
      runBucket = nextBucket;
    }
  }
  return out.toString();
}

String _fmt(double v) => v.toStringAsFixed(1);
