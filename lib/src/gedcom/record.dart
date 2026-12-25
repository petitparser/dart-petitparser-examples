import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import 'line.dart';

/// Severity level of a [GedcomDiagnostic].
enum GedcomDiagnosticSeverity {
  /// Non-fatal structural or referential warning (e.g. dangling pointer,
  /// skipped level, missing `TRLR`).
  warning,

  /// Structural or semantic error (e.g. duplicate xref, ancestor cycle).
  error,
}

/// A structural or semantic diagnostic reported while parsing or validating a
/// GEDCOM document.
///
/// Equality and [hashCode] compare only [severity] and [message], ignoring
/// [start], [stop], and [record].
@immutable
final class GedcomDiagnostic {
  /// Creates a [GedcomDiagnostic].
  const new({
    required this.severity,
    required this.message,
    this.start,
    this.stop,
    this.record,
  });

  /// The severity of this diagnostic.
  final GedcomDiagnosticSeverity severity;

  /// Human-readable description of the issue.
  final String message;

  /// Optional start offset in the source text.
  final int? start;

  /// Optional stop offset in the source text.
  final int? stop;

  /// Optional [GedcomRecord] associated with this diagnostic.
  final GedcomRecord? record;

  @override
  String toString() => '${severity.name}: $message';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GedcomDiagnostic &&
          other.severity == severity &&
          other.message == message;

  @override
  int get hashCode => Object.hash(severity, message);
}

/// A lossless hierarchical GEDCOM node corresponding to a GEDCOM line and its
/// nested sub-records.
///
/// Any unknown or custom extension tag (such as `_UID`, `_MARNM`, or vendor
/// metadata) is preserved in [children] so documents can be edited and
/// serialized back via [toGedcom] without data loss.
///
/// Source offsets ([start], [lineStop], and [stop]) are tracked when parsed
/// from text and excluded from equality and [hashCode].
final class GedcomRecord {
  /// Creates a [GedcomRecord].
  new({
    required this.tag,
    this.xref,
    this.value,
    this.pointer,
    List<GedcomRecord>? children,
    this.start,
    this.lineStop,
    int? stop,
  }) : children = children != null ? List<GedcomRecord>.of(children) : [],
       // ignore: prefer_initializing_formals
       _stop = stop;

  /// Assembles a flat list of [GedcomLine]s into top-level [GedcomRecord]
  /// trees, collecting non-fatal structural warnings into [diagnostics].
  static List<GedcomRecord> fromLines(
    List<GedcomLine> lines, {
    List<GedcomDiagnostic>? diagnostics,
  }) {
    final roots = <GedcomRecord>[];
    final stack = <({GedcomRecord record, int level})>[];

    void closeStackWhile(
      bool Function(({GedcomRecord record, int level})) test,
    ) {
      while (stack.isNotEmpty && test(stack.last)) {
        final popped = stack.removeLast().record;
        if (stack.isNotEmpty) {
          final parent = stack.last.record;
          final poppedStop = popped.stop;
          final parentStop = parent.stop;
          if (poppedStop != null &&
              (parentStop == null || poppedStop > parentStop)) {
            parent._stop = poppedStop;
          }
        }
      }
    }

    for (final line in lines) {
      final record = GedcomRecord(
        tag: line.tag,
        xref: line.xref,
        value: line.value,
        pointer: line.pointer,
        start: line.start,
        lineStop: line.stop,
        stop: line.stop,
      );

      if (line.level == 0) {
        closeStackWhile((_) => true);
        roots.add(record);
        stack.add((record: record, level: 0));
      } else {
        closeStackWhile((entry) => entry.level >= line.level);
        if (stack.isEmpty) {
          diagnostics?.add(
            GedcomDiagnostic(
              severity: GedcomDiagnosticSeverity.warning,
              message:
                  'Line "${line.tag}" has level ${line.level} without a level 0 parent.',
              start: line.start,
              stop: line.stop,
              record: record,
            ),
          );
          roots.add(record);
          stack.add((record: record, level: line.level));
        } else {
          final parentLevel = stack.last.level;
          if (line.level > parentLevel + 1) {
            diagnostics?.add(
              GedcomDiagnostic(
                severity: GedcomDiagnosticSeverity.warning,
                message:
                    'Unexpected level jump from $parentLevel to ${line.level} at "${line.tag}".',
                start: line.start,
                stop: line.stop,
                record: record,
              ),
            );
          }
          stack.last.record.children.add(record);
          stack.add((record: record, level: line.level));
        }
      }
    }

    closeStackWhile((_) => true);
    return roots;
  }

