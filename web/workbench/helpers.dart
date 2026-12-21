import 'dart:math' as math;

/// A saved positive or negative Playground test case attached to a grammar.
final class GrammarTestCase {
  /// Creates a [GrammarTestCase].
  const new({
    required this.name,
    required this.input,
    this.shouldPass = true,
    this.ruleName,
  });

  /// Short human-readable label for this test case.
  final String name;

  /// Sample input string to parse.
  final String input;

  /// Whether parsing [input] is expected to succeed (`true`) or fail (`false`).
  final bool shouldPass;

  /// Optional production rule name overriding the grammar start rule.
  final String? ruleName;

  /// Serializes this test case to a JSON-compatible map.
  Map<String, Object?> toJson() => {
    'name': name,
    'input': input,
    if (!shouldPass) 'shouldPass': false,
    if (ruleName != null && ruleName!.isNotEmpty) 'ruleName': ruleName,
  };

  /// Deserializes a [GrammarTestCase] from a JSON map.
  factory fromJson(Map<String, Object?> json) {
    final rawName = json['name'];
    final rawInput = json['input'];
    final rawShouldPass = json['shouldPass'];
    final rawRule = json['ruleName'];
    return GrammarTestCase(
      name: rawName is String && rawName.trim().isNotEmpty
          ? rawName.trim()
          : 'Test',
      input: rawInput is String ? rawInput : '',
      shouldPass: rawShouldPass is bool ? rawShouldPass : true,
      ruleName: rawRule is String && rawRule.trim().isNotEmpty
          ? rawRule.trim()
          : null,
    );
  }

