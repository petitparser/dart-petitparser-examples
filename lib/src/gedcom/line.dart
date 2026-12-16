import 'package:meta/meta.dart';

/// A single parsed line of a GEDCOM file.
///
/// Each line follows the GEDCOM syntax:
/// `level [xref_id] tag [value_or_pointer]`.
///
/// Source offsets ([start] and [stop]) are tracked when parsed from text and
/// excluded from equality and [hashCode].
@immutable
final class GedcomLine {
  /// Creates a [GedcomLine] with the given [level], [tag], and optional [xref],
  /// [value], [pointer], and source offsets ([start], [stop]).
  const new({
    required this.level,
    required this.tag,
    this.xref,
    this.value,
    this.pointer,
    this.start,
    this.stop,
  });

  /// The nesting level of this line (`0` for top-level records).
  final int level;

  /// The optional cross-reference identifier (without surrounding `@`), e.g.
  /// `'I1'` for `@I1@`.
  final String? xref;

  /// The GEDCOM tag (e.g. `'INDI'`, `'NAME'`, `'BIRT'`, or custom `'_UID'`).
  final String tag;

  /// The unescaped text value of this line, if present and not a pointer.
  final String? value;

  /// The target cross-reference identifier (without surrounding `@`), if this
  /// line's payload is a pointer reference such as `@F1@`.
  final String? pointer;

  /// The start character offset of this line in the source text, if tracked.
  final int? start;

  /// The exclusive stop character offset of this line in the source text, if
  /// tracked.
  final int? stop;

  /// Whether this line's payload is a pointer reference.
  bool get isPointer => pointer != null;

  static final RegExp _escapePattern = RegExp(r'@#[^@]+@|@');

  /// Escapes literal `@` characters as `@@` for GEDCOM 5.5.1 output while
  /// preserving GEDCOM escape sequences such as `@#DJULIAN@`.
  static String escapeValue(String raw) =>
      raw.replaceAllMapped(_escapePattern, (match) {
        final text = match[0] ?? '';
        return text.length > 1 ? text : '@@';
      });

  /// Unescapes doubled `@@` sequences from GEDCOM 5.5.1 input.
  static String unescapeValue(String raw) => raw.replaceAll('@@', '@');

  /// Strips optional surrounding `@` delimiters from an xref identifier.
  static String normalizeXref(String xref) {
    final trimmed = xref.trim();
    if (trimmed.length >= 2 &&
        trimmed.startsWith('@') &&
        trimmed.endsWith('@')) {
      return trimmed.substring(1, trimmed.length - 1);
    }
    return trimmed;
  }

  /// Formats this line back into standard GEDCOM line syntax.
  String toGedcom() {
    final buffer = StringBuffer()..write(level);
    if (xref case final id? when id.isNotEmpty) {
      buffer
        ..write(' @')
        ..write(id)
        ..write('@');
    }
    buffer
      ..write(' ')
      ..write(tag);
    if (pointer case final ptr? when ptr.isNotEmpty) {
      buffer
        ..write(' @')
        ..write(ptr)
        ..write('@');
    } else if (value case final val?) {
      buffer
        ..write(' ')
        ..write(escapeValue(val));
    }
    return buffer.toString();
  }

  @override
  String toString() => toGedcom();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GedcomLine &&
          other.level == level &&
          other.xref == xref &&
          other.tag == tag &&
          other.value == value &&
          other.pointer == pointer;

  @override
  int get hashCode => Object.hash(level, xref, tag, value, pointer);
}