  /// The GEDCOM tag (e.g. `'INDI'`, `'NAME'`, `'BIRT'`, `'_UID'`).
  String tag;

  /// Optional cross-reference identifier without `@` (e.g. `'I1'`).
  String? xref;

  /// Optional unescaped scalar text value on this record's header line.
  String? value;

  /// Optional pointer target identifier without `@` (e.g. `'F1'`).
  String? pointer;

  /// Mutable list of nested child records.
  final List<GedcomRecord> children;

  /// Optional start offset of this record's header line in the source text
  /// (excluded from equality).
  final int? start;

  /// Optional exclusive stop offset of this record's header line in the source
  /// text (excluded from equality).
  final int? lineStop;

  /// Optional exclusive stop offset of this entire record including all nested
  /// descendants in the source text (excluded from equality).
  int? get stop => _stop;
  int? _stop;

  /// Whether this record's payload is a cross-reference pointer.
  bool get isPointer => pointer != null;

  /// Resolves the full text of this record, combining [value] with any `CONC`
  /// (direct concatenation) and `CONT` (newline continuation) child records.
  String? get text {
    final hasContinuations = children.any((c) {
      final upper = c.tag.toUpperCase();
      return upper == 'CONT' || upper == 'CONC';
    });
    if (!hasContinuations) return value;

    final buffer = StringBuffer();
    if (value != null) {
      buffer.write(value);
    }
    for (final child in children) {
      final upper = child.tag.toUpperCase();
      if (upper == 'CONC') {
        if (child.value != null) buffer.write(child.value);
      } else if (upper == 'CONT') {
        buffer.write('\n');
        if (child.value != null) buffer.write(child.value);
      }
    }
    return buffer.toString();
  }

  /// Sets the text of this record, splitting newlines into `CONT` children and
  /// long lines (over 200 characters) into `CONC` children.
  set text(String? newText) {
    children.removeWhere((c) {
      final upper = c.tag.toUpperCase();
      return upper == 'CONT' || upper == 'CONC';
    });
    if (newText == null) {
      value = null;
      return;
    }
    pointer = null;
    final lines = newText
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n');
    final continuations = <GedcomRecord>[];

    for (var i = 0; i < lines.length; i++) {
      final chunks = _splitLongLine(lines[i], 200);
      for (var j = 0; j < chunks.length; j++) {
        if (i == 0 && j == 0) {
          value = (chunks[j].isEmpty && lines.length > 1) ? null : chunks[j];
        } else if (j == 0) {
          continuations.add(
            GedcomRecord(
              tag: 'CONT',
              value: chunks[j].isEmpty ? null : chunks[j],
            ),
          );
        } else {
          continuations.add(GedcomRecord(tag: 'CONC', value: chunks[j]));
        }
      }
    }
    children.insertAll(0, continuations);
  }

  /// Returns the first direct child matching [tag] (case-insensitive), or
  /// `null` if none exists.
  GedcomRecord? firstChild(String tag) {
    final upper = tag.toUpperCase();
    for (final child in children) {
      if (child.tag.toUpperCase() == upper) return child;
    }
    return null;
  }

  /// Returns all direct children matching [tag] (case-insensitive).
  Iterable<GedcomRecord> childrenWithTag(String tag) {
    final upper = tag.toUpperCase();
    return children.where((c) => c.tag.toUpperCase() == upper);
  }

  /// Returns the resolved [text] of the first child matching [tag], or `null`.
  String? childText(String tag) => firstChild(tag)?.text;

  /// Returns the [pointer] of the first child matching [tag], or `null`.
  String? childPointer(String tag) => firstChild(tag)?.pointer;

  /// Returns all pointer target IDs from direct children matching [tag].
  List<String> childPointers(String tag) => [
    for (final child in childrenWithTag(tag)) ?child.pointer,
  ];

