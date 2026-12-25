import 'package:meta/meta.dart';

import 'document.dart';
import 'record.dart';

/// A pointer token span (e.g. `@I1@` or `@F2@`) located inside GEDCOM source
/// text, useful for editor click navigation.
@immutable
final class GedcomPointerSpan {
  /// Creates a [GedcomPointerSpan].
  const new({
    required this.start,
    required this.stop,
    required this.targetId,
    required this.isDefinition,
    required this.record,
  });

  /// Inclusive start offset of the `@ID@` token in the source text.
  final int start;

  /// Exclusive stop offset of the `@ID@` token in the source text.
  final int stop;

  /// Referenced cross-reference ID without `@` (e.g. `'I1'`).
  final String targetId;

  /// Whether this token is a record definition (`0 @I1@ INDI`) rather than a
  /// pointer reference (`1 HUSB @I1@`).
  final bool isDefinition;

  /// The [GedcomRecord] containing this token.
  final GedcomRecord record;

  /// Whether [offset] falls within `[start, stop]`.
  bool containsOffset(int offset) => offset >= start && offset <= stop;
}

/// Top-level record tags highlighted distinctly in GEDCOM source.
const Set<String> _recordTags = {
  'HEAD',
  'TRLR',
  'INDI',
  'FAM',
  'SOUR',
  'REPO',
  'NOTE',
  'OBJE',
  'SUBM',
  'SUBN',
};

/// AST-driven syntax highlighter and navigation indexer for GEDCOM source text.
///
/// Uses tracked `start`/`lineStop`/`stop` offsets on [GedcomRecord] nodes to
/// emit syntax-highlighted HTML spans without regular expressions, and also
/// extracts clickable `@XREF@` pointer spans for click navigation in text
/// editors.
///
/// Emitted span classes are `hl-level-0`, `hl-level`, `hl-xref`,
/// `hl-tag-record`, `hl-tag-custom`, `hl-tag`, `hl-pointer`, `hl-date`,
/// `hl-value`, `hl-surname`, and `hl-active-record`, with `data-xref`
/// attributes on cross-reference and pointer spans.
final class GedcomHighlighter {
  /// Creates a [GedcomHighlighter].
  const new();

  /// Highlights [source] using the parsed [document] AST, optionally marking an
  /// active record span (`activeStart..activeStop`) with `hl-active-record`.
  String highlight(
    GedcomDocument document,
    String source, {
    int? activeStart,
    int? activeStop,
  }) {
    if (source.isEmpty) return '';

    final lineRecords = <({GedcomRecord record, int start})>[];
    void collect(GedcomRecord record) {
      if (record.start case final start?) {
        lineRecords.add((record: record, start: start));
      }
      for (final child in record.children) {
        collect(child);
      }
    }

    for (final record in document.records) {
      collect(record);
    }
    lineRecords.sort((a, b) => a.start.compareTo(b.start));

    final buffer = StringBuffer();
    var cursor = 0;

    for (final (:record, :start) in lineRecords) {
      final lineStop = _effectiveLineStop(record, source, start);
      if (start < cursor || start >= source.length || lineStop <= start) {
        continue;
      }

      if (start > cursor) {
        _writePlainSegment(
          buffer,
          source,
          cursor,
          start,
          activeStart,
          activeStop,
        );
      }

      final isActive =
          activeStart != null &&
          activeStop != null &&
          start >= activeStart &&
          lineStop <= activeStop;

      if (isActive) {
        buffer.write('<span class="hl-active-record">');
      }
      _highlightLine(buffer, source, record, start, lineStop);
      if (isActive) {
        buffer.write('</span>');
      }
      cursor = lineStop;
    }

    if (cursor < source.length) {
      _writePlainSegment(
        buffer,
        source,
        cursor,
        source.length,
        activeStart,
        activeStop,
      );
    }

    return buffer.toString();
  }

