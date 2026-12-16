import 'package:petitparser/reflection.dart';
import 'package:petitparser_examples/gedcom.dart';
import 'package:test/scaffolding.dart';

import '../utils/checks.dart';

void main() {
  final parser = GedcomDateGrammarDefinition().build();

  group('linter', () {
    test('GedcomDateGrammarDefinition passes PetitParser linter', () {
      check(linter(parser, excludedRules: {'Duplicate parser'})).isEmpty;
    });
  });

  group('exact and partial dates', () {
    test('parses full day month year', () {
      final date = GedcomDate.parse('10 DEC 1815');
      check(date.modifier).equals(GedcomDateModifier.exact);
      check(date.year).equals(1815);
      check(date.date?.month).equals(12);
      check(date.date?.day).equals(10);
      check(date.toGedcom()).equals('10 DEC 1815');
      check(date.displayString).equals('10 Dec 1815');
    });

    test('parses month year and year only', () {
      final monthYear = GedcomDate.parse('NOV 1852');
      check(monthYear.date?.day).isNull;
      check(monthYear.date?.month).equals(11);
      check(monthYear.year).equals(1852);
      check(monthYear.toGedcom()).equals('NOV 1852');

      final yearOnly = GedcomDate.parse('1776');
      check(yearOnly.date?.day).isNull;
      check(yearOnly.date?.month).isNull;
      check(yearOnly.year).equals(1776);
      check(yearOnly.toGedcom()).equals('1776');
    });

    test('parses dual years and B.C. dates', () {
      final dual = GedcomDate.parse('11 FEB 1731/32');
      check(dual.year).equals(1731);
      check(dual.date?.dualYear).equals('32');
      check(dual.toGedcom()).equals('11 FEB 1731/32');

      final bc = GedcomDate.parse('15 MAR 44 B.C.');
      check(bc.year).equals(44);
      check(bc.date?.isBc).equals(true);
      check(bc.sortYear).equals(-44);
      check(bc.toGedcom()).equals('15 MAR 44 BC');
    });

    test('parses calendar escapes', () {
      final julian = GedcomDate.parse('@#DJULIAN@ 4 JUL 1776');
      check(julian.date?.calendar).equals(GedcomCalendar.julian);
      check(julian.toGedcom()).equals('@#DJULIAN@ 4 JUL 1776');

      final hebrew = GedcomDate.parse('@#DHEBREW@ 15 TSH 5780');
      check(hebrew.date?.calendar).equals(GedcomCalendar.hebrew);
      check(hebrew.date?.monthName).equals('TSH');

      final french = GedcomDate.parse('@#DFRENCH R@ 18 BRUM 8');
      check(french.date?.calendar).equals(GedcomCalendar.frenchRepublican);
      check(french.date?.monthName).equals('BRUM');
    });
  });

  group('modifiers, ranges, periods, and phrases', () {
    test('parses approximated and bounded modifiers', () {
      check(GedcomDate.parse('ABT 1850').modifier)
          .equals(GedcomDateModifier.about);
      check(GedcomDate.parse('CAL 1820').modifier)
          .equals(GedcomDateModifier.calculated);
      check(GedcomDate.parse('EST 1790').modifier)
          .equals(GedcomDateModifier.estimated);
      check(GedcomDate.parse('BEF 1900').modifier)
          .equals(GedcomDateModifier.before);
      check(GedcomDate.parse('AFT 1880').modifier)
          .equals(GedcomDateModifier.after);
      check(GedcomDate.parse('ABT 1850').displayString).equals('abt. 1850');
    });

    test('parses BET ... AND ... ranges', () {
      final range = GedcomDate.parse('BET 1 JAN 1850 AND 31 DEC 1860');
      check(range.modifier).equals(GedcomDateModifier.between);
      check(range.date?.year).equals(1850);
      check(range.endDate?.year).equals(1860);
      check(range.toGedcom()).equals('BET 1 JAN 1850 AND 31 DEC 1860');
    });

    test('parses FROM, TO, and FROM ... TO ... periods', () {
      final fromTo = GedcomDate.parse('FROM 1900 TO 1920');
      check(fromTo.modifier).equals(GedcomDateModifier.fromTo);
      check(fromTo.date?.year).equals(1900);
      check(fromTo.endDate?.year).equals(1920);
      check(fromTo.toGedcom()).equals('FROM 1900 TO 1920');

      check(GedcomDate.parse('FROM 1900').modifier)
          .equals(GedcomDateModifier.from);
      check(GedcomDate.parse('TO 1920').modifier).equals(GedcomDateModifier.to);
    });

    test('parses interpreted dates and parenthesized or raw phrases', () {
      final interpreted = GedcomDate.parse('INT 1850 (from census)');
      check(interpreted.modifier).equals(GedcomDateModifier.interpreted);
      check(interpreted.year).equals(1850);
      check(interpreted.phrase).equals('from census');

      final phrase = GedcomDate.parse('(around Easter 1842)');
      check(phrase.modifier).equals(GedcomDateModifier.phrase);
      check(phrase.phrase).equals('around Easter 1842');

      final fallback = GedcomDate.parse('sometime in spring');
      check(fallback.modifier).equals(GedcomDateModifier.phrase);
      check(fallback.raw).equals('sometime in spring');

      final empty = GedcomDate.parse('');
      check(empty.modifier).equals(GedcomDateModifier.phrase);
      check(empty.year).isNull;

      final invalidDay = GedcomDate.parse('35 DEC 1815');
      check(invalidDay.modifier).equals(GedcomDateModifier.phrase);

      final lowercase = GedcomDate.parse('bet 10 dec 1815 and 27 nov 1852');
      check(lowercase.modifier).equals(GedcomDateModifier.between);
      check(lowercase.toGedcom()).equals('BET 10 DEC 1815 AND 27 NOV 1852');

      final unknownCal = GedcomDate.parse('@#DUNKNOWN@ 1850');
      check(unknownCal.date?.calendar).equals(GedcomCalendar.unknown);

      const constructed = GedcomSimpleDate(year: 1900, month: 5, day: 1);
      check(constructed.toGedcom()).equals('1 MAY 1900');
      check(constructed.displayString).equals('1 May 1900');
      check(constructed.toString()).equals('1 MAY 1900');

      const hebrewNumeric = GedcomSimpleDate(
        year: 5780,
        month: 1,
        day: 15,
        calendar: GedcomCalendar.hebrew,
      );
      check(hebrewNumeric.toGedcom()).equals('@#DHEBREW@ 15 TSH 5780');
      const frenchNumeric = GedcomSimpleDate(
        year: 8,
        month: 2,
        day: 18,
        calendar: GedcomCalendar.frenchRepublican,
      );
      check(frenchNumeric.toGedcom()).equals('@#DFRENCH R@ 18 BRUM 8');

      // Verify displayString & toGedcom across all modifiers.
      check(GedcomDate.parse('CAL 1820').displayString).equals('calc. 1820');
      check(GedcomDate.parse('EST 1790').displayString).equals('est. 1790');
      check(GedcomDate.parse('BEF 1900').displayString).equals('before 1900');
      check(GedcomDate.parse('AFT 1880').displayString).equals('after 1880');
      check(GedcomDate.parse('BET 1850 AND 1860').displayString)
          .equals('1850 – 1860');
      check(GedcomDate.parse('FROM 1900').displayString).equals('from 1900');
      check(GedcomDate.parse('TO 1920').displayString).equals('to 1920');
      check(GedcomDate.parse('FROM 1900 TO 1920').displayString)
          .equals('1900 to 1920');
      check(interpreted.displayString).equals('1850 (from census)');
      check(interpreted.toGedcom()).equals('INT 1850 (from census)');
      check(interpreted.toString()).equals('INT 1850 (from census)');
      check(phrase.displayString).equals('around Easter 1842');
      check(phrase.toGedcom()).equals('(around Easter 1842)');
      check(GedcomDate.parse('@#DHEBREW@ 15 TSH 5780').displayString)
          .equals('15 TSH 5780');
    });

    test(
      'sorts dates chronologically including B.C. and excludes offsets from ==',
      () {
        final dates = [
          GedcomDate.parse('27 NOV 1852'),
          GedcomDate.parse('44 BC'),
          GedcomDate.parse('10 DEC 1815'),
          GedcomDate.parse('1 DEC 1815'),
          GedcomDate.parse('10 JAN 1815'),
          GedcomDate.parse('unknown'),
          GedcomDate.parse('about summer'),
        ]..sort();
        check(dates.take(5).map((d) => d.toGedcom()).toList()).deepEquals([
          '44 BC',
          '10 JAN 1815',
          '1 DEC 1815',
          '10 DEC 1815',
          '27 NOV 1852',
        ]);
        check(dates[5].raw).equals('about summer');
        check(dates[6].raw).equals('unknown');

        final a = GedcomDate.parse('10 DEC 1815', start: 0, stop: 11);
        final b = GedcomDate.parse('10 DEC 1815', start: 50, stop: 61);
        check(a).equals(b);
        check(a.hashCode).equals(b.hashCode);

        const rawPhraseA = GedcomDate(
          modifier: GedcomDateModifier.phrase,
          raw: 'spring',
        );
        const rawPhraseB = GedcomDate(
          modifier: GedcomDateModifier.phrase,
          raw: 'autumn',
        );
        check(rawPhraseA == rawPhraseB).isFalse;
      },
    );
  });
}
