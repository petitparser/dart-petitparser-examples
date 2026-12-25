import 'package:meta/meta.dart';
import 'package:petitparser/petitparser.dart';

/// Calendar systems defined by GEDCOM date escape sequences (`@#D...@`).
enum GedcomCalendar {
  /// Standard Gregorian calendar (`@#DGREGORIAN@`, default).
  gregorian('GREGORIAN'),

  /// Julian calendar (`@#DJULIAN@`).
  julian('JULIAN'),

  /// Hebrew calendar (`@#DHEBREW@`).
  hebrew('HEBREW'),

  /// French Republican calendar (`@#DFRENCH R@`).
  frenchRepublican('FRENCH R'),

  /// Unknown or custom calendar escape (`@#DUNKNOWN@`).
  unknown('UNKNOWN');

  new(this.gedcomCode);

  /// The calendar identifier used inside `@#D...@`.
  final String gedcomCode;

  /// Resolves a calendar escape identifier to a [GedcomCalendar].
  static GedcomCalendar fromCode(String code) =>
      switch (code.trim().toUpperCase()) {
        'GREGORIAN' => GedcomCalendar.gregorian,
        'JULIAN' => GedcomCalendar.julian,
        'HEBREW' => GedcomCalendar.hebrew,
        'FRENCH R' => GedcomCalendar.frenchRepublican,
        _ => GedcomCalendar.unknown,
      };
}

/// Modifiers and forms supported by GEDCOM date values.
enum GedcomDateModifier {
  /// Exact date (`10 DEC 1815`).
  exact,

  /// Approximated date (`ABT 1850`).
  about,

  /// Calculated date (`CAL 1850`).
  calculated,

  /// Estimated date (`EST 1850`).
  estimated,

  /// Range before a date (`BEF 1900`).
  before,

  /// Range after a date (`AFT 1880`).
  after,

  /// Range between two dates (`BET 1850 AND 1860`).
  between,

  /// Period starting at a date (`FROM 1900`).
  from,

  /// Period ending at a date (`TO 1920`).
  to,

  /// Period between two dates (`FROM 1900 TO 1920`).
  fromTo,

  /// Interpreted date with explanatory phrase (`INT 1850 (census)`).
  interpreted,

  /// Free-text date phrase (`(around Easter 1842)` or unparsed text).
  phrase,
}

/// A single calendar date component within a [GedcomDate].
@immutable
final class GedcomSimpleDate implements Comparable<GedcomSimpleDate> {
  /// Creates a [GedcomSimpleDate].
  const new({
    required this.year,
    this.month,
    this.monthName,
    this.day,
    this.dualYear,
    this.isBc = false,
    this.calendar = GedcomCalendar.gregorian,
  });

  /// Calendar system for this date.
  final GedcomCalendar calendar;

  /// Positive year number (use [isBc] to indicate B.C. / BCE).
  final int year;

  /// Optional dual-year suffix (e.g. `'32'` in `1731/32`).
  final String? dualYear;

  /// Numeric month (`1`–`12` for Gregorian/Julian, `1`–`13` for Hebrew/French).
  final int? month;

  /// Original GEDCOM month abbreviation (e.g. `'DEC'`, `'TSH'`, `'VEND'`).
  final String? monthName;

  /// Day of month (`1`–`31`), if specified.
  final int? day;

  /// Whether the year is B.C. / BCE.
  final bool isBc;

  /// Signed astronomical-style year suitable for sorting (negative for B.C.).
  int get sortYear => isBc ? -year : year;

  /// Formats this simple date back into GEDCOM notation.
  String toGedcom() {
    final parts = <String>[];
    if (calendar != GedcomCalendar.gregorian) {
      parts.add('@#D${calendar.gedcomCode}@');
    }
    if (day case final d?) parts.add('$d');
    if (monthName case final name?) {
      parts.add(name);
    } else if (month case final m?) {
      final monthTable = switch (calendar) {
        GedcomCalendar.hebrew => _hebrewMonths,
        GedcomCalendar.frenchRepublican => _frenchMonths,
        _ => _gregorianMonths,
      };
      if (m >= 1 && m <= monthTable.length) {
        parts.add(monthTable[m - 1]);
      }
    }
    final yearPart = dualYear != null ? '$year/$dualYear' : '$year';
    parts.add(isBc ? '$yearPart BC' : yearPart);
    return parts.join(' ');
  }