  /// Extracts all `@ID@` xref definition and pointer reference spans from
  /// [document] and [source].
  List<GedcomPointerSpan> pointerSpans(GedcomDocument document, String source) {
    final result = <GedcomPointerSpan>[];

    void visit(GedcomRecord record) {
      if (record.start case final start?
          when start >= 0 && start < source.length) {
        final lineStop = _effectiveLineStop(record, source, start);
        final tokens = _tokenizeLine(source, start, lineStop, record);
        if ((tokens.xref, record.xref) case (
          (final xrefStart, final xrefStop),
          final xref?,
        )) {
          result.add(
            GedcomPointerSpan(
              start: xrefStart,
              stop: xrefStop,
              targetId: xref,
              isDefinition: true,
              record: record,
            ),
          );
        }
        if ((tokens.pointer, record.pointer) case (
          (final pointerStart, final pointerStop),
          final pointer?,
        )) {
          result.add(
            GedcomPointerSpan(
              start: pointerStart,
              stop: pointerStop,
              targetId: pointer,
              isDefinition: false,
              record: record,
            ),
          );
        }
      }
      for (final child in record.children) {
        visit(child);
      }
    }

    for (final record in document.records) {
      visit(record);
    }
    return result;
  }

  /// Finds the pointer or xref span at [offset], or `null` if [offset] does not
  /// lie on an `@ID@` token.
  GedcomPointerSpan? pointerAtOffset(
    GedcomDocument document,
    String source,
    int offset,
  ) {
    for (final span in pointerSpans(document, source)) {
      if (span.containsOffset(offset)) return span;
    }
    return null;
  }

  static int _effectiveLineStop(GedcomRecord record, String source, int start) {
    final stop = record.lineStop ?? record.stop;
    if (stop != null && stop <= source.length) return stop;
    final nl = source.indexOf('\n', start);
    return nl == -1 ? source.length : nl;
  }

  static void _writePlainSegment(
    StringBuffer buffer,
    String source,
    int start,
    int stop,
    int? activeStart,
    int? activeStop,
  ) {
    if (activeStart != null &&
        activeStop != null &&
        start >= activeStart &&
        stop <= activeStop) {
      buffer.write(
        '<span class="hl-active-record">${_escape(source.substring(start, stop))}</span>',
      );
    } else {
      buffer.write(_escape(source.substring(start, stop)));
    }
  }

  static void _highlightLine(
    StringBuffer buffer,
    String source,
    GedcomRecord record,
    int start,
    int stop,
  ) {
    final tokens = _tokenizeLine(source, start, stop, record);
    var pos = start;

    void writeUntil(int target) {
      if (target > pos) {
        buffer.write(_escape(source.substring(pos, target)));
        pos = target;
      }
    }

    void writeSpan(int s, int e, String cssClass, {String? dataXref}) {
      writeUntil(s);
      if (e > pos) {
        final attr = dataXref != null
            ? ' data-xref="${_escape(dataXref)}"'
            : '';
        buffer.write(
          '<span class="$cssClass"$attr>${_escape(source.substring(pos, e))}</span>',
        );
        pos = e;
      }
    }

    if (tokens.level case (final levelStart, final levelStop)) {
      final levelText = source.substring(levelStart, levelStop);
      final css = levelText == '0' ? 'hl-level-0' : 'hl-level';
      writeSpan(levelStart, levelStop, css);
    }

    if (tokens.xref case (final xrefStart, final xrefStop)) {
      writeSpan(xrefStart, xrefStop, 'hl-xref', dataXref: record.xref);
    }

    if (tokens.tag case (final tagStart, final tagStop)) {
      final upper = record.tag.toUpperCase();
      final css = upper.startsWith('_')
          ? 'hl-tag-custom'
          : _recordTags.contains(upper)
          ? 'hl-tag-record'
          : 'hl-tag';
      writeSpan(tagStart, tagStop, css);
    }

    if (tokens.pointer case (final pointerStart, final pointerStop)) {
      writeSpan(
        pointerStart,
        pointerStop,
        'hl-pointer',
        dataXref: record.pointer,
      );
    } else if (tokens.value case (final vStart, final vStop)) {
      final upper = record.tag.toUpperCase();
      if (upper == 'NAME') {
        _writeHighlightedName(buffer, source, pos, vStart, vStop);
        pos = vStop;
      } else if (upper == 'DATE') {
        writeSpan(vStart, vStop, 'hl-date');
      } else {
        writeSpan(vStart, vStop, 'hl-value');
      }
    }

    writeUntil(stop);
  }