  /// Returns a copy with updated fields.
  GrammarTestCase copyWith({
    String? name,
    String? input,
    bool? shouldPass,
    String? ruleName,
  }) => GrammarTestCase(
    name: name ?? this.name,
    input: input ?? this.input,
    shouldPass: shouldPass ?? this.shouldPass,
    ruleName: ruleName ?? this.ruleName,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GrammarTestCase &&
          name == other.name &&
          input == other.input &&
          shouldPass == other.shouldPass &&
          ruleName == other.ruleName;

  @override
  int get hashCode => Object.hash(name, input, shouldPass, ruleName);
}

/// Parses a JSON array of [GrammarTestCase] maps, skipping malformed entries.
List<GrammarTestCase> parseTestCasesJson(Object? raw) {
  if (raw is! List) return const [];
  final out = <GrammarTestCase>[];
  for (final item in raw) {
    if (item is Map) {
      final typed = <String, Object?>{
        for (final entry in item.entries)
          if (entry.key is String) entry.key as String: entry.value,
      };
      out.add(GrammarTestCase.fromJson(typed));
    }
  }
  return out;
}

final _pegHeaderPattern = RegExp(
  r'^\s*(?:grammar\s+(?:[A-Za-z_][A-Za-z0-9_-]*\s*)?\(|grammar\s+[A-Za-z_][A-Za-z0-9_-]*\s*(?:$|//|/\*)|header\s*\{|member\s*\{)',
  multiLine: true,
);
final _dartMixinPattern = RegExp(r'\bmixin\s+\w+\s+on\b');
final _antlrHeaderPattern = RegExp(
  r'^\s*(?:lexer\s+|parser\s+)?grammar\s+\w+\s*;',
  multiLine: true,
);
final _abnfNumValPattern = RegExp(r'%[xdbXB][0-9A-Fa-f]+');
final _abnfCommentPattern = RegExp(r'^\s*;', multiLine: true);
final _antlrRulePattern = RegExp(
  r'^\s*(?:fragment\s+)?[a-zA-Z_]\w*\s*:',
  multiLine: true,
);

/// Auto-detects the input grammar format (`'json'`, `'peg'`, `'dart'`,
/// `'antlr'`, or `'abnf'`).
///
/// Recognizes PEG files containing Dart `header { ... }` / `member { ... }`
/// blocks or `grammar Name(lang)` headers before checking raw Dart patterns.
String detectImportFormat(String source) {
  final trimmed = source.trimLeft();
  if (trimmed.startsWith('{') && trimmed.contains('"rules"')) {
    return 'json';
  }
  if (_pegHeaderPattern.hasMatch(source)) {
    return 'peg';
  }
  if (source.contains('extends GrammarDefinition') ||
      _dartMixinPattern.hasMatch(source) ||
      source.contains('Parser<') ||
      source.contains('ExpressionBuilder') ||
      source.contains('ref0(')) {
    return 'dart';
  }
  if (_antlrHeaderPattern.hasMatch(source)) {
    return 'antlr';
  }
  if (source.contains('=/') ||
      _abnfNumValPattern.hasMatch(source) ||
      _abnfCommentPattern.hasMatch(source)) {
    return 'abnf';
  }
  if (_antlrRulePattern.hasMatch(source) && source.contains(';')) {
    return 'antlr';
  }
  return 'peg';
}

/// Generates a unique duplicate name based on [baseName] that does not collide
/// with any name in [existingNames].
///
/// For example, `'Calc'` yields `'Calc Copy'`, then `'Calc Copy 2'`, `'Calc Copy 3'`.
String generateUniqueCopyName(String baseName, Set<String> existingNames) {
  final trimmed = baseName.trim().isEmpty ? 'Untitled' : baseName.trim();
  final root = trimmed.replaceFirst(RegExp(r'\s+Copy(?:\s+\d+)?$'), '');
  final base = root.isEmpty ? trimmed : root;
  final first = '$base Copy';
  if (!existingNames.contains(first)) return first;
  var n = 2;
  while (existingNames.contains('$base Copy $n')) {
    n++;
  }
  return '$base Copy $n';
}

/// Sanitizes a grammar display name into a portable, safe download file stem.
String sanitizeDownloadFilename(String raw) {
  final cleaned = raw
      .trim()
      .replaceAll(RegExp(r'[/\\:*?"<>|]+'), '_')
      .replaceAll(RegExp(r'\s+'), '_')
      .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^[._-]+|[._-]+$'), '');
  return cleaned.isEmpty ? 'grammar' : cleaned;
}

/// Parses an example deep-link ID from URL query (`?example=<id>`) or hash
/// (`#example=<id>`), returning a trimmed lowercase ID or `null`.
String? parseExampleDeepLink({required String search, required String hash}) {
  final normalizedSearch = search.startsWith('?')
      ? search.substring(1)
      : search;
  if (normalizedSearch.isNotEmpty) {
    try {
      final params = Uri.splitQueryString(normalizedSearch);
      final raw = params['example']?.trim().toLowerCase();
      if (raw != null && raw.isNotEmpty) return raw;
    } on FormatException {
      // Fall through to hash check.
    }
  }
  final normalizedHash = hash.startsWith('#') ? hash.substring(1) : hash;
  if (normalizedHash.startsWith('example=')) {
    try {
      final raw = Uri.decodeQueryComponent(
        normalizedHash.substring('example='.length),
      ).trim().toLowerCase();
      if (raw.isNotEmpty) return raw;
    } on ArgumentError {
      return null;
    }
  }
  return null;
}

/// Returns a human-readable warning when a generated share URL exceeds [limit]
/// bytes/characters, or `null` if it fits safely.
String? shareUrlWarningMessage(int urlLength, {int limit = 8192}) {
  if (urlLength <= limit) return null;
  final kb = (urlLength / 1024).toStringAsFixed(1);
  return 'Warning: this share URL is $kb KB ($urlLength characters), which '
      'may exceed length limits in some browsers, messaging apps, or servers. '
      'Consider exporting a .peg or .json file instead.';
}

/// Computes an updated editor buffer and selection for a `Tab` or `Shift+Tab`
/// indent/outdent operation.
({String text, int selectionStart, int selectionEnd}) computeTabIndentEdit(
  String text,
  int selectionStart,
  int selectionEnd, {
  required bool outdent,
  int spaces = 2,
}) {
  final start = selectionStart.clamp(0, text.length);
  final end = selectionEnd.clamp(start, text.length);
  final indent = ' ' * spaces;

  if (!outdent && start == end) {
    return (
      text: '${text.substring(0, start)}$indent${text.substring(end)}',
      selectionStart: start + spaces,
      selectionEnd: start + spaces,
    );
  }

  final lineStart = start == 0 ? 0 : text.lastIndexOf('\n', start - 1) + 1;
  // If selection ends exactly at the beginning of a line (and is non-empty),
  // don't indent/outdent that trailing untouched line.
  final effectiveEnd = end > start && text.codeUnitAt(end - 1) == 0x0A
      ? end - 1
      : end;
  final nextNewline = text.indexOf('\n', effectiveEnd);
  final blockEnd = nextNewline < 0 ? text.length : nextNewline;
  final lines = text.substring(lineStart, blockEnd).split('\n');

  var nextStart = start;
  var nextEnd = end;
  var cursor = lineStart;
  final updatedLines = <String>[];

  for (final line in lines) {
    if (outdent) {
      var removed = 0;
      while (removed < spaces && removed < line.length) {
        final code = line.codeUnitAt(removed);
        if (code == 0x20 /* space */ ) {
          removed++;
        } else if (code == 0x09 /* tab */ ) {
          removed = removed == 0 ? 1 : removed;
          break;
        } else {
          break;
        }
      }
      updatedLines.add(line.substring(removed));
      if (removed > 0) {
        if (start > cursor) {
          nextStart -= math.min(removed, start - cursor);
        }
        if (end > cursor) {
          nextEnd -= math.min(removed, end - cursor);
        }
      }
    } else {
      updatedLines.add('$indent$line');
      if (cursor < start) {
        nextStart += spaces;
      } else if (cursor == start && start != end) {
        nextStart += spaces;
      }
      if (cursor <= end) {
        nextEnd += spaces;
      }
    }
    cursor += line.length + 1;
  }

  final replaced = updatedLines.join('\n');
  final updatedText =
      '${text.substring(0, lineStart)}$replaced${text.substring(blockEnd)}';
  return (
    text: updatedText,
    selectionStart: nextStart.clamp(0, updatedText.length),
    selectionEnd: nextEnd.clamp(
      nextStart.clamp(0, updatedText.length),
      updatedText.length,
    ),
  );
}

/// Computes an updated editor buffer and caret offset for an `Enter` keypress
/// preserving the current line's leading indentation.
({String text, int caret}) computeEnterIndentEdit(
  String text,
  int selectionStart,
  int selectionEnd,
) {
  final start = selectionStart.clamp(0, text.length);
  final end = selectionEnd.clamp(start, text.length);
  final lineStart = start == 0 ? 0 : text.lastIndexOf('\n', start - 1) + 1;
  var indentEnd = lineStart;
  while (indentEnd < start) {
    final c = text.codeUnitAt(indentEnd);
    if (c == 0x20 || c == 0x09) {
      indentEnd++;
    } else {
      break;
    }
  }
  final indent = text.substring(lineStart, indentEnd);
  final insert = '\n$indent';
  final updated = '${text.substring(0, start)}$insert${text.substring(end)}';
  return (text: updated, caret: start + insert.length);
}

/// A coalesced span in the Playground Backtrack heatmap strip.
typedef BacktrackHeatRun = ({
  int start,
  int stop,
  int maxHits,
  int heatLevel,
  String preview,
});

int _heatLevelFor(int hits, int maxPosHits, int denom) {
  if (hits <= 1 || maxPosHits <= 1) return 0;
  return (((hits - 1) / denom) * 4).round().clamp(0, 4) + 1;
}

String _symbolizeHeatChar(String ch) => switch (ch) {
  '\n' => '↵',
  '\r' => '␍',
  '\t' => '⇥',
  ' ' => '·',
  final c => c,
};

String _buildRunPreview(String slice) {
  final buf = StringBuffer();
  final limit = math.min(slice.length, 6);
  for (var i = 0; i < limit; i++) {
    buf.write(_symbolizeHeatChar(slice[i]));
  }
  if (slice.length > 6) buf.write('…');
  return buf.toString();
}

/// Coalesces per-character backtrack hit counts into at most [maxRuns] spans so
/// large inputs never produce thousands of DOM buttons.
List<BacktrackHeatRun> coalesceBacktrackRuns(
  String input,
  List<int> positionHits,
  int maxPosHits, {
  int maxRuns = 256,
}) {
  if (input.isEmpty || positionHits.isEmpty || maxRuns <= 0) {
    return const [];
  }
  final denom = math.max(1, maxPosHits - 1);
  final runs = <BacktrackHeatRun>[];

  var runStart = 0;
  var runLevel = _heatLevelFor(positionHits[0], maxPosHits, denom);
  var runMaxHits = positionHits[0];

  for (var i = 1; i < input.length; i++) {
    final hits = i < positionHits.length ? positionHits[i] : 0;
    final level = _heatLevelFor(hits, maxPosHits, denom);
    if (level == runLevel) {
      if (hits > runMaxHits) runMaxHits = hits;
      continue;
    }
    runs.add((
      start: runStart,
      stop: i,
      maxHits: runMaxHits,
      heatLevel: runLevel,
      preview: _buildRunPreview(input.substring(runStart, i)),
    ));
    runStart = i;
    runLevel = level;
    runMaxHits = hits;
  }
  runs.add((
    start: runStart,
    stop: input.length,
    maxHits: runMaxHits,
    heatLevel: runLevel,
    preview: _buildRunPreview(input.substring(runStart)),
  ));

  if (runs.length <= maxRuns) return runs;

  final chunkSize = (input.length / maxRuns).ceil();
  final bucketed = <BacktrackHeatRun>[];
  for (var start = 0; start < input.length; start += chunkSize) {
    final stop = math.min(start + chunkSize, input.length);
    var peakHits = 0;
    for (var i = start; i < stop; i++) {
      final hits = i < positionHits.length ? positionHits[i] : 0;
      if (hits > peakHits) peakHits = hits;
    }
    bucketed.add((
      start: start,
      stop: stop,
      maxHits: peakHits,
      heatLevel: _heatLevelFor(peakHits, maxPosHits, denom),
      preview: _buildRunPreview(input.substring(start, stop)),
    ));
  }
  return bucketed;
}

/// Returns the 1-based `(line, column)` position of [offset] in [text].
({int line, int column}) lineColumnAt(String text, int offset) {
  final clamped = offset.clamp(0, text.length);
  var line = 1;
  var column = 1;
  for (var i = 0; i < clamped; i++) {
    if (text.codeUnitAt(i) == 0x0A) {
      line++;
      column = 1;
    } else {
      column++;
    }
  }
  return (line: line, column: column);
}

/// Finds all non-overlapping occurrences of [query] in [text].
List<({int start, int end})> findTextMatches(
  String text,
  String query, {
  bool caseSensitive = false,
}) {
  if (query.isEmpty) return const [];
  final haystack = caseSensitive ? text : text.toLowerCase();
  final needle = caseSensitive ? query : query.toLowerCase();
  final matches = <({int start, int end})>[];
  var from = 0;
  while (from <= haystack.length - needle.length) {
    final idx = haystack.indexOf(needle, from);
    if (idx < 0) break;
    matches.add((start: idx, end: idx + needle.length));
    from = idx + needle.length;
  }
  return matches;
}

/// Toggles `// ` line comments on every line intersecting
/// `[selectionStart, selectionEnd]` and returns the updated buffer and
/// selection range.
({String text, int selectionStart, int selectionEnd})
computeToggleLineCommentEdit(
  String text,
  int selectionStart,
  int selectionEnd,
) {
  final start = selectionStart.clamp(0, text.length);
  final end = selectionEnd.clamp(start, text.length);
  final lineStart = start == 0 ? 0 : text.lastIndexOf('\n', start - 1) + 1;
  final effectiveEnd = end > start && text.codeUnitAt(end - 1) == 0x0A
      ? end - 1
      : end;
  final nextNewline = text.indexOf('\n', effectiveEnd);
  final blockEnd = nextNewline < 0 ? text.length : nextNewline;
  final lines = text.substring(lineStart, blockEnd).split('\n');

  var hasNonBlank = false;
  var allCommented = true;
  int? minIndent;
  for (final line in lines) {
    final trimmedLeft = line.trimLeft();
    if (trimmedLeft.isEmpty) continue;
    hasNonBlank = true;
    final indent = line.length - trimmedLeft.length;
    if (minIndent == null || indent < minIndent) {
      minIndent = indent;
    }
    if (!trimmedLeft.startsWith('//')) {
      allCommented = false;
    }
  }

  final uncomment = hasNonBlank && allCommented;
  final insertAt = minIndent ?? 0;
  var nextStart = start;
  var nextEnd = end;
  var cursor = lineStart;
  final updated = <String>[];

  for (final line in lines) {
    if (uncomment) {
      final trimmedLeft = line.trimLeft();
      if (trimmedLeft.startsWith('//')) {
        final indent = line.length - trimmedLeft.length;
        final removeLen = trimmedLeft.startsWith('// ') ? 3 : 2;
        updated.add(
          '${line.substring(0, indent)}${line.substring(indent + removeLen)}',
        );
        final removeStart = cursor + indent;
        if (start > removeStart) {
          nextStart -= math.min(removeLen, start - removeStart);
        }
        if (end > removeStart) {
          nextEnd -= math.min(removeLen, end - removeStart);
        }
      } else {
        updated.add(line);
      }
    } else if (hasNonBlank && line.trim().isEmpty) {
      updated.add(line);
    } else {
      final at = math.min(insertAt, line.length);
      updated.add('${line.substring(0, at)}// ${line.substring(at)}');
      final insertPos = cursor + at;
      if (start >= insertPos) nextStart += 3;
      if (end >= insertPos) nextEnd += 3;
    }
    cursor += line.length + 1;
  }

  final replaced = updated.join('\n');
  final updatedText =
      '${text.substring(0, lineStart)}$replaced${text.substring(blockEnd)}';
  return (
    text: updatedText,
    selectionStart: nextStart.clamp(0, updatedText.length),
    selectionEnd: nextEnd.clamp(
      nextStart.clamp(0, updatedText.length),
      updatedText.length,
    ),
  );
}