  /// Human-readable date string (e.g. `'10 Dec 1815'`).
  String get displayString {
    final parts = <String>[];
    if (day case final d?) parts.add('$d');
    if (month case final m?
        when calendar == GedcomCalendar.gregorian &&
            m >= 1 &&
            m <= _displayMonths.length) {
      parts.add(_displayMonths[m - 1]);
    } else if (monthName case final name?) {
      parts.add(name);
    }
    final yearPart = dualYear != null ? '$year/$dualYear' : '$year';
    parts.add(isBc ? '$yearPart BC' : yearPart);
    return parts.join(' ');
  }

  @override
  int compareTo(GedcomSimpleDate other) {
    final yearCmp = sortYear.compareTo(other.sortYear);
    if (yearCmp != 0) return yearCmp;
    final monthCmp = (month ?? 0).compareTo(other.month ?? 0);
    if (monthCmp != 0) return monthCmp;
    return (day ?? 0).compareTo(other.day ?? 0);
  }

  @override
  String toString() => toGedcom();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GedcomSimpleDate &&
          other.calendar == calendar &&
          other.year == year &&
          other.dualYear == dualYear &&
          other.month == month &&
          other.monthName == monthName &&
          other.day == day &&
          other.isBc == isBc;

  @override
  int get hashCode =>
      Object.hash(calendar, year, dualYear, month, monthName, day, isBc);
}

/// A parsed GEDCOM `DATE` value supporting exact dates, modifiers (`ABT`,
/// `CAL`, `EST`, `BEF`, `AFT`), ranges (`BET ... AND ...`), periods
/// (`FROM ... TO ...`), interpreted dates (`INT ... (...)`), calendar escapes,
/// and free-text date phrases.
@immutable
final class GedcomDate implements Comparable<GedcomDate> {
  /// Creates a [GedcomDate].
  const new({
    required this.modifier,
    required this.raw,
    this.date,
    this.endDate,
    this.phrase,
    this.start,
    this.stop,
  });

  /// Parses [input] into a [GedcomDate].
  ///
  /// Unrecognized date strings fall back to [GedcomDateModifier.phrase] with
  /// [raw] preserved rather than throwing, matching real-world GEDCOM files.
  factory parse(String input, {int? start, int? stop}) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) {
      return GedcomDate(
        modifier: GedcomDateModifier.phrase,
        raw: input,
        phrase: '',
        start: start,
        stop: stop,
      );
    }
    final result = _dateParser.parse(trimmed);
    if (result is Success<GedcomDate>) {
      final parsed = result.value;
      return GedcomDate(
        modifier: parsed.modifier,
        raw: trimmed,
        date: parsed.date,
        endDate: parsed.endDate,
        phrase: parsed.phrase,
        start: start,
        stop: stop,
      );
    }
    return GedcomDate(
      modifier: GedcomDateModifier.phrase,
      raw: trimmed,
      phrase: trimmed,
      start: start,
      stop: stop,
    );
  }

  /// The modifier or structural kind of this GEDCOM date.
  final GedcomDateModifier modifier;

  /// Primary calendar date, if structured.
  final GedcomSimpleDate? date;

  /// End calendar date for `BET ... AND ...` and `FROM ... TO ...`.
  final GedcomSimpleDate? endDate;

  /// Optional explanatory or free-text phrase.
  final String? phrase;

  /// Raw GEDCOM date text.
  final String raw;

  /// Optional start offset in the source text (excluded from equality).
  final int? start;

  /// Optional stop offset in the source text (excluded from equality).
  final int? stop;

  /// Primary year of this date, if available.
  int? get year => date?.year;

  /// Signed primary year for sorting, if available.
  int? get sortYear => date?.sortYear;

  /// Formats this date in canonical GEDCOM syntax.
  String toGedcom() => switch (modifier) {
    GedcomDateModifier.exact => date?.toGedcom() ?? raw,
    GedcomDateModifier.about => 'ABT ${date?.toGedcom() ?? ''}'.trim(),
    GedcomDateModifier.calculated => 'CAL ${date?.toGedcom() ?? ''}'.trim(),
    GedcomDateModifier.estimated => 'EST ${date?.toGedcom() ?? ''}'.trim(),
    GedcomDateModifier.before => 'BEF ${date?.toGedcom() ?? ''}'.trim(),
    GedcomDateModifier.after => 'AFT ${date?.toGedcom() ?? ''}'.trim(),
    GedcomDateModifier.between =>
      'BET ${date?.toGedcom() ?? ''} AND ${endDate?.toGedcom() ?? ''}',
    GedcomDateModifier.from => 'FROM ${date?.toGedcom() ?? ''}'.trim(),
    GedcomDateModifier.to => 'TO ${date?.toGedcom() ?? ''}'.trim(),
    GedcomDateModifier.fromTo =>
      'FROM ${date?.toGedcom() ?? ''} TO ${endDate?.toGedcom() ?? ''}',
    GedcomDateModifier.interpreted =>
      'INT ${date?.toGedcom() ?? ''} (${phrase ?? ''})',
    GedcomDateModifier.phrase => raw,
  };

  /// Human-readable display representation.
  String get displayString => switch (modifier) {
    GedcomDateModifier.exact => date?.displayString ?? raw,
    GedcomDateModifier.about => 'abt. ${date?.displayString ?? raw}',
    GedcomDateModifier.calculated => 'calc. ${date?.displayString ?? raw}',
    GedcomDateModifier.estimated => 'est. ${date?.displayString ?? raw}',
    GedcomDateModifier.before => 'before ${date?.displayString ?? raw}',
    GedcomDateModifier.after => 'after ${date?.displayString ?? raw}',
    GedcomDateModifier.between =>
      '${date?.displayString ?? ''} – ${endDate?.displayString ?? ''}',
    GedcomDateModifier.from => 'from ${date?.displayString ?? raw}',
    GedcomDateModifier.to => 'to ${date?.displayString ?? raw}',
    GedcomDateModifier.fromTo =>
      '${date?.displayString ?? ''} to ${endDate?.displayString ?? ''}',
    GedcomDateModifier.interpreted =>
      '${date?.displayString ?? ''} (${phrase ?? ''})',
    GedcomDateModifier.phrase => phrase ?? raw,
  };

  @override
  int compareTo(GedcomDate other) {
    final a = date;
    final b = other.date;
    if (a != null && b != null) return a.compareTo(b);
    if (a != null) return -1;
    if (b != null) return 1;
    return raw.compareTo(other.raw);
  }

  @override
  String toString() => toGedcom();

  /// Compares semantic date fields (ignoring [raw] for non-phrase modifiers).
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GedcomDate &&
          other.modifier == modifier &&
          other.date == date &&
          other.endDate == endDate &&
          (modifier == GedcomDateModifier.phrase
              ? (other.phrase ?? other.raw) == (phrase ?? raw)
              : other.phrase == phrase);

  @override
  int get hashCode => Object.hash(
    modifier,
    date,
    endDate,
    modifier == GedcomDateModifier.phrase ? (phrase ?? raw) : phrase,
  );
}

