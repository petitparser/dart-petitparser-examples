import 'package:checks/checks.dart';
import 'package:petitparser_examples/bibtex.dart';
import 'package:test/scaffolding.dart';

void main() {
  final documentParser = BibTeXDefinition().build();

  group('BibTeXEntry', () {
    test('basic properties', () {
      final entry = BibTeXEntry(
        type: 'article',
        key: 'knuth1984',
        fields: [BibTeXField('title', '{Literate Programming}')],
      );
      check(entry.type).equals('article');
      check(entry.key).equals('knuth1984');
      check(entry.fields).length.equals(1);
      check(entry.fields.first.key).equals('title');
    });

    test('default empty fields', () {
      const entry = BibTeXEntry(type: 'misc', key: 'empty');
      check(entry.type).equals('misc');
      check(entry.key).equals('empty');
      check(entry.fields).isEmpty;
    });

    test('lookup methods on parsed entry', () {
      final entry =
          bibtexNodeParser
                  .parse('@article{k, Title = {My Title}, author = "Me"}')
                  .value
              as BibTeXEntry;
      check(entry['Title']).equals('My Title');
      check(entry['title']).equals('My Title');
      check(entry['AUTHOR']).equals('Me');
      check(entry.getField('title')?.rawKey).equals('Title');
      check(entry.getField('title')?.rawValue).equals('{My Title}');
      check(entry.getField('title')?.key).equals('title');
      check(entry.getField('title')?.value).equals('My Title');
      check(entry.getField('Author')?.value).equals('Me');
      check(entry.getField('unknown')).isNull;
      check(entry.getRaw('title')).equals('{My Title}');
      check(entry.getRaw('unknown')).isNull;
      check(entry.containsField('title')).isTrue;
      check(entry.containsField('author')).isTrue;
      check(entry.containsField('unknown')).isFalse;
    });

    test('normalized fields from parsed entry', () {
      const input =
          '@inproceedings{Reng10c,\n'
          '\tTitle = "Practical Dynamic Grammars for Dynamic Languages",\n'
          '\tAuthor = {Lukas Renggli and St\\\'ephane Ducasse and Tudor G\\^irba and Oscar Nierstrasz},\n'
          '\tMonth = jun,\n'
          '\tYear = 2010,\n'
          '\tUrl = {http://scg.unibe.ch/archive/papers/Reng10cDynamicGrammars.pdf}}';
      final entry = bibtexNodeParser.parse(input).value as BibTeXEntry;
      check(entry['title'])
          .equals('Practical Dynamic Grammars for Dynamic Languages');
      check(entry['author']).equals(
        'Lukas Renggli and Stéphane Ducasse and Tudor Gîrba and Oscar Nierstrasz',
      );
      check(entry['month']).equals('jun');
      check(entry['year']).equals('2010');
      check(
        entry['url'],
      ).equals('http://scg.unibe.ch/archive/papers/Reng10cDynamicGrammars.pdf');
      check(entry.getField('title')?.value)
          .equals('Practical Dynamic Grammars for Dynamic Languages');
      check(entry.getField('title')?.key).equals('title');
    });

    test('toString formatting', () {
      final entry = BibTeXEntry(
        type: 'misc',
        key: 'k1',
        fields: [
          BibTeXField('author', 'John Doe'),
          BibTeXField('year', '2024'),
        ],
      );
      check(entry.toString())
          .equals('@misc{k1,\n\tauthor = John Doe,\n\tyear = 2024}');
    });

    test('equality and hashCode', () {
      final e1 = BibTeXEntry(
        type: 'article',
        key: 'k1',
        fields: [BibTeXField('title', 'T1')],
      );
      final e2 = BibTeXEntry(
        type: 'article',
        key: 'k1',
        fields: [BibTeXField('title', 'T1')],
      );
      final e3 = BibTeXEntry(
        type: 'book',
        key: 'k1',
        fields: [BibTeXField('title', 'T1')],
      );
      final e4 = BibTeXEntry(
        type: 'article',
        key: 'k2',
        fields: [BibTeXField('title', 'T1')],
      );
      final e5 = BibTeXEntry(
        type: 'article',
        key: 'k1',
        fields: [BibTeXField('title', 'T2')],
      );
      check(e1).equals(e2);
      check(e1.hashCode).equals(e2.hashCode);
      check(e1).not(Condition.it()..equals(e3));
      check(e1).not(Condition.it()..equals(e4));
      check(e1).not(Condition.it()..equals(e5));
    });

    test('parsed entry fields list is unmodifiable', () {
      final entry =
          documentParser.parse('@article{k, title = "T"}').value.single
              as BibTeXEntry;
      check(() => entry.fields.add(BibTeXField('year', '2026')))
          .throws<UnsupportedError>();
    });
  });

  group('BibTeXString', () {
    test('properties, toString, equality, and round-trip', () {
      final s1 = BibTeXString(BibTeXField('aij', '"Artificial Intelligence"'));
      final s2 = BibTeXString(BibTeXField('aij', '"Artificial Intelligence"'));
      final s3 = BibTeXString(
        BibTeXField('other', '"Artificial Intelligence"'),
      );
      check(s1.field.key).equals('aij');
      check(s1.field.value).equals('Artificial Intelligence');
      check(s1.toString()).equals('@string{aij = "Artificial Intelligence"}');
      check(s1).equals(s2);
      check(s1.hashCode).equals(s2.hashCode);
      check(s1).not(Condition.it()..equals(s3));
      check(documentParser.parse(s1.toString()).value.single).equals(s1);
    });
  });

  group('BibTeXPreamble', () {
    test('properties, toString, equality, and round-trip', () {
      const p1 = BibTeXPreamble('"Maintained hermetically"');
      const p2 = BibTeXPreamble('"Maintained hermetically"');
      const p3 = BibTeXPreamble('"Other"');
      check(p1.value).equals('"Maintained hermetically"');
      check(p1.toString()).equals('@preamble{"Maintained hermetically"}');
      check(p1).equals(p2);
      check(p1.hashCode).equals(p2.hashCode);
      check(p1).not(Condition.it()..equals(p3));
      check(documentParser.parse(p1.toString()).value.single).equals(p1);
    });
  });

  group('BibTeXComment', () {
    test('properties, toString, equality, and round-trip', () {
      const c1 = BibTeXComment('% Hello');
      const c2 = BibTeXComment('% Hello');
      const c3 = BibTeXComment('@comment{Other}');
      check(c1.text).equals('% Hello');
      check(c1.toString()).equals('% Hello');
      check(c1).equals(c2);
      check(c1.hashCode).equals(c2.hashCode);
      check(c1).not(Condition.it()..equals(c3));
      check(documentParser.parse(c1.toString()).value.single).equals(c1);
      check(documentParser.parse(c3.toString()).value.single).equals(c3);
    });
  });
}
