import 'dart:io';

import 'package:checks/checks.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('Random Example Generator', () {
    test(
      'synthesizes valid deterministic samples for recursive expressions',
      () {
        final model = parsePeg('''
        start = expr eof
        expr = term (('+' / '-') term)*
        term = factor (('*' / '/') factor)*
        factor = '-' factor / primary
        primary = '(' expr ')' / digit+
      ''');
        final compiled = compileGrammar(model);

        final first = generateExamples(
          compiled,
          count: 6,
          seed: 123,
          maxDepth: 6,
          maxRepeat: 3,
        );
        final second = generateExamples(
          compiled,
          count: 6,
          seed: 123,
          maxDepth: 6,
          maxRepeat: 3,
        );
        check(first).isNotEmpty;
        check(first).deepEquals(second);
        for (final ex in first) {
          check(ex.verified).isTrue;
          check(runPlayground(compiled, ex.text, collectTrace: false).succeeded)
              .isTrue;
        }
      },
    );

    test('terminates cleanly on deeply recursive rules with low maxDepth', () {
      final model = parsePeg('''
        start = nested eof
        nested = '(' nested ')' / 'x'
      ''');
      final compiled = compileGrammar(model);
      final example = generateExample(compiled, seed: 7, maxDepth: 2);
      check(example).isNotNull();
      check(example!.verified).isTrue;
      check(example.text).contains('x');
    });

    test('handles !endChar any via character-predicate subtraction', () {
      final model = parsePeg(r'''
        start = '"' (!'"' any)+ '"' eof
      ''');
      final compiled = compileGrammar(model);
      final examples = generateExamples(compiled, count: 5, seed: 99);
      check(examples).isNotEmpty;
      for (final ex in examples) {
        check(ex.verified).isTrue;
        check(ex.text.startsWith('"')).isTrue;
        check(ex.text.endsWith('"')).isTrue;
      }
    });

    test('handles general lookaheads via bounded generate-and-verify', () {
      final model = parsePeg('''
        start = (!'bad' [a-z]{3}) eof
      ''');
      final compiled = compileGrammar(model);
      final examples = generateExamples(compiled, count: 4, seed: 55);
      check(examples).isNotEmpty;
      for (final ex in examples) {
        check(ex.verified).isTrue;
        check(ex.text == 'bad').isFalse;
      }
    });

    test('handles lazy repeaters and separated lists', () {
      final model = parsePeg('''
        start = '/*' any*.lazy('*/') '*/' ' ' (digit+ %+ ',') eof
      ''');
      final compiled = compileGrammar(model);
      final example = generateExample(compiled, seed: 11, maxRepeat: 3);
      check(example).isNotNull();
      check(example!.verified).isTrue;
      check(example.text).startsWith('/*');
    });

    test('returns null or empty for uninhabited / failure-only rules', () {
      final model = parsePeg("start = failure('nope')");
      final compiled = compileGrammar(model);
      check(generateExample(compiled)).isNull;
      check(generateExamples(compiled, count: 3)).isEmpty;
    });

    test('synthesizes for a specific non-start rule', () {
      final model = parsePeg('''
        start = greeting ' ' num eof
        greeting = 'hello'i
        num = digit{2,4}
      ''');
      final compiled = compileGrammar(model);
      final numEx = generateExample(compiled, ruleName: 'num', seed: 1);
      check(numEx).isNotNull();
      check(numEx!.verified).isTrue;
      check(RegExp(r'^\d{2,4}$').hasMatch(numEx.text)).isTrue;
    });

    test(
      'handles !word subtraction, Unicode ranges, and real imported grammars',
      () {
        final punctModel = parsePeg('start = (!word any)+ eof');
        final punctCompiled = compileGrammar(punctModel);
        final punct = generateExample(punctCompiled, seed: 5);
        check(punct).isNotNull();
        check(punct!.verified).isTrue;

        final unicodeModel = parsePeg(r'start = [\u0370-\u03ff]+ eof');
        final unicodeCompiled = compileGrammar(unicodeModel);
        final uni = generateExample(unicodeCompiled, seed: 3);
        check(uni).isNotNull();
        check(uni!.verified).isTrue;

        final unsatModel = parsePeg("start = &'ab' 'ac' eof");
        final unsatCompiled = compileGrammar(unsatModel);
        final unsat = generateExample(unsatCompiled, seed: 1);
        check(unsat).isNull;

        final trimModel = parsePeg(
          "start = 'x'.trim(failure('none'), whitespace) eof",
        );
        final trimCompiled = compileGrammar(trimModel);
        final trimEx = generateExample(trimCompiled, seed: 1);
        check(trimEx).isNotNull();
        check(trimEx!.verified).isTrue;
        check(trimEx.text).equals('x');
      },
    );

    test(
      'synthesizes verified examples for real imported repository grammars',
      () {
        final grammarFiles = <(String, List<String>)>[
          (
            'JSON',
            ['lib/src/json/encoding.dart', 'lib/src/json/definition.dart'],
          ),
          ('Math', ['lib/src/math/parser.dart']),
          ('Lisp', ['lib/src/lisp/parser.dart']),
          ('BibTeX', ['lib/src/bibtex/definition.dart']),
          ('Tabular', ['lib/src/tabular/definition.dart']),
          ('URI', ['lib/src/uri/uri.dart']),
          ('Prolog', ['lib/src/prolog/parser.dart']),
        ];

        for (final (label, paths) in grammarFiles) {
          final src = paths.map((p) => File(p).readAsStringSync()).join('\n\n');
          final model = importDartGrammar(src);
          final compiled = compileGrammar(model);
          final examples = generateExamples(
            compiled,
            count: 3,
            seed: 42,
            maxDepth: 5,
            maxRepeat: 2,
          );
          check(
            examples,
            because: '$label should synthesize at least one example',
          ).isNotEmpty;
          check(
            examples.any((e) => e.verified),
            because: '$label should produce at least one verified example',
          ).isTrue;
        }
      },
      testOn: 'vm',
    );

    test('returns full requested count (e.g. 5) for finite 5-way choice and S-expressions', () {
      final finite = compileGrammar(
        parsePeg("start = ('a' / 'b' / 'c' / 'd' / 'e') eof"),
      );
      final finiteExamples = generateExamples(finite, count: 5, seed: 42);
      check(finiteExamples).length.equals(5);
      check(finiteExamples.map((e) => e.text).toSet()).length.equals(5);

      final sexp = compileGrammar(
        parsePeg(r'''
            start = expr eof
            expr = (list / atom).trim()
            list = '(' expr* ')'
            atom = number / string_lit / symbol
            number = ('-'? digit+).flatten()
            string_lit = ('"' ('\\' any / [^"\\])* '"').flatten()
            symbol = [a-zA-Z_+\-*/<>=!?]+.flatten()
          '''),
      );
      for (final depth in [2, 3]) {
        final sexpExamples = generateExamples(
          sexp,
          count: 5,
          seed: 42,
          maxDepth: depth,
        );
        check(sexpExamples).length.equals(5);
        for (final ex in sexpExamples) {
          check(ex.verified).isTrue;
        }
      }
    });

    test('returns full requested count (e.g. 5) for imported JSON grammar', () {
      final jsonSrc = [
        'lib/src/json/encoding.dart',
        'lib/src/json/definition.dart',
      ].map((p) => File(p).readAsStringSync()).join('\n\n');
      final jsonCompiled = compileGrammar(importDartGrammar(jsonSrc));
      final jsonExamples = generateExamples(
        jsonCompiled,
        count: 5,
        seed: 42,
        maxDepth: 6,
        maxRepeat: 4,
      );
      check(jsonExamples).length.equals(5);
      for (final ex in jsonExamples) {
        check(ex.verified).isTrue;
      }

      for (final depth in [2, 3]) {
        final jsonTight = generateExamples(
          jsonCompiled,
          count: 5,
          seed: 42,
          maxDepth: depth,
        );
        check(jsonTight).length.equals(5);
        for (final ex in jsonTight) {
          check(ex.verified).isTrue;
        }
      }
    }, testOn: 'vm');

    test('returns empty list for unknown or parameterized ruleName', () {
      final compiled = compileGrammar(
        parsePeg('''
tok(p) = p.trim()
start = tok('a') eof
'''),
      );
      check(generateExamples(compiled, ruleName: 'missing')).isEmpty;
      check(generateExamples(compiled, ruleName: 'tok')).isEmpty;
    });
  });
}