  static void _writeHighlightedName(
    StringBuffer buffer,
    String source,
    int currentPos,
    int start,
    int stop,
  ) {
    if (start > currentPos) {
      buffer.write(_escape(source.substring(currentPos, start)));
    }
    final firstSlash = source.indexOf('/', start);
    if (firstSlash == -1 || firstSlash >= stop) {
      buffer.write(
        '<span class="hl-value">${_escape(source.substring(start, stop))}</span>',
      );
      return;
    }
    final secondSlash = source.indexOf('/', firstSlash + 1);
    final surnameEnd = (secondSlash != -1 && secondSlash < stop)
        ? secondSlash + 1
        : stop;

    if (firstSlash > start) {
      buffer.write(
        '<span class="hl-value">${_escape(source.substring(start, firstSlash))}</span>',
      );
    }
    buffer.write(
      '<span class="hl-surname">${_escape(source.substring(firstSlash, surnameEnd))}</span>',
    );
    if (surnameEnd < stop) {
      buffer.write(
        '<span class="hl-value">${_escape(source.substring(surnameEnd, stop))}</span>',
      );
    }
  }

  static ({
    (int, int)? level,
    (int, int)? xref,
    (int, int)? tag,
    (int, int)? pointer,
    (int, int)? value,
  })
  _tokenizeLine(String source, int start, int stop, GedcomRecord record) {
    var i = start;

    while (i < stop && _isHSpace(source.codeUnitAt(i))) {
      i++;
    }

    // 1. Level digits
    final levelStart = i;
    while (i < stop && _isDigit(source.codeUnitAt(i))) {
      i++;
    }
    final level = i > levelStart ? (levelStart, i) : null;

    while (i < stop && _isHSpace(source.codeUnitAt(i))) {
      i++;
    }

    // 2. Optional xref
    (int, int)? xref;
    if (record.xref != null && i < stop && source.codeUnitAt(i) == 0x40) {
      final xrefStart = i;
      final close = source.indexOf('@', xrefStart + 1);
      if (close != -1 && close < stop) {
        xref = (xrefStart, close + 1);
        i = close + 1;
        while (i < stop && _isHSpace(source.codeUnitAt(i))) {
          i++;
        }
      }
    }

    // 3. Tag
    final tagStart = i;
    while (i < stop && !_isHSpace(source.codeUnitAt(i))) {
      i++;
    }
    final tag = i > tagStart ? (tagStart, i) : null;

    // 4. Optional payload after single space/tab delimiter
    (int, int)? pointer;
    (int, int)? value;
    if (i < stop && _isHSpace(source.codeUnitAt(i))) {
      i++; // single delimiter
      if (record.pointer != null) {
        if (i < stop && source.codeUnitAt(i) == 0x40) {
          final close = source.indexOf('@', i + 1);
          if (close != -1 && close < stop) {
            pointer = (i, close + 1);
          }
        }
      } else if (i < stop) {
        value = (i, stop);
      }
    }

    return (level: level, xref: xref, tag: tag, pointer: pointer, value: value);
  }

  static bool _isHSpace(int codeUnit) => codeUnit == 0x20 || codeUnit == 0x09;

  static bool _isDigit(int codeUnit) => codeUnit >= 0x30 && codeUnit <= 0x39;

  static String _escape(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
}
