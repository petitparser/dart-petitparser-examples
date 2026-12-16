import 'package:meta/meta.dart';
import 'package:petitparser/petitparser.dart';

/// A structured personal name parsed from a GEDCOM `NAME` record.
///
/// GEDCOM names typically use slash delimiters around the surname, such as
/// `Augusta Ada /Byron/ Countess of Lovelace`, and may also carry optional
/// sub-tags (`NPFX`, `GIVN`, `NICK`, `SPFX`, `SURN`, `NSFX`, `TYPE`).
///
/// Source offsets ([start] and [stop]) are excluded from equality and
/// [hashCode].
@immutable
final class GedcomName {
  /// Creates a [GedcomName].
  const new({
    this.given,
    this.surname,
    this.suffix,
    this.prefix,
    this.nickname,
    this.surnamePrefix,
    this.type,
    this.start,
    this.stop,
  });

  /// Parses a GEDCOM `NAME` line value such as `'Ada /Lovelace/'` into a
  /// [GedcomName].
  factory parse(String raw, {int? start, int? stop}) {
    final parsed = _nameParser.parse(raw).value;
    return GedcomName(
      given: parsed.given,
      surname: parsed.surname,
      suffix: parsed.suffix,
      start: start,
      stop: stop,
    );
  }

  /// Given / personal name(s) (e.g. `'Ada'` or `'Augusta Ada'`).
  final String? given;

  /// Family / surname (e.g. `'Lovelace'`).
  final String? surname;

  /// Name suffix (e.g. `'Jr.'`, `'III'`).
  final String? suffix;

  /// Name prefix / title (e.g. `'Dr.'`, `'Sir'`).
  final String? prefix;

  /// Nickname (`NICK`).
  final String? nickname;

  /// Surname prefix (`SPFX`, e.g. `'van der'`, `'de'`).
  final String? surnamePrefix;

  /// Name type (`TYPE`, e.g. `'birth'`, `'married'`, `'aka'`).
  final String? type;

  /// Optional start offset in the source text (excluded from equality).
  final int? start;

  /// Optional stop offset in the source text (excluded from equality).
  final int? stop;

  /// Human-readable full name (e.g. `'Ada Lovelace'`).
  String get fullName {
    final parts = <String>[
      if (prefix case final prefix? when prefix.isNotEmpty) prefix,
      if (given case final given? when given.isNotEmpty) given,
      if (surnamePrefix case final spfx? when spfx.isNotEmpty) spfx,
      if (surname case final surname? when surname.isNotEmpty) surname,
      if (suffix case final suffix? when suffix.isNotEmpty) suffix,
    ];
    return parts.join(' ');
  }

  /// Formats this name in standard GEDCOM `Given /Surname/ Suffix` syntax.
  String toGedcom() {
    final parts = <String>[];
    final leading = <String>[
      if (prefix case final prefix? when prefix.isNotEmpty) prefix,
      if (given case final given? when given.isNotEmpty) given,
    ].join(' ');
    if (leading.isNotEmpty) parts.add(leading);

    final fullSurname = <String>[
      if (surnamePrefix case final spfx? when spfx.isNotEmpty) spfx,
      if (surname case final surname? when surname.isNotEmpty) surname,
    ].join(' ');
    if (fullSurname.isNotEmpty) parts.add('/$fullSurname/');

    if (suffix case final suffix? when suffix.isNotEmpty) parts.add(suffix);
    return parts.join(' ');
  }

  @override
  String toString() => fullName;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GedcomName &&
          other.given == given &&
          other.surname == surname &&
          other.suffix == suffix &&
          other.prefix == prefix &&
          other.nickname == nickname &&
          other.surnamePrefix == surnamePrefix &&
          other.type == type;

  @override
  int get hashCode => Object.hash(
    given,
    surname,
    suffix,
    prefix,
    nickname,
    surnamePrefix,
    type,
  );
}

/// PetitParser grammar definition for GEDCOM personal name values.
///
/// Handles slash-delimited surnames (`Given /Surname/ Suffix`), missing
/// surnames (`John Doe`), and unclosed trailing slashes gracefully.
class GedcomNameGrammarDefinition extends GrammarDefinition<GedcomName> {
  @override
  Parser<GedcomName> start() =>
      [ref0(slashedName), ref0(plainName)].toChoiceParser().end();

  /// Parses `[given] /surname/ [suffix]`.
  Parser<GedcomName> slashedName() =>
      seq5(
        pattern('^/').starString(),
        char('/'),
        pattern('^/').starString(),
        char('/').optional(),
        any().starString(),
      ).map5((before, _, sur, _, after) {
        final givenText = _nullIfEmpty(before.trim());
        final surnameText = _nullIfEmpty(sur.trim());
        final suffixText = _nullIfEmpty(after.trim());
        return GedcomName(
          given: givenText,
          surname: surnameText,
          suffix: suffixText,
        );
      });

  /// Parses a name without slash delimiters.
  Parser<GedcomName> plainName() => any().starString().map(
    (text) => GedcomName(given: _nullIfEmpty(text.trim())),
  );

  static String? _nullIfEmpty(String value) => value.isEmpty ? null : value;
}

final Parser<GedcomName> _nameParser = GedcomNameGrammarDefinition().build();
