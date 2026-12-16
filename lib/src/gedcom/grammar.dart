import 'package:petitparser/petitparser.dart';

import 'line.dart';

/// PetitParser grammar definition for GEDCOM (5.5 / 5.5.1 / 7.0) files.
///
/// Parses GEDCOM text into a flat list of [GedcomLine] tokens preserving exact
/// `start` and `stop` character offsets, `@@` escaping, pointer references,
/// optional UTF-8 BOM, mixed line endings (`\r\n`, `\n`, `\r`), leading
/// horizontal whitespace, and blank lines.
class GedcomGrammarDefinition extends GrammarDefinition<List<GedcomLine>> {
  @override
  Parser<List<GedcomLine>> start() => ref0(document).end();

  /// Parses an entire GEDCOM document with optional leading UTF-8 BOM.
  Parser<List<GedcomLine>> document() => seq3(
    char('\uFEFF').optional(),
    ref0(documentLines),
    [seq2(ref0(trailingBlank), endOfInput()), ref0(line)].toChoiceParser(),
  ).map3((_, lines, _) => lines);

  /// Parses zero or more GEDCOM lines interspersed with blank lines.
  Parser<List<GedcomLine>> documentLines() => [
    ref0(blankLine).map((_) => null),
    ref0(line).skip(after: ref0(lineEnd)),
  ].toChoiceParser().star().map((items) => items.nonNulls.toList());

  /// Matches optional trailing horizontal whitespace at end of input.
  Parser<String?> trailingBlank() => ref0(hspace).optional();

  /// Parses a single GEDCOM line without consuming its trailing line ending.
  Parser<GedcomLine> line() =>
      seq4(
        ref0(level).skip(before: ref0(hspace).optional()),
        ref0(xref).skip(before: ref0(hspace)).optional(),
        ref0(tag).skip(before: ref0(hspace)),
        ref0(linePayload).optional(),
      ).token().map((token) {
        final (level, xref, tag, payload) = token.value;
        return GedcomLine(
          level: level,
          xref: xref,
          tag: tag,
          value: payload?.value,
          pointer: payload?.pointer,
          start: token.start,
          stop: token.stop,
        );
      });

  /// Parses a non-negative integer level number (`0`, `1`, `2`, ...).
  Parser<int> level() =>
      digit().plusString(message: 'level number expected').map(int.parse);

  /// Parses a cross-reference identifier `@ID@`, returning the inner `ID`.
  ///
  /// Disallows `#` as the first character so GEDCOM escape sequences such as
  /// `@#DJULIAN@` are not misclassified as cross-reference pointers.
  Parser<String> xref() => seq4(
    char('@'),
    pattern('^#@ \t\r\n', message: 'xref identifier expected'),
    pattern('^@ \t\r\n').starString(),
    char('@', message: 'closing @ expected'),
  ).map4((_, first, rest, _) => '$first$rest');

  /// Parses a GEDCOM tag (standard or custom extension starting with `_`).
  Parser<String> tag() => seq2(
    pattern('a-zA-Z0-9_'),
    pattern('a-zA-Z0-9_-').starString(),
  ).flatten(message: 'tag expected');

  /// Parses the optional delimiter and payload (pointer or text value) after
  /// the tag.
  ///
  /// Trailing horizontal whitespace on a tag-only line produces no payload,
  /// while a single horizontal delimiter before non-whitespace preserves
  /// leading spaces in `CONC`/`CONT` values.
  Parser<({String? value, String? pointer})> linePayload() => [
    ref0(trailingWhitespace),
    ref0(pointerPayload).skip(before: anyOf(' \t')),
    ref0(valuePayload).skip(before: anyOf(' \t')),
  ].toChoiceParser();

  /// Matches trailing horizontal whitespace before end-of-line on a tag-only
  /// line.
  Parser<({String? value, String? pointer})> trailingWhitespace() => seq2(
    ref0(hspace),
    ref0(lineEnd).and(),
  ).map2((_, _) => (value: null, pointer: null));

  /// Parses a pointer payload `@ID@` reaching end-of-line (ignoring trailing
  /// horizontal spaces).
  Parser<({String? value, String? pointer})> pointerPayload() => seq3(
    ref0(xref),
    ref0(hspace).optional(),
    ref0(lineEnd).and(),
  ).map3((id, _, _) => (value: null, pointer: id));

  /// Parses a text value payload up to the end of the line, unescaping `@@`.
  Parser<({String? value, String? pointer})> valuePayload() =>
      pattern('^\r\n')
          .starString()
          .map((raw) => (value: GedcomLine.unescapeValue(raw), pointer: null));

  /// Parses a blank line containing only optional horizontal whitespace and a
  /// line terminator.
  Parser<void> blankLine() => seq2(ref0(hspace).optional(), ref0(eol));

  /// Matches a line terminator or end of input.
  Parser<void> lineEnd() => [ref0(eol), endOfInput()].toChoiceParser();

  /// Matches `\r\n`, `\n`, or `\r`.
  Parser<String> eol() =>
      [string('\r\n'), char('\n'), char('\r')].toChoiceParser();

  /// Matches one or more horizontal whitespace characters (space or tab).
  Parser<String> hspace() =>
      anyOf(' \t').plusString(message: 'whitespace expected');
}
