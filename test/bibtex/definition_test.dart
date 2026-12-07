import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';
import 'package:petitparser_examples/bibtex.dart';
import 'package:test/scaffolding.dart';

import '../utils/checks.dart';
import 'bibtex_checks.dart';

void main() {
  final parser = BibTeXDefinition().build();

  test('linter', () {
    final definition = BibTeXDefinition();
    for (final p in [
      parser,
      bibtexNodeParser,
      definition.buildFrom(definition.entry()),
    ]) {
      check(linter(p, excludedRules: {'Duplicate parser'}, excludedTypes: {}))
          .isEmpty;
    }
  });

  group('grammar', () {
    const input =
        '@inproceedings{Reng10c,\n'
        '\tTitle = "Practical Dynamic Grammars for Dynamic Languages",\n'
        '\tAuthor = {Lukas Renggli and St\\\'ephane Ducasse and Tudor G\\^irba and Oscar Nierstrasz},\n'
        '\tMonth = jun,\n'
        '\tYear = 2010,\n'
        '\tUrl = {http://scg.unibe.ch/archive/papers/Reng10cDynamicGrammars.pdf}}';

    test('raw preserves original values', () {
      final entry = parser.parse(input).value.single as BibTeXEntry;
      check(entry).matchesEntry(
        type: 'inproceedings',
        key: 'Reng10c',
        fields: [
          BibTeXField(
            'Title',
            '"Practical Dynamic Grammars for Dynamic Languages"',
          ),
          BibTeXField(
            'Author',
            '{Lukas Renggli and St\\\'ephane Ducasse and '
                'Tudor G\\^irba and Oscar Nierstrasz}',
          ),
          BibTeXField('Month', 'jun'),
          BibTeXField('Year', '2010'),
          BibTeXField(
            'Url',
            '{http://scg.unibe.ch/archive/papers/'
                'Reng10cDynamicGrammars.pdf}',
          ),
        ],
      );
    });

    test('toString round-trips via raw', () {
      final entry = parser.parse(input).value.single;
      check(entry.toString()).equals(input);
    });

    test('README example', () {
      final result = parser.parse(r'''
@inproceedings{Reng10c,
  title = "Practical Dynamic Grammars for Dynamic Languages",
  author = "Lukas Renggli and Stéphane Ducasse and Tudor Gîrba and Oscar Nierstrasz",
  year = 2010
}''');
      check(result).isA<Success>();
      final entry = result.value.whereType<BibTeXEntry>().single;
      check(entry.key).equals('Reng10c');
      check(entry.type).equals('inproceedings');
      check(entry.fields).deepEquals([
        BibTeXField(
          'title',
          '"Practical Dynamic Grammars for Dynamic Languages"',
        ),
        BibTeXField(
          'author',
          '"Lukas Renggli and Stéphane Ducasse and Tudor Gîrba and Oscar Nierstrasz"',
        ),
        BibTeXField('year', '2010'),
      ]);
      check(entry['title'])
          .equals('Practical Dynamic Grammars for Dynamic Languages');
      check(entry['author']).equals(
        'Lukas Renggli and Stéphane Ducasse and Tudor Gîrba and Oscar Nierstrasz',
      );
      check(entry['year']).equals('2010');
      check(entry.getField('title')?.value)
          .equals('Practical Dynamic Grammars for Dynamic Languages');
      check(entry.getField('author')?.value).equals(
        'Lukas Renggli and Stéphane Ducasse and Tudor Gîrba and Oscar Nierstrasz',
      );
      check(entry.getField('year')?.value).equals('2010');
    });

    test('entry type supports uppercase and mixed case', () {
      final entry =
          parser.parse('@ARTICLE{k1, title = "A"}').value.single as BibTeXEntry;
      check(entry.type).equals('ARTICLE');
      check(entry.key).equals('k1');
      check(entry['title']).equals('A');
    });

    test('entry type starting with directive prefix parses as entry', () {
      final entry =
          parser.parse('@commentary{c1, title = "Note"}').value.single
              as BibTeXEntry;
      check(entry.type).equals('commentary');
      check(entry.key).equals('c1');
      check(entry['title']).equals('Note');
    });

    test('macro names with underscores, hyphens, and ampersands', () {
      const source =
          '@article{a1,\n'
          '\tjournal = TOG_SIGGRAPHASIA,\n'
          '\tvenue = CG&A,\n'
          '\tpublisher = dagstuhl-lzi}';
      final entry = parser.parse(source).value.single as BibTeXEntry;
      check(entry['journal']).equals('TOG_SIGGRAPHASIA');
      check(entry['venue']).equals('CG&A');
      check(entry['publisher']).equals('dagstuhl-lzi');
      check(entry.toString()).equals(source);
    });

    test('string concatenation with # preserves raw value', () {
      const source =
          '@incollection{AarKorMic2005,\n'
          '\tauthor = Aarts #and# Korst_JHM #and# {Last, First},\n'
          '\tnote = {Supervised by } # Knowles}';
      final entry = parser.parse(source).value.single as BibTeXEntry;
      check(entry.getField('author')?.rawValue)
          .equals('Aarts #and# Korst_JHM #and# {Last, First}');
      check(entry.getField('note')?.rawValue)
          .equals('{Supervised by } # Knowles');
      check(entry.toString()).equals(source);
    });

    test('citation keys with + and | parse cleanly', () {
      const source =
          '@article{Mattausch:2015:CHC+RT, year = 2015}\n'
          '@inproceedings{Plachetka:1998:POV||RAY, year = 1998}';
      final entries = parser.parse(source).value.whereType<BibTeXEntry>();
      check(entries.map((e) => e.key))
          .deepEquals(['Mattausch:2015:CHC+RT', 'Plachetka:1998:POV||RAY']);
    });
  });

  group('dashes in grammar', () {
    test('raw preserves --', () {
      final entry =
          parser.parse('@article{foo, pages = {10--20}}').value.single
              as BibTeXEntry;
      check(entry.getField('pages')).equals(BibTeXField('pages', '{10--20}'));
      check(entry.getField('pages')?.rawKey).equals('pages');
      check(entry.getField('pages')?.rawValue).equals('{10--20}');
    });

    test('raw preserves ---', () {
      final entry =
          parser.parse('@article{foo, title = {A---B}}').value.single
              as BibTeXEntry;
      check(entry.getField('title')).equals(BibTeXField('title', '{A---B}'));
      check(entry.getField('title')?.rawKey).equals('title');
      check(entry.getField('title')?.rawValue).equals('{A---B}');
    });

    test('single hyphens are preserved', () {
      final entry =
          parser.parse('@article{foo, note = {well-known}}').value.single
              as BibTeXEntry;
      check(entry.getField('note')).equals(BibTeXField('note', '{well-known}'));
      check(entry.getField('note')?.rawKey).equals('note');
      check(entry.getField('note')?.rawValue).equals('{well-known}');
    });
  });

  group('directives, comments, and interstitial content', () {
    test('TeX-style percent comments before, between, and after entries', () {
      const input = '''
%%%%% File Header Comment %%%%%
% Another line of comment
@article{a1,
  title = "Paper 1"
}
% Comment between entries
%%%%% Section 2 %%%%%
@book{b1,
  title = "Book 1",
}
% Trailing comment at EOF without newline''';
      final nodes = parser.parse(input).value;
      check(nodes).deepEquals([
        const BibTeXComment('%%%%% File Header Comment %%%%%'),
        const BibTeXComment('% Another line of comment'),
        BibTeXEntry(
          type: 'article',
          key: 'a1',
          fields: [BibTeXField('title', '"Paper 1"')],
        ),
        const BibTeXComment('% Comment between entries'),
        const BibTeXComment('%%%%% Section 2 %%%%%'),
        BibTeXEntry(
          type: 'book',
          key: 'b1',
          fields: [BibTeXField('title', '"Book 1"')],
        ),
        const BibTeXComment('% Trailing comment at EOF without newline'),
      ]);
    });

    test('@comment, @string, and @preamble directives produce typed nodes', () {
      const input = '''
@comment{This is an unstructured freeform comment without key}
@string{aij = "Artificial Intelligence"}
@STRING(tcs = {Theoretical Computer Science})
@article{k1, title = "Title 1"}
@comment(Another comment enclosed in parentheses)
@preamble{"LaTeX preamble"}
@PREAMBLE(Parens preamble)
@COMMENT{Uppercase comment}
@book{k2, title = "Title 2"}
''';
      final nodes = parser.parse(input).value;
      check(nodes).deepEquals([
        const BibTeXComment(
          '@comment{This is an unstructured freeform comment without key}',
        ),
        BibTeXString(BibTeXField('aij', '"Artificial Intelligence"')),
        BibTeXString(BibTeXField('tcs', '{Theoretical Computer Science}')),
        BibTeXEntry(
          type: 'article',
          key: 'k1',
          fields: [BibTeXField('title', '"Title 1"')],
        ),
        const BibTeXComment(
          '@comment(Another comment enclosed in parentheses)',
        ),
        const BibTeXPreamble('"LaTeX preamble"'),
        const BibTeXPreamble('Parens preamble'),
        const BibTeXComment('@COMMENT{Uppercase comment}'),
        BibTeXEntry(
          type: 'book',
          key: 'k2',
          fields: [BibTeXField('title', '"Title 2"')],
        ),
      ]);
    });

    test('empty and whitespace-only input yields empty list', () {
      check(parser.parse('').value).isEmpty;
      check(parser.parse('   \n\t  \r\n  ').value).isEmpty;
    });

    test('comment-only input yields comment nodes', () {
      check(parser.parse('% only comments\n% another line\n').value)
          .deepEquals([
            const BibTeXComment('% only comments'),
            const BibTeXComment('% another line'),
          ]);
      check(parser.parse('@comment{just a comment}').value)
          .deepEquals([const BibTeXComment('@comment{just a comment}')]);
      check(parser.parse('@comment(parenthesized)').value)
          .deepEquals([const BibTeXComment('@comment(parenthesized)')]);
    });

    test('entries with trailing commas in fields', () {
      const input = '''
@article{trailing1,
  author = "Someone",
  title = "Something",
  year = 2024,
}
''';
      final entry = parser.parse(input).value.single as BibTeXEntry;
      check(entry.key).equals('trailing1');
      check(entry.fields).length.equals(3);
      check(entry['year']).equals('2024');
      check(entry.getField('year')?.value).equals('2024');
    });

    test('entries with no fields', () {
      final e1 = parser.parse('@misc{empty1,}').value.single as BibTeXEntry;
      final e2 = parser.parse('@misc{empty2}').value.single as BibTeXEntry;
      check(e1.key).equals('empty1');
      check(e2.key).equals('empty2');
      check(e1.fields).isEmpty;
      check(e2.fields).isEmpty;
    });

    test('arbitrary preamble text outside entries becomes BibTeXComment', () {
      const input = '''
This is some arbitrary preamble text written at the top of the file.
BibTeX ignores all text outside entries.

@misc{k1, title = "First"}

And here is some text between entries explaining things.

@misc{k2, title = "Second"}

End of bibliography notes.
''';
      final nodes = parser.parse(input).value;
      check(nodes).length.equals(6);
      check(nodes[0]).isA<BibTeXComment>();
      check(nodes[1]).isA<BibTeXComment>();
      check(nodes[2]).isA<BibTeXEntry>().key.equals('k1');
      check(nodes[3]).isA<BibTeXComment>();
      check(nodes[4]).isA<BibTeXEntry>().key.equals('k2');
      check(nodes[5]).isA<BibTeXComment>();
    });
  });

  group('failures', () {
    test('incomplete entry', () {
      check(parser).isFailure('@');
      check(parser).isFailure('@article');
      check(parser).isFailure('@article{');
      check(parser).isFailure('@article{foo,');
    });

    test('missing closing brace', () {
      check(parser).isFailure('@article{foo, bar = "baz"');
    });

    test('invalid type or key', () {
      check(parser).isFailure('@123{foo,}');
      check(parser).isFailure('@article{, bar = "baz"}');
    });

    test('unterminated string', () {
      check(parser).isFailure('@article{foo, bar = "baz}');
      check(parser).isFailure('@article{foo, bar = {baz}');
    });

    test('invalid or incomplete directives', () {
      check(parser).isFailure('@string{bad}');
      check(parser).isFailure('@preamble{unclosed');
      check(parser).isFailure('@comment{unclosed');
    });
  });
}
