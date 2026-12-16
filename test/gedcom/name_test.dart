import 'package:petitparser/reflection.dart';
import 'package:petitparser_examples/gedcom.dart';
import 'package:test/scaffolding.dart';

import '../utils/checks.dart';

void main() {
  final parser = GedcomNameGrammarDefinition().build();

  group('linter', () {
    test('GedcomNameGrammarDefinition passes PetitParser linter', () {
      check(linter(parser, excludedRules: {'Duplicate parser'})).isEmpty;
    });
  });

  group('name parsing', () {
    test('parses given, surname, and suffix with slashes', () {
      final name = GedcomName.parse('Augusta Ada /Byron/ Countess of Lovelace');
      check(name.given).equals('Augusta Ada');
      check(name.surname).equals('Byron');
      check(name.suffix).equals('Countess of Lovelace');
      check(name.fullName).equals('Augusta Ada Byron Countess of Lovelace');
      check(name.toGedcom()).equals('Augusta Ada /Byron/ Countess of Lovelace');
    });

    test('parses surname-only and plain names', () {
      final surnameOnly = GedcomName.parse('/Lovelace/');
      check(surnameOnly.given).isNull;
      check(surnameOnly.surname).equals('Lovelace');
      check(surnameOnly.fullName).equals('Lovelace');
      check(surnameOnly.toGedcom()).equals('/Lovelace/');

      final plain = GedcomName.parse('John Doe');
      check(plain.given).equals('John Doe');
      check(plain.surname).isNull;
      check(plain.fullName).equals('John Doe');
      check(plain.toGedcom()).equals('John Doe');
    });

    test('handles unclosed trailing slash and empty values', () {
      final unclosed = GedcomName.parse('Ada /Lovelace');
      check(unclosed.given).equals('Ada');
      check(unclosed.surname).equals('Lovelace');

      final empty = GedcomName.parse('');
      check(empty.fullName).equals('');
    });

    test(
      'excludes source offsets from equality and formats full components',
      () {
        final a = GedcomName.parse('Ada /Lovelace/', start: 7, stop: 21);
        final b = GedcomName.parse('Ada /Lovelace/', start: 100, stop: 114);
        check(a).equals(b);
        check(a.hashCode).equals(b.hashCode);
        check(a.toString()).equals('Ada Lovelace');

        const detailed = GedcomName(
          prefix: 'Dr.',
          given: 'Johannes',
          surnamePrefix: 'van der',
          surname: 'Waals',
          suffix: 'Jr.',
          nickname: 'Jan',
          type: 'birth',
        );
        check(detailed.fullName).equals('Dr. Johannes van der Waals Jr.');
        check(detailed.toGedcom()).equals('Dr. Johannes /van der Waals/ Jr.');
      },
    );
  });
}
