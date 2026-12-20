import 'dart:io';

import 'package:checks/checks.dart';
import 'package:petitparser_examples/dart.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('importDartGrammar', () {
    test('imports real repository JsonDefinition', () {
      final source = File('lib/src/json/definition.dart').readAsStringSync();
      final model = importDartGrammar(source);
      check(model.name).equals('Json');
      check(model.ruleByName('start')).isNotNull();
      check(model.ruleByName('object')).isNotNull();
      check(model.ruleByName('array')).isNotNull();
      check(model.ruleByName('numberToken')).isNotNull();
      check(model.diagnostics.any((d) => d.severity == DiagnosticSeverity.info))
          .isTrue;
      check(
        model.diagnostics.any((d) => d.severity == DiagnosticSeverity.warning),
      ).isTrue;

      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, '{"a": [1, true, null]}').succeeded).isTrue;
    });

    test('translates ExpressionBuilder into precedence-tiered rules', () {
      const source = '''
class CalcDefinition extends GrammarDefinition<num> {
  @override
  Parser<num> start() {
    final builder = ExpressionBuilder<num>();
    builder
      ..primitive(digit().plusString().trim())
      ..wrapper(char('(').trim(), char(')').trim(), (_, v, _) => v);
    builder.group()
      ..right(char('^').trim(), (a, _, b) => a);
    builder.group()
      ..prefix(char('-').trim(), (_, a) => -a);
    builder.group()
      ..left(char('*').trim(), (a, _, b) => a * b)
      ..left(char('/').trim(), (a, _, b) => a / b);
    builder.group()
      ..left(char('+').trim(), (a, _, b) => a + b)
      ..left(char('-').trim(), (a, _, b) => a - b);
    return builder.build().end();
  }
}
''';
      final model = importDartGrammar(source);
      check(model.name).equals('Calc');
      check(model.rules.length).isGreaterThan(4);
      check(model.ruleByName('start')).isNotNull();
      check(model.ruleByName('start_primitive')).isNotNull();

      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, '1 + 2 * (3 - 4)').succeeded).isTrue;
      // Asymmetric lower-precedence prefix on RHS of higher-precedence infix:
      check(runPlayground(compiled, '2 ^ -3').succeeded).isTrue;
      check(runPlayground(compiled, '2 ^ -2 ^ 3').succeeded).isTrue;
    });

    test('supports ExpressionBuilder and group() cascade initializers and patternIgnoreCase', () {
      const source = '''
class CascadeBuilderDefinition extends GrammarDefinition<Object?> {
  @override
  Parser<Object?> start() {
    final builder = ExpressionBuilder<Object?>()
      ..primitive(patternIgnoreCase('a-f').plusString().trim())
      ..wrapper(char('(').trim(), char(')').trim(), (_, v, _) => v);
    final mul = builder.group()
      ..left(char('*').trim(), (a, _, b) => [a, b])
      ..postfix(char('!').trim(), (a, _) => a);
    final add = builder.group()
      ..prefix(char('-').trim(), (_, a) => a)
      ..left(char('+').trim(), (a, _, b) => [a, b]);
    return builder.build().end();
  }
}
''';
      final model = importDartGrammar(source);
      check(
        model.diagnostics.where((d) => d.severity != DiagnosticSeverity.info),
      ).isEmpty;
      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, 'aB! * cd + -EF').succeeded).isTrue;
      check(runPlayground(compiled, 'xyz').succeeded).isFalse;
    });

    test('imports multi-file grammars via importDartGrammarFiles', () {
      final model = importDartGrammarFiles([
        File('lib/src/markdown/grammar.dart').readAsStringSync(),
        File('lib/src/markdown/grammar/lexical.dart').readAsStringSync(),
        File('lib/src/markdown/grammar/inlines.dart').readAsStringSync(),
        File('lib/src/markdown/grammar/blocks.dart').readAsStringSync(),
      ]);
      check(model.name).equals('MarkdownGrammar');
      check(
        model.diagnostics.where((d) => d.severity != DiagnosticSeverity.info),
      ).isEmpty;
      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, '# Heading\n\nParagraph.\n').succeeded)
          .isTrue;
    });

    test('reports error on invalid Dart syntax or empty class', () {
      final bad = importDartGrammar('class {{{');
      check(bad.rules).isEmpty;
      check(bad.diagnostics.first.severity).equals(DiagnosticSeverity.error);

      final empty = importDartGrammar('class Empty {}');
      check(empty.rules).isEmpty;
      check(empty.diagnostics.first.severity).equals(DiagnosticSeverity.error);
    });
  });

  group('PetitParserExamples out-of-the-box Dart import', () {
    final cases = <(String, List<String>, String, int)>[
      (
        'BibTeX',
        ['lib/src/bibtex/definition.dart'],
        '@article{knuth84, author = "Knuth", title = {TeX}}',
        0,
      ),
      (
        'BibTeX LaTeX decoder',
        ['lib/src/bibtex/normalize.dart'],
        r'D\"{o}derlein -- \emph{TeX} &mdash;',
        0,
      ),
      (
        'JSON (standalone)',
        ['lib/src/json/definition.dart'],
        '{"a": [1, true, null, "hi"]}',
        1,
      ),
      (
        'JSON (with encoding)',
        ['lib/src/json/encoding.dart', 'lib/src/json/definition.dart'],
        r'{"a": [1, true, null, "hi\n"]}',
        0,
      ),
      ('Lisp', ['lib/src/lisp/parser.dart'], '(define (square x) (* x x))', 0),
      ('Math', ['lib/src/math/parser.dart'], '3 * (x + 2) ^ -2', 0),
      (
        'Pascal',
        ['lib/src/pascal/parser.dart'],
        'program Hello; begin x := 1 + 2 end.',
        0,
      ),
      (
        'Prolog',
        ['lib/src/prolog/parser.dart'],
        'parent(tom, bob). ancestor(X, Y) :- parent(X, Y).',
        0,
      ),
      (
        'RegExp (standalone)',
        ['lib/src/regexp/parser.dart'],
        'a(b|c)*[0-9]+',
        1,
      ),
      (
        'RegExp (with escape)',
        ['lib/src/regexp/escape.dart', 'lib/src/regexp/parser.dart'],
        r'a(b|c)*\d+',
        0,
      ),
      (
        'Smalltalk',
        ['lib/src/smalltalk/parser.dart'],
        'factorial ^ self <= 1 ifTrue: [1] ifFalse: [self * (self - 1) factorial]',
        0,
      ),
      ('Tabular', ['lib/src/tabular/definition.dart'], 'a,b,c\n1,"two",3', 0),
      (
        'URI',
        ['lib/src/uri/uri.dart'],
        'https://user:pass@example.com:8080/path?a=1#frag',
        0,
      ),
      (
        'URI authority',
        ['lib/src/uri/authority.dart'],
        'user:pass@example.com:8080',
        0,
      ),
      ('URI query', ['lib/src/uri/query.dart'], 'a=1&b=2&c', 0),
      (
        'GEDCOM',
        ['lib/src/gedcom/grammar.dart'],
        '0 HEAD\n1 GEDC\n0 TRLR\n',
        0,
      ),
      (
        'GEDCOM date',
        ['lib/src/gedcom/date.dart'],
        'BET 10 DEC 1815 AND 27 NOV 1852',
        0,
      ),
      (
        'GEDCOM name',
        ['lib/src/gedcom/name.dart'],
        'Augusta Ada /Byron/ Countess',
        0,
      ),
      (
        'Workbench PEG',
        ['lib/src/workbench/peg/peg_grammar.dart'],
        'start <- digit+ eof',
        0,
      ),
      (
        'Workbench ABNF',
        ['lib/src/workbench/abnf_importer.dart'],
        'rule = 1*DIGIT / %x41-5A\n',
        0,
      ),
      (
        'Workbench ANTLR4',
        ['lib/src/workbench/antlr_importer.dart'],
        "grammar Demo; expr : INT '+' INT ; INT : [0-9]+ ;",
        0,
      ),
      (
        'Markdown',
        [
          'lib/src/markdown/grammar.dart',
          'lib/src/markdown/grammar/lexical.dart',
          'lib/src/markdown/grammar/inlines.dart',
          'lib/src/markdown/grammar/blocks.dart',
        ],
        '# Hello\n\nSome **bold** text.\n',
        0,
      ),
      (
        'Dart',
        [
          'lib/src/dart/grammar.dart',
          'lib/src/dart/grammar/lexical.dart',
          'lib/src/dart/grammar/types.dart',
          'lib/src/dart/grammar/patterns.dart',
          'lib/src/dart/grammar/expressions.dart',
          'lib/src/dart/grammar/statements.dart',
          'lib/src/dart/grammar/declarations.dart',
        ],
        'int add(int a, int b) => a + b;',
        0,
      ),
      (
        'Python',
        [
          'lib/src/python/grammar.dart',
          'lib/src/python/grammar/lexical.dart',
          'lib/src/python/grammar/patterns.dart',
          'lib/src/python/grammar/expressions.dart',
          'lib/src/python/grammar/declarations.dart',
          'lib/src/python/grammar/statements.dart',
        ],
        'x = 1 + 2\n',
        0,
      ),
    ];

    for (final (label, paths, sample, maxWarnings) in cases) {
      test('imports, PEG-round-trips, parses, and exports $label', () {
        final src = paths.map((p) => File(p).readAsStringSync()).join('\n\n');
        final model = importDartGrammar(src);
        check(model.rules).isNotEmpty;
        check(
          model.diagnostics.where(
            (d) => d.severity == DiagnosticSeverity.error,
          ),
        ).isEmpty;
        check(
          model.diagnostics
              .where((d) => d.severity == DiagnosticSeverity.warning)
              .length,
        ).isLessOrEqual(maxWarnings);

        // PEG round-trip (matches what the browser editor executes)
        final peg = printPeg(model);
        final reparsed = parsePeg(peg, name: model.name);
        final compiled = compileGrammar(reparsed);
        check(
          compiled.diagnostics.where(
            (d) => d.severity == DiagnosticSeverity.error,
          ),
        ).isEmpty;
        check(compiled.isSafeToRun).isTrue;

        // Live execution against representative sample input
        final pg = runPlayground(
          compiled,
          sample,
          collectTrace: false,
          collectProfile: false,
          collectBacktrack: false,
          collectProgress: false,
        );
        check(
          pg.succeeded,
          because: '$label failed to parse "$sample": ${pg.failureMessage}',
        ).isTrue;

        // Export back to Dart 3 must parse cleanly with lib/dart.dart
        final exported = exportDartGrammar(reparsed);
        check(parseDart(exported).declarations).isNotEmpty;
      });
    }
  });
}