/// PetitParser grammar definition for GEDCOM `DATE` values.
class GedcomDateGrammarDefinition extends GrammarDefinition<GedcomDate> {
  @override
  Parser<GedcomDate> start() => ref0(dateValue).trim().end();

  /// Matches any GEDCOM date form.
  Parser<GedcomDate> dateValue() => [
    ref0(betweenDate),
    ref0(fromToDate),
    ref0(fromDate),
    ref0(toDate),
    ref0(interpretedDate),
    ref0(modifiedDate),
    ref0(phraseDate),
    ref0(exactDate),
  ].toChoiceParser();

  /// Matches `BET <date> AND <date>`.
  Parser<GedcomDate> betweenDate() =>
      seq4(
        ref1(keyword, 'BET'),
        ref0(simpleDate),
        ref1(keyword, 'AND').skip(before: ref0(spaces)),
        ref0(simpleDate),
      ).map4(
        (_, start, _, end) => GedcomDate(
          modifier: GedcomDateModifier.between,
          date: start,
          endDate: end,
          raw: 'BET ${start.toGedcom()} AND ${end.toGedcom()}',
        ),
      );

  /// Matches `FROM <date> TO <date>`.
  Parser<GedcomDate> fromToDate() =>
      seq4(
        ref1(keyword, 'FROM'),
        ref0(simpleDate),
        ref1(keyword, 'TO').skip(before: ref0(spaces)),
        ref0(simpleDate),
      ).map4(
        (_, start, _, end) => GedcomDate(
          modifier: GedcomDateModifier.fromTo,
          date: start,
          endDate: end,
          raw: 'FROM ${start.toGedcom()} TO ${end.toGedcom()}',
        ),
      );

  /// Matches `FROM <date>`.
  Parser<GedcomDate> fromDate() =>
      seq2(ref1(keyword, 'FROM'), ref0(simpleDate)).map2(
        (_, d) => GedcomDate(
          modifier: GedcomDateModifier.from,
          date: d,
          raw: 'FROM ${d.toGedcom()}',
        ),
      );