  /// Returns the first child matching [tag], creating and appending one if it
  /// does not exist.
  GedcomRecord ensureChild(String tag) {
    final existing = firstChild(tag);
    if (existing != null) return existing;
    final created = GedcomRecord(tag: tag);
    children.add(created);
    return created;
  }

  /// Sets or clears the text of the first child matching [tag].
  ///
  /// When [newValue] is `null` or empty, all children with [tag] are removed.
  void setChildText(String tag, String? newValue) {
    if (newValue == null || newValue.isEmpty) {
      removeChildren(tag);
      return;
    }
    ensureChild(tag).text = newValue;
  }

  /// Sets or clears the pointer of the first child matching [tag].
  ///
  /// When [targetId] is `null` or empty, all children with [tag] are removed.
  void setChildPointer(String tag, String? targetId) {
    if (targetId == null || targetId.isEmpty) {
      removeChildren(tag);
      return;
    }
    final child = ensureChild(tag);
    child.value = null;
    child.pointer = GedcomLine.normalizeXref(targetId);
  }

  /// Removes all direct children matching [tag] (case-insensitive).
  void removeChildren(String tag) {
    final upper = tag.toUpperCase();
    children.removeWhere((c) => c.tag.toUpperCase() == upper);
  }

  /// Whether this record's tracked source span contains [offset] (inclusive on
  /// both [start] and [stop]).
  bool containsOffset(int offset) {
    final s = start;
    final e = stop;
    return s != null && e != null && offset >= s && offset <= e;
  }

  /// Returns the deepest descendant (or this record) whose tracked source span
  /// contains [offset], or `null` if [offset] is outside this record.
  GedcomRecord? recordAtOffset(int offset) {
    if (!containsOffset(offset)) return null;
    for (final child in children) {
      final match = child.recordAtOffset(offset);
      if (match != null) return match;
    }
    return this;
  }

  /// Creates a deep copy of this record and its descendants (without source
  /// offsets).
  GedcomRecord clone() => GedcomRecord(
    tag: tag,
    xref: xref,
    value: value,
    pointer: pointer,
    children: [for (final child in children) child.clone()],
  );

  /// Serializes this record and its descendants to GEDCOM text starting at
  /// [level].
  String toGedcom({int level = 0, String lineEnding = '\n'}) {
    final buffer = StringBuffer();
    _writeGedcom(buffer, level, lineEnding);
    return buffer.toString();
  }

  void _writeGedcom(StringBuffer buffer, int level, String lineEnding) {
    buffer.write(
      GedcomLine(
        level: level,
        xref: xref,
        tag: tag,
        value: value,
        pointer: pointer,
      ).toGedcom(),
    );
    for (final child in children) {
      buffer.write(lineEnding);
      child._writeGedcom(buffer, level + 1, lineEnding);
    }
  }

  @override
  String toString() => toGedcom();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GedcomRecord &&
          other.tag == tag &&
          other.xref == xref &&
          other.value == value &&
          other.pointer == pointer &&
          const ListEquality<GedcomRecord>().equals(other.children, children);

  @override
  int get hashCode => Object.hash(
    tag,
    xref,
    value,
    pointer,
    const ListEquality<GedcomRecord>().hash(children),
  );

  static List<String> _splitLongLine(String line, int maxLength) {
    if (line.length <= maxLength) return [line];
    final result = <String>[];
    var offset = 0;
    while (offset < line.length) {
      final end = offset + maxLength;
      if (end >= line.length) {
        result.add(line.substring(offset));
        break;
      }
      // Prefer splitting before a non-space character so CONC boundaries are
      // clean and avoid trailing-space loss in some readers.
      var splitAt = end;
      final spaceIdx = line.lastIndexOf(' ', end);
      if (spaceIdx > offset + maxLength ~/ 2) {
        splitAt = spaceIdx;
      }
      // Avoid splitting a UTF-16 surrogate pair across CONC lines.
      if (splitAt > offset + 1 &&
          splitAt < line.length &&
          _isLowSurrogate(line.codeUnitAt(splitAt))) {
        splitAt--;
      }
      result.add(line.substring(offset, splitAt));
      offset = splitAt;
    }
    return result;
  }

  static bool _isLowSurrogate(int codeUnit) =>
      codeUnit >= 0xDC00 && codeUnit <= 0xDFFF;
}
