import 'dart:async';
import 'dart:io';

import 'package:petitparser/petitparser.dart';
import 'package:petitparser/stream.dart';
import 'package:petitparser_examples/bibtex.dart';
import 'package:test/scaffolding.dart';

import 'bibtex_checks.dart';

/// Synthetic hermetic BibTeX fixture containing diverse entry types, field
/// formats, directives, LaTeX escapes, and nested braces.
const syntheticBibTeX = r'''
@article{Knuth1984,
	author = {Donald E. Knuth},
	title = {Literate Programming},
	journal = {The Computer Journal},
	volume = {27},
	number = {2},
	pages = {97--111},
	year = 1984,
	month = may,
	url = {https://doi.org/10.1093/comjnl/27.2.97}
}

@book{Abelson1996,
	author = "Harold Abelson and Gerald Jay Sussman",
	title = "Structure and Interpretation of Computer Programs",
	publisher = "MIT Press",
	year = "1996",
	address = "Cambridge, MA",
	isbn = "0-262-01153-0"
}

@inproceedings{Reng10c,
	title = "Practical Dynamic Grammars for Dynamic Languages",
	author = {Lukas Renggli and St\'ephane Ducasse and Tudor G\^irba and Oscar Nierstrasz},
	booktitle = "Proceedings of the 9th International Conference on Dynamic Languages",
	series = {ICDL '10},
	pages = {1---10},
	year = 2010,
	publisher = {ACM}
}

@misc{Renggli2024,
	author = {Lukas Renggli},
	title = {PetitParser: Dynamic Grammars for Dart},
	howpublished = {https://github.com/petitparser/dart-petitparser},
	year = 2024,
	note = {well-known}
}

@techreport{Steele1980,
	author = {Guy L. {Steele} Jr.},
	title = {The Definition and Implementation of a Computer Programming Language Based on Constraints},
	institution = {MIT AI Lab},
	number = {AI-TR-595},
	year = 1980
}

@phdthesis{Fielding2000,
	author = {Roy Thomas Fielding},
	title = {Architectural Styles and the Design of Network-based Software Architectures},
	school = {University of California, Irvine},
	year = 2000
}

@mastersthesis{Shannon1938,
	author = {Claude E. Shannon},
	title = {A Symbolic Analysis of Relay and Switching Circuits},
	school = {Massachusetts Institute of Technology},
	year = 1938
}

@proceedings{PLDI1990,
	title = {Proceedings of the ACM SIGPLAN Conference on Programming Language Design and Implementation},
	editor = {John Backus},
	year = 1990,
	publisher = {ACM}
}

@manual{DartSpec2023,
	title = {Dart Programming Language Specification},
	organization = {Google Inc.},
	edition = {7th},
	year = 2023
}

@comment{Synthetic comment for hermetic test verification}

@string{StrACM = {Association for Computing Machinery}}

@preamble{"Maintained hermetically for PetitParserExamples test suite"}
''';

const realWorldFixture = r'''
%%%%% Actual bibliography entries.
% See README.md before adding entries.
@Misc{abadi-et-al-misc2015,
  author =       "Mart{\'i}n Abadi and Ashish Agarwal and Jeffrey Dean",
  title =        "{TensorFlow}: Large-Scale Machine Learning on Heterogeneous Systems",
  howpublished = "\url{https://tensorflow.org/}",
  year =         "2015"
}

@InProceedings{abbe-et-al-neurips2024,
  author =       "Emmanuel Abbe and Samy Bengio",
  title =        "How Far Can Transformers Reason?",
  crossref =     "neurips2024",
  pages =        "27850--27895"
}

@Article{aljazzar-leue-aij2011,
  author =       "Husain Aljazzar and Stefan Leue",
  title =        "K*: A Heuristic Search Algorithm for Finding the K Shortest Paths",
  journal =      aij,
  year =         "2011",
  volume =       "175",
  number =       "18",
  pages =        "2129--2154",
}
''';