  /// Matches `TO <date>`.
  Parser<GedcomDate> toDate() =>
      seq2(ref1(keyword, 'TO'), ref0(simpleDate)).map2(
        (_, d) => GedcomDate(
          modifier: GedcomDateModifier.to,
          date: d,
          raw: 'TO ${d.toGedcom()}',
        ),
      );

  /// Matches `INT <date> (<phrase>)`.
  Parser<GedcomDate> interpretedDate() =>
      seq3(
        ref1(keyword, 'INT'),
        ref0(simpleDate),
        ref0(parenthesizedPhrase).skip(before: ref0(spaces)),
      ).map3(
        (_, d, phrase) => GedcomDate(
          modifier: GedcomDateModifier.interpreted,
          date: d,
          phrase: phrase,
          raw: 'INT ${d.toGedcom()} ($phrase)',
        ),
      );

  /// Matches `ABT|CAL|EST|BEF|AFT <date>`.
  Parser<GedcomDate> modifiedDate() =>
      seq2(
        [
          ref1(keyword, 'ABT').map((_) => GedcomDateModifier.about),
          ref1(keyword, 'CAL').map((_) => GedcomDateModifier.calculated),
          ref1(keyword, 'EST').map((_) => GedcomDateModifier.estimated),
          ref1(keyword, 'BEF').map((_) => GedcomDateModifier.before),
          ref1(keyword, 'AFT').map((_) => GedcomDateModifier.after),
        ].toChoiceParser(),
        ref0(simpleDate),
      ).map2((mod, d) {
        final prefix = switch (mod) {
          GedcomDateModifier.about => 'ABT',
          GedcomDateModifier.calculated => 'CAL',
          GedcomDateModifier.estimated => 'EST',
          GedcomDateModifier.before => 'BEF',
          GedcomDateModifier.after => 'AFT',
          _ => '',
        };
        return GedcomDate(
          modifier: mod,
          date: d,
          raw: '$prefix ${d.toGedcom()}',
        );
      });

  /// Matches a parenthesized date phrase `(<phrase>)`.
  Parser<GedcomDate> phraseDate() => ref0(parenthesizedPhrase).map(
    (phrase) => GedcomDate(
      modifier: GedcomDateModifier.phrase,
      phrase: phrase,
      raw: '($phrase)',
    ),
  );

  /// Matches an exact date `<simpleDate>`.
  Parser<GedcomDate> exactDate() => ref0(simpleDate).map(
    (d) => GedcomDate(
      modifier: GedcomDateModifier.exact,
      date: d,
      raw: d.toGedcom(),
    ),
  );

  /// Matches `[calendarEscape] ([day] <month> <year> | <year>) [BC]`.
  Parser<GedcomSimpleDate> simpleDate() =>
      seq2(
        ref0(calendarEscape).skip(after: ref0(spaces)).optional(),
        [ref0(dayMonthYear), ref0(monthYear), ref0(yearOnly)].toChoiceParser(),
      ).map2((cal, d) {
        final calendar = cal ?? GedcomCalendar.gregorian;
        return GedcomSimpleDate(
          calendar: calendar,
          year: d.year,
          dualYear: d.dualYear,
          month: d.month,
          monthName: d.monthName,
          day: d.day,
          isBc: d.isBc,
        );
      });

  /// Matches `@#DGREGORIAN@`, `@#DJULIAN@`, `@#DHEBREW@`, `@#DFRENCH R@`, etc.
  Parser<GedcomCalendar> calendarEscape() => seq3(
    string('@#D', ignoreCase: true),
    pattern('^@').plusString(),
    char('@'),
  ).map3((_, code, _) => GedcomCalendar.fromCode(code));

  /// Matches `10 DEC 1815` (with optional dual-year and BC).
  Parser<GedcomSimpleDate> dayMonthYear() =>
      seq4(
        ref0(dayNumber),
        ref0(monthToken).skip(before: ref0(spaces)),
        ref0(yearToken).skip(before: ref0(spaces)),
        ref0(bcMarker).skip(before: ref0(spaces)).optional(),
      ).map4(
        (day, month, yr, bc) => GedcomSimpleDate(
          day: day,
          month: month.number,
          monthName: month.code,
          year: yr.year,
          dualYear: yr.dual,
          isBc: bc != null,
        ),
      );

  /// Matches `DEC 1815` (with optional dual-year and BC).
  Parser<GedcomSimpleDate> monthYear() =>
      seq3(
        ref0(monthToken),
        ref0(yearToken).skip(before: ref0(spaces)),
        ref0(bcMarker).skip(before: ref0(spaces)).optional(),
      ).map3(
        (month, yr, bc) => GedcomSimpleDate(
          month: month.number,
          monthName: month.code,
          year: yr.year,
          dualYear: yr.dual,
          isBc: bc != null,
        ),
      );

