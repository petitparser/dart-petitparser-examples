import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';
import 'package:petitparser_examples/gedcom.dart';
import 'package:test/scaffolding.dart';

import '../utils/checks.dart';

void main() {
  final definition = GedcomGrammarDefinition();
  final documentParser = definition.build();
  final lineParser = definition.buildFrom(ref0(definition.line)).end();
  final levelParser = definition.buildFrom(ref0(definition.level)).end();
  final xrefParser = definition.buildFrom(ref0(definition.xref)).end();
  final tagParser = definition.buildFrom(ref0(definition.tag)).end();

  group('linter', () {
    test('GedcomGrammarDefinition passes PetitParser linter', () {
      check(linter(documentParser, excludedRules: {'Duplicate parser'}))
          .isEmpty;
    });
  });

  group('sub-rules', () {
    test('level parses non-negative integers and rejects invalid input', () {
      check(levelParser).isSuccess('0', value: 0);
      check(levelParser).isSuccess('1', value: 1);
      check(levelParser).isSuccess('12', value: 12);
      check(levelParser).isFailure('');
      check(levelParser).isFailure('-1');
      check(levelParser).isFailure('abc');
    });

    test('xref parses @ID@ and strips delimiters', () {
      check(xrefParser).isSuccess('@I1@', value: 'I1');
      check(xrefParser).isSuccess('@FAM_12@', value: 'FAM_12');
      check(xrefParser).isSuccess('@SUBM-1@', value: 'SUBM-1');
      check(xrefParser).isFailure('@@');
      check(xrefParser).isFailure('@I1');
      check(xrefParser).isFailure('I1@');
      check(xrefParser).isFailure('@I 1@');
      check(xrefParser).isFailure('@#DJULIAN@');
    });

    test('tag parses standard and custom extension tags', () {
      check(tagParser).isSuccess('INDI', value: 'INDI');
      check(tagParser).isSuccess('_UID', value: '_UID');
      check(tagParser).isSuccess('_MARNM', value: '_MARNM');
      check(tagParser).isSuccess('ADDR2', value: 'ADDR2');
      check(tagParser).isFailure('');
      check(tagParser).isFailure('@I1@');
      check(tagParser).isFailure('-TAG');
    });

    test('line parses records, values, pointers, escaping, and offsets', () {
      check(lineParser).isSuccess(
        '0 @I1@ INDI',
        value: const GedcomLine(level: 0, xref: 'I1', tag: 'INDI'),
      );
      check(lineParser).isSuccess(
        '1 NAME Ada /Lovelace/',
        value: const GedcomLine(level: 1, tag: 'NAME', value: 'Ada /Lovelace/'),
      );
      check(lineParser).isSuccess(
        '1 FAMS @F1@',
        value: const GedcomLine(level: 1, tag: 'FAMS', pointer: 'F1'),
      );
      check(lineParser).isSuccess(
        '1 FAMS @F1@   ',
        value: const GedcomLine(level: 1, tag: 'FAMS', pointer: 'F1'),
      );
      // Preserves leading space in CONC after single delimiter space.
      check(lineParser).isSuccess(
        '2 CONC  continued text',
        value: const GedcomLine(
          level: 2,
          tag: 'CONC',
          value: ' continued text',
        ),
      );
      // Escaped @@ unescapes to @ and is not treated as a pointer.
      check(lineParser).isSuccess(
        '1 EMAIL ada@@example.com',
        value: const GedcomLine(
          level: 1,
          tag: 'EMAIL',
          value: 'ada@example.com',
        ),
      );
      check(lineParser).isSuccess(
        '1 NOTE @@not_a_pointer@@',
        value: const GedcomLine(
          level: 1,
          tag: 'NOTE',
          value: '@not_a_pointer@',
        ),
      );
      check(lineParser).isSuccess(
        '1 NOTE @@',
        value: const GedcomLine(level: 1, tag: 'NOTE', value: '@'),
      );
      check(lineParser).isSuccess(
        '1 NOTE @home',
        value: const GedcomLine(level: 1, tag: 'NOTE', value: '@home'),
      );
      check(lineParser).isSuccess(
        '1 NOTE @I1@ mentioned in prose',
        value: const GedcomLine(
          level: 1,
          tag: 'NOTE',
          value: '@I1@ mentioned in prose',
        ),
      );
      // Preserves multiple leading spaces after single delimiter.
      check(lineParser).isSuccess(
        '2 CONC   two spaces',
        value: const GedcomLine(level: 2, tag: 'CONC', value: '  two spaces'),
      );
      // Unicode text in names and places.
      check(lineParser).isSuccess(
        '1 NAME Stéphane /Müller/',
        value: const GedcomLine(
          level: 1,
          tag: 'NAME',
          value: 'Stéphane /Müller/',
        ),
      );
      // Leading horizontal whitespace is tolerated.
      check(lineParser).isSuccess(
        '   2 DATE 10 DEC 1815',
        value: const GedcomLine(level: 2, tag: 'DATE', value: '10 DEC 1815'),
      );
      // Trailing horizontal whitespace on tag-only lines yields null payload.
      check(lineParser).isSuccess(
        '0 @I1@ INDI   ',
        value: const GedcomLine(level: 0, xref: 'I1', tag: 'INDI'),
      );
      check(lineParser)
          .isSuccess('2 CONT ', value: const GedcomLine(level: 2, tag: 'CONT'));
      // Calendar escapes starting with @# are values, not pointers, and
      // survive escapeValue without doubling @.
      check(lineParser).isSuccess(
        '2 DATE @#DJULIAN@',
        value: const GedcomLine(level: 2, tag: 'DATE', value: '@#DJULIAN@'),
      );
      check(
        const GedcomLine(
          level: 2,
          tag: 'DATE',
          value: '@#DJULIAN@ 4 JUL 1776',
        ).toGedcom(),
      ).equals('2 DATE @#DJULIAN@ 4 JUL 1776');
      check(
        GedcomLine.escapeValue('BET @#DJULIAN@ 1700 AND @#DGREGORIAN@ 1750'),
      ).equals('BET @#DJULIAN@ 1700 AND @#DGREGORIAN@ 1750');
      check(GedcomLine.escapeValue('ada@example.com'))
          .equals('ada@@example.com');
      check(GedcomLine.escapeValue('@not_a_pointer@'))
          .equals('@@not_a_pointer@@');
      // Rejects malformed lines.
      check(lineParser).isFailure('');
      check(lineParser).isFailure('0');
      check(lineParser).isFailure('INDI');
      check(lineParser).isFailure('0 @I1@');
    });

    test('GedcomLine tracks source offsets excluded from equality', () {
      final result = lineParser.parse('1 NAME Ada /Lovelace/').value;
      check(result.start).equals(0);
      check(result.stop).equals(21);
      check(result.isPointer).isFalse;
      check(result.toString()).equals('1 NAME Ada /Lovelace/');

      const ptrLine = GedcomLine(level: 1, tag: 'FAMS', pointer: 'F1');
      check(ptrLine.isPointer).isTrue;
      check(ptrLine.toString()).equals('1 FAMS @F1@');

      const withoutOffsets = GedcomLine(
        level: 1,
        tag: 'NAME',
        value: 'Ada /Lovelace/',
      );
      check(result).equals(withoutOffsets);
      check(result.hashCode).equals(withoutOffsets.hashCode);
      check(result.toGedcom()).equals('1 NAME Ada /Lovelace/');
    });
  });

  group('document parsing', () {
    test('handles UTF-8 BOM, mixed line endings, and blank lines', () {
      const source = '\uFEFF0 HEAD\r\n\r\n1 CHAR UTF-8\r0 TRLR\n\n';
      final doc = parseGedcom(source);
      check(doc.records).length.equals(2);
      check(doc.header?.charset).equals('UTF-8');
    });

    test('handles empty and whitespace-only input', () {
      check(parseGedcom('').records).isEmpty;
      check(parseGedcom('   \n\r\n  ').records).isEmpty;
    });

    test('throws descriptive FormatException on invalid GEDCOM syntax', () {
      check(() => parseGedcom('0 HEAD\nINVALID LINE\n0 TRLR'))
          .throws<FormatException>()
          .has('message', (e) => e.message)
          .contains('level number expected');
      check(() => parseGedcom('0 HEAD\n0 @I1@\n0 TRLR'))
          .throws<FormatException>();
    });

    test('gedcomLineParser parses lines directly', () {
      final result = gedcomLineParser.parse('0 @F1@ FAM');
      check(result).isSuccess(
        value: const GedcomLine(level: 0, xref: 'F1', tag: 'FAM'),
      );
    });
  });
}