void main() {
  final documentParser = BibTeXDefinition().build();

  group('nodeParser', () {
    test('parses a single entry', () {
      final result = nodeParser.parse('@article{k1, title = "Hello"}');
      check(result).isA<Success>();
      final entry = result.value as BibTeXEntry;
      check(entry.key).equals('k1');
      check(entry['title']).equals('Hello');
    });
  });

  group('streaming and progressive iteration', () {
    const input = '''
% Header
@article{e1, title = "First"}
% Middle
@string{s1 = "Macro"}
@book{e2, title = "Second"}
@preamble{"Preamble"}
% Tail
@misc{e3, title = "Third"}
''';

    test('parseStream emits all node types progressively', () async {
      final nodes = <BibTeXNode>[];
      await for (final node in nodeParser.parseStream(input)) {
        nodes.add(node);
      }
      check(nodes).length.equals(8);
      check(nodes[0]).isA<BibTeXComment>();
      check(nodes[1]).isA<BibTeXEntry>().key.equals('e1');
      check(nodes[2]).isA<BibTeXComment>();
      check(nodes[3]).isA<BibTeXString>();
      check(nodes[4]).isA<BibTeXEntry>().key.equals('e2');
      check(nodes[5]).isA<BibTeXPreamble>();
      check(nodes[6]).isA<BibTeXComment>();
      check(nodes[7]).isA<BibTeXEntry>().key.equals('e3');
      check(nodes.whereType<BibTeXEntry>().map((e) => e.key))
          .deepEquals(['e1', 'e2', 'e3']);
    });

    test('parseIterable provides synchronous lazy iterable of all nodes', () {
      final nodes = nodeParser.parseIterable(input).toList();
      check(nodes).length.equals(8);
      check(nodes.whereType<BibTeXEntry>().map((e) => e.key))
          .deepEquals(['e1', 'e2', 'e3']);
    });

    test(
      'parseStreamChunks processes chunked stream across boundaries',
      () async {
        final chunks = Stream.fromIterable([
          '% Header comment\n@art',
          'icle{c1, tit',
          'le = "Chunked',
          ' Entry"}\n\n% Mid\n@book',
          '{c2, title = "Second Chunked"}\n',
        ]);
        final nodes = await nodeParser.parseStreamChunks(chunks).toList();
        final entries = nodes.whereType<BibTeXEntry>().toList();
        check(entries).length.equals(2);
        check(entries[0].key).equals('c1');
        check(entries[0]['title']).equals('Chunked Entry');
        check(entries[1].key).equals('c2');
        check(entries[1]['title']).equals('Second Chunked');
      },
    );

    test(
      'parseWith emits all node types progressively before stream close',
      () async {
        final controller = StreamController<String>();
        final emitted = <BibTeXNode>[];
        final subscription = controller.stream
            .parseWith(nodeParser)
            .listen(emitted.add);

        controller.add(
          '% Header with email contact@example.com\n@string{aij = "AIJ"}\n',
        );
        await pumpEventQueue();
        check(emitted).deepEquals([
          const BibTeXComment('% Header with email contact@example.com'),
          BibTeXString(BibTeXField('aij', '"AIJ"')),
        ]);

        controller.add('@preamble{"P"}\n@article{c1, title = {First}}\n');
        await pumpEventQueue();
        check(emitted).length.equals(4);
        check(emitted[2]).equals(const BibTeXPreamble('"P"'));
        check(emitted[3]).isA<BibTeXEntry>().key.equals('c1');

        controller.add('@comment');
        await pumpEventQueue();
        check(emitted).length.equals(4);

        controller.add('{Freeform comment}\n@article{c2, title = {Second}}\n');
        await pumpEventQueue();
        check(emitted).length.equals(6);
        check(emitted[4])
            .equals(const BibTeXComment('@comment{Freeform comment}'));
        check(emitted[5]).isA<BibTeXEntry>().key.equals('c2');

        await controller.close();
        await subscription.cancel();
      },
    );

    test('parseStreamChunks handles empty stream', () async {
      final nodes = await nodeParser
          .parseStreamChunks(const Stream.empty())
          .toList();
      check(nodes).isEmpty;
    });

    test(
      'parseIterable and parseStreamChunks report malformed @ via onError',
      () async {
        const malformed =
            '@123{foo,}\n@article{k1, title = {Ok}}\n@article{, bad}\n';
        final syncErrors = <Failure>[];
        final syncEntries = nodeParser
            .parseIterable(malformed, onError: syncErrors.add)
            .whereType<BibTeXEntry>()
            .toList();
        check(syncEntries.map((e) => e.key)).deepEquals(['k1']);
        check(syncErrors).isNotEmpty;

        final chunkErrors = <Failure>[];
        final chunkEntries =
            await Stream.fromIterable([
                  '@123{foo,}\n',
                  '@article{k1, title = {Ok}}\n',
                  '@article{, bad}\n',
                ])
                .parseWith(nodeParser, onError: chunkErrors.add)
                .where((n) => n is BibTeXEntry)
                .cast<BibTeXEntry>()
                .toList();
        check(chunkEntries.map((e) => e.key)).deepEquals(['k1']);
        check(chunkErrors).isNotEmpty;
      },
    );

    test(
      'parseWith recovers from @string, @@, @word, and split @comment',
      () async {
        final chunks = Stream.fromIterable([
          '@string{aij = "Artificial Intelligence"}\n',
          '@@article{k0, title = {Nested @}}\n',
          '@foo\n@article{k1, title = {First}}\n',
          '@comment',
          '(Parens comment)\n',
          '@comment',
          '{Freeform comment}\n@article{k2, title = {Second}}\n',
        ]);
        final entries = await chunks
            .parseWith(nodeParser, onError: (_) {})
            .where((n) => n is BibTeXEntry)
            .cast<BibTeXEntry>()
            .toList();
        check(entries.map((e) => e.key)).deepEquals(['k0', 'k1', 'k2']);
      },
    );

    test('parseStreamChunks handles 1-character chunk splits', () async {
      const mixed =
          '% Note: author@example.com\n'
          'Some prose\n'
          '@string{aij = "Artificial Intelligence"}\n'
          '@preamble{"Maintained"}\n'
          '@comment{Freeform comment}\n'
          '@comment(Parens comment)\n'
          '@article{k1, title = {First}}\n';
      final chunks = Stream.fromIterable([
        for (var i = 0; i < mixed.length; i++) mixed[i],
      ]);
      final nodes = await nodeParser
          .parseStreamChunks(chunks, onError: (_) {})
          .toList();
      check(nodes).length.equals(7);
      check(nodes[0]).equals(const BibTeXComment('% Note: author@example.com'));
      check(nodes[1]).equals(const BibTeXComment('Some prose'));
      check(
        nodes[2],
      ).equals(BibTeXString(BibTeXField('aij', '"Artificial Intelligence"')));
      check(nodes[3]).equals(const BibTeXPreamble('"Maintained"'));
      check(nodes[4]).equals(const BibTeXComment('@comment{Freeform comment}'));
      check(nodes[5]).equals(const BibTeXComment('@comment(Parens comment)'));
      check(nodes[6]).isA<BibTeXEntry>().key.equals('k1');
    });
  });

  group('hermetic synthetic bibtex', () {
    late final List<BibTeXNode> nodes;
    late final List<BibTeXEntry> entries;
    setUpAll(() {
      nodes = nodeParser.parseIterable(syntheticBibTeX).toList();
      entries = nodes.whereType<BibTeXEntry>().toList();
    });

    test('parses all node and entry types', () {
      check(nodes).length.equals(12);
      check(entries).length.equals(9);
      check(nodes.whereType<BibTeXComment>()).length.equals(1);
      check(nodes.whereType<BibTeXString>()).length.equals(1);
      check(nodes.whereType<BibTeXPreamble>()).length.equals(1);

      final types = entries.map((e) => e.type).toSet();
      for (final expectedType in [
        'article',
        'book',
        'inproceedings',
        'misc',
        'techreport',
        'phdthesis',
        'mastersthesis',
        'proceedings',
        'manual',
      ]) {
        check(types).contains(expectedType);
      }
    });

    test('author filtering matches expected count', () {
      final renggliEntries = entries.where(
        (entry) =>
            entry.getField('author')?.rawValue.contains('Renggli') ?? false,
      );
      check(renggliEntries).length.equals(2);
    });

    test('field normalization across entries', () {
      final reng10c = entries.firstWhere((e) => e.key == 'Reng10c');
      check(reng10c['author']).equals(
        'Lukas Renggli and Stéphane Ducasse and Tudor Gîrba and Oscar Nierstrasz',
      );
      check(reng10c['pages']).equals('1\u201410');

      final knuth = entries.firstWhere((e) => e.key == 'Knuth1984');
      check(knuth['pages']).equals('97\u2013111');
      check(knuth['author']).equals('Donald E. Knuth');

      final misc = entries.firstWhere((e) => e.key == 'Renggli2024');
      check(misc['note']).equals('well-known');
    });

    test('round-trip via raw toString()', () {
      for (final node in nodes) {
        final parsed = documentParser.parse(node.toString()).value.single;
        check(parsed).equals(node);
      }
    });
  });

  group('real-world literatur.bib pattern', () {
    test('parses full fixture with comments and trailing commas', () {
      final entries = nodeParser
          .parseIterable(realWorldFixture)
          .whereType<BibTeXEntry>()
          .toList();
      check(entries).length.equals(3);
      check(entries[0].key).equals('abadi-et-al-misc2015');
      check(entries[0]['author'])
          .equals('Martín Abadi and Ashish Agarwal and Jeffrey Dean');
      check(entries[0].getField('author')?.value)
          .equals('Martín Abadi and Ashish Agarwal and Jeffrey Dean');
      check(entries[0]['title']).equals(
        'TensorFlow: Large-Scale Machine Learning on Heterogeneous Systems',
      );
      check(entries[0].getField('title')?.value).equals(
        'TensorFlow: Large-Scale Machine Learning on Heterogeneous Systems',
      );

      check(entries[1].key).equals('abbe-et-al-neurips2024');
      check(entries[1]['pages']).equals('27850\u201327895');
      check(entries[1].getField('pages')?.value).equals('27850\u201327895');

      check(entries[2].key).equals('aljazzar-leue-aij2011');
      check(entries[2].getField('pages')?.value).equals('2129\u20132154');
      check(entries[2].getField('journal')?.rawValue).equals('aij');
      check(entries[2]['pages']).equals('2129\u20132154');
      check(entries[2].getRaw('journal')).equals('aij');
    });

    test('streams real-world fixture', () async {
      final streamed = await nodeParser
          .parseStream(realWorldFixture)
          .where((n) => n is BibTeXEntry)
          .cast<BibTeXEntry>()
          .toList();
      check(streamed).length.equals(3);
      check(streamed[2].key).equals('aljazzar-leue-aij2011');
    });

    test('parses full /tmp/literatur.bib if present', () {
      final file = File('/tmp/literatur.bib');
      if (!file.existsSync()) return;
      final entries = nodeParser
          .parseIterable(file.readAsStringSync(), onError: (_) {})
          .whereType<BibTeXEntry>()
          .toList();
      check(entries).length.equals(2304);
    }, testOn: 'vm');
  });

  group('web application examples configuration', () {
    test('web/bibtex/bibtex.html declares valid example buttons', () {
      final file = File('web/bibtex/bibtex.html');
      if (!file.existsSync()) return;
      final html = file.readAsStringSync();
      check(html).contains('class="examples-bar"');
      check(html).contains(
        'data-url="https://raw.githubusercontent.com/scgbern/scgbib/main/scg.bib"',
      );
      check(html).contains(
        'data-url="https://raw.githubusercontent.com/aibasel/bib/refs/heads/main/literatur.bib"',
      );
      check(html).contains(
        'data-url="https://raw.githubusercontent.com/wkjarosz/rendering-bib/master/rendering-bibtex.bib"',
      );
      check(html).contains(
        'data-url="https://raw.githubusercontent.com/OMR-Research/omr-research.github.io/master/OMR-Research.bib"',
      );
      check(html).contains(
        'data-url="https://raw.githubusercontent.com/iridia-ulb/references/master/biblio.bib"',
      );
    }, testOn: 'vm');
  });
}