  /// Matches `1815` (with optional dual-year and BC).
  Parser<GedcomSimpleDate> yearOnly() =>
      seq2(
        ref0(yearToken),
        ref0(bcMarker).skip(before: ref0(spaces)).optional(),
      ).map2(
        (yr, bc) => GedcomSimpleDate(
          year: yr.year,
          dualYear: yr.dual,
          isBc: bc != null,
        ),
      );

  /// Matches a 1–2 digit day of month (`1`–`31`).
  Parser<int> dayNumber() => digit()
      .repeatString(1, 2)
      .map(int.parse)
      .where((d) => d >= 1 && d <= 31, message: 'valid day expected');

  /// Matches a GEDCOM month token (Gregorian/Julian, Hebrew, or French
  /// Republican).
  Parser<({int? number, String code})> monthToken() => letter()
      .repeatString(3, 5)
      .where(
        (m) => _allMonths.containsKey(m.toUpperCase()),
        message: 'month abbreviation expected',
      )
      .map((m) {
        final upper = m.toUpperCase();
        return (number: _allMonths[upper], code: upper);
      });

  /// Matches a year with optional dual-year slash (e.g. `1731/32`).
  Parser<({int year, String? dual})> yearToken() => seq2(
    digit().repeatString(1, 4).map(int.parse),
    seq2(char('/'), digit().repeatString(1, 2)).map2((_, d) => d).optional(),
  ).map2((year, dual) => (year: year, dual: dual));

  /// Matches `B.C.`, `BC`, or `BCE`.
  Parser<String> bcMarker() => [
    string('B.C.E.', ignoreCase: true),
    string('BCE', ignoreCase: true),
    string('B.C.', ignoreCase: true),
    string('BC', ignoreCase: true),
  ].toChoiceParser();

  /// Matches a parenthesized phrase `(...)`.
  Parser<String> parenthesizedPhrase() =>
      pattern('^()').starString().skip(before: char('('), after: char(')'));

  /// Matches a case-insensitive keyword followed by whitespace.
  Parser<String> keyword(String word) =>
      string(word, ignoreCase: true).skip(after: ref0(spaces));

  /// Matches one or more horizontal spaces.
  Parser<String> spaces() => anyOf(' \t').plusString();
}

const List<String> _gregorianMonths = [
  'JAN',
  'FEB',
  'MAR',
  'APR',
  'MAY',
  'JUN',
  'JUL',
  'AUG',
  'SEP',
  'OCT',
  'NOV',
  'DEC',
];

const List<String> _hebrewMonths = [
  'TSH',
  'CSH',
  'KSL',
  'TVT',
  'SHV',
  'ADR',
  'ADS',
  'NSN',
  'IYR',
  'SVN',
  'TMZ',
  'AAV',
  'ELL',
];

const List<String> _frenchMonths = [
  'VEND',
  'BRUM',
  'FRIM',
  'NIVO',
  'PLUV',
  'VENT',
  'GERM',
  'FLOR',
  'PRAI',
  'MESS',
  'THER',
  'FRUC',
  'COMP',
];

const List<String> _displayMonths = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const Map<String, int> _allMonths = {
  // Gregorian & Julian
  'JAN': 1,
  'FEB': 2,
  'MAR': 3,
  'APR': 4,
  'MAY': 5,
  'JUN': 6,
  'JUL': 7,
  'AUG': 8,
  'SEP': 9,
  'OCT': 10,
  'NOV': 11,
  'DEC': 12,
  // Hebrew
  'TSH': 1,
  'CSH': 2,
  'KSL': 3,
  'TVT': 4,
  'SHV': 5,
  'ADR': 6,
  'ADS': 7,
  'NSN': 8,
  'IYR': 9,
  'SVN': 10,
  'TMZ': 11,
  'AAV': 12,
  'ELL': 13,
  // French Republican
  'VEND': 1,
  'BRUM': 2,
  'FRIM': 3,
  'NIVO': 4,
  'PLUV': 5,
  'VENT': 6,
  'GERM': 7,
  'FLOR': 8,
  'PRAI': 9,
  'MESS': 10,
  'THER': 11,
  'FRUC': 12,
  'COMP': 13,
};

final Parser<GedcomDate> _dateParser = GedcomDateGrammarDefinition().build();
