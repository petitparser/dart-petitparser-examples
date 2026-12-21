import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

import '../../web/workbench/helpers.dart';

void main() {
  group('detectImportFormat', () {
    test('detects JSON IR', () {
      check(detectImportFormat('  { "rules": [] }')).equals('json');
    });

    test(
      'detects PEG before Dart patterns when header/member/grammar used',
      () {
        check(detectImportFormat('grammar Calc(dart)\nstart = digit'))
            .equals('peg');
        check(detectImportFormat('header {\nimport "a.dart";\n}\nstart = "a"'))
            .equals('peg');
        check(detectImportFormat('member {\nParser<int> x() => ref0(a);\n}'))
            .equals('peg');
      },
    );

    test('detects Dart GrammarDefinition and mixins', () {
      check(detectImportFormat('class Foo extends GrammarDefinition {}'))
          .equals('dart');
      check(detectImportFormat('mixin Bar on GrammarDefinition {}'))
          .equals('dart');
      check(detectImportFormat('Parser<String> a() => ref0(b);'))
          .equals('dart');
      check(detectImportFormat('final builder = ExpressionBuilder();'))
          .equals('dart');
    });

    test('detects ANTLR4 and ABNF', () {
      check(detectImportFormat('parser grammar Expr;\nexpr: ID;'))
          .equals('antlr');
      check(detectImportFormat('expr: ID ";" ;\n')).equals('antlr');
      check(detectImportFormat('rule =/ "a"')).equals('abnf');
      check(detectImportFormat('sp = %x20')).equals('abnf');
      check(detectImportFormat('; RFC comment\nrule = "a"')).equals('abnf');
    });

    test('falls back to PEG for plain rules', () {
      check(detectImportFormat('start = "hello" eof')).equals('peg');
    });
  });

  group('sanitizeDownloadFilename', () {
    test('sanitizes unsafe characters, spaces, and edge cases', () {
      check(sanitizeDownloadFilename('My Grammar / v2'))
          .equals('My_Grammar_v2');
      check(sanitizeDownloadFilename('../evil:name?*')).equals('evil_name');
      check(sanitizeDownloadFilename('...___...')).equals('grammar');
      check(sanitizeDownloadFilename('   ')).equals('grammar');
      check(sanitizeDownloadFilename('café-lang')).equals('caf_-lang');
    });
  });

  group('parseExampleDeepLink', () {
    test('parses query and hash example IDs', () {
      check(parseExampleDeepLink(search: '?example=json', hash: ''))
          .equals('json');
      check(
        parseExampleDeepLink(search: '?foo=1&example=%20Pascal%20', hash: ''),
      ).equals('pascal');
      check(parseExampleDeepLink(search: '', hash: '#example=csv'))
          .equals('csv');
      check(parseExampleDeepLink(search: '', hash: '#g=abc123')).isNull;
      check(parseExampleDeepLink(search: '', hash: '')).isNull;
      check(parseExampleDeepLink(search: '?example=', hash: '#example=  '))
          .isNull;
    });
  });

  group('shareUrlWarningMessage', () {
    test('warns only when exceeding limit', () {
      check(shareUrlWarningMessage(1024)).isNull;
      check(shareUrlWarningMessage(8192)).isNull;
      final warning = shareUrlWarningMessage(9216);
      check(warning).isNotNull().contains('9.0 KB');
    });
  });

  group('computeTabIndentEdit', () {
    test('indents at single caret', () {
      final res = computeTabIndentEdit('a = b', 2, 2, outdent: false);
      check(res.text).equals('a   = b');
      check(res.selectionStart).equals(4);
      check(res.selectionEnd).equals(4);
    });

    test('outdents single line with 0, 1, or 2 spaces', () {
      final none = computeTabIndentEdit('abc', 2, 2, outdent: true);
      check(none.text).equals('abc');
      check(none.selectionStart).equals(2);

      final one = computeTabIndentEdit(' abc', 2, 2, outdent: true);
      check(one.text).equals('abc');
      check(one.selectionStart).equals(1);

      final two = computeTabIndentEdit('    abc', 4, 4, outdent: true);
      check(two.text).equals('  abc');
      check(two.selectionStart).equals(2);
    });

    test('indents and outdents multi-line selections', () {
      const src = 'line1\n  line2\nline3';
      final indented = computeTabIndentEdit(src, 0, src.length, outdent: false);
      check(indented.text).equals('  line1\n    line2\n  line3');
      check(indented.selectionStart).equals(2);
      check(indented.selectionEnd).equals(indented.text.length);

      final outdented = computeTabIndentEdit(
        indented.text,
        0,
        indented.text.length,
        outdent: true,
      );
      check(outdented.text).equals(src);
      check(outdented.selectionStart).equals(0);
    });

    test('ignores trailing line when selection ends right after newline', () {
      const src = 'a\nb\nc';
      final res = computeTabIndentEdit(src, 0, 4, outdent: false);
      check(res.text).equals('  a\n  b\nc');
    });
  });

  group('computeEnterIndentEdit', () {
    test('preserves leading indentation on Enter', () {
      final indented = computeEnterIndentEdit('  foo = bar', 11, 11);
      check(indented.text).equals('  foo = bar\n  ');
      check(indented.caret).equals(14);

      final plain = computeEnterIndentEdit('foo = bar', 9, 9);
      check(plain.text).equals('foo = bar\n');
      check(plain.caret).equals(10);

      final replaced = computeEnterIndentEdit('  abcdef', 4, 6);
      check(replaced.text).equals('  ab\n  ef');
      check(replaced.caret).equals(7);
    });
  });

  group('coalesceBacktrackRuns', () {
    test('returns empty list for empty input or hits', () {
      check(coalesceBacktrackRuns('', const [1], 1)).isEmpty;
      check(coalesceBacktrackRuns('abc', const [], 0)).isEmpty;
    });

    test('coalesces adjacent characters with identical heat level', () {
      final runs = coalesceBacktrackRuns('aaabbb', const [1, 1, 1, 5, 5, 5], 5);
      check(runs.length).equals(2);
      check(runs[0].start).equals(0);
      check(runs[0].stop).equals(3);
      check(runs[0].heatLevel).equals(0);
      check(runs[0].preview).equals('aaa');
      check(runs[1].start).equals(3);
      check(runs[1].stop).equals(6);
      check(runs[1].maxHits).equals(5);
      check(runs[1].heatLevel).equals(5);
    });

    test('buckets runs when transitions exceed maxRuns', () {
      final input = List.generate(600, (i) => i.isEven ? 'a' : ' ').join();
      final hits = List.generate(600, (i) => i.isEven ? 1 : 10);
      final runs = coalesceBacktrackRuns(input, hits, 10, maxRuns: 64);
      check(runs.length).isLessOrEqual(64);
      check(runs.first.start).equals(0);
      check(runs.last.stop).equals(600);
      check(runs.first.maxHits).equals(10);
    });
  });

  group('GrammarTestCase and parseTestCasesJson', () {
    test('round-trips JSON and ignores malformed entries', () {
      final list = parseTestCasesJson([
        {'name': 'Good', 'input': '1+2'},
        {'name': 'Bad', 'input': '1+', 'shouldPass': false, 'ruleName': 'expr'},
        'skip-me',
        42,
      ]);
      check(list.length).equals(2);
      check(list[0]).equals(const GrammarTestCase(name: 'Good', input: '1+2'));
      check(list[1]).equals(
        const GrammarTestCase(
          name: 'Bad',
          input: '1+',
          shouldPass: false,
          ruleName: 'expr',
        ),
      );
      check(GrammarTestCase.fromJson(list[1].toJson())).equals(list[1]);
      check(parseTestCasesJson(null)).isEmpty;
    });
  });

  group('duplicate naming', () {
    test(
      'generateUniqueCopyName avoids collisions and increments copy numbers',
      () {
        check(generateUniqueCopyName('Calc', const {})).equals('Calc Copy');
        check(generateUniqueCopyName('Calc', const {'Calc Copy'}))
            .equals('Calc Copy 2');
        check(
          generateUniqueCopyName('Calc Copy', const {
            'Calc Copy',
            'Calc Copy 2',
          }),
        ).equals('Calc Copy 3');
        check(generateUniqueCopyName('  ', const {})).equals('Untitled Copy');
      },
    );
  });

  group('editor helpers', () {
    test('lineColumnAt computes 1-based line and column', () {
      const text = 'abc\ndef\ng';
      check(lineColumnAt(text, 0)).equals((line: 1, column: 1));
      check(lineColumnAt(text, 3)).equals((line: 1, column: 4));
      check(lineColumnAt(text, 4)).equals((line: 2, column: 1));
      check(lineColumnAt(text, 8)).equals((line: 3, column: 1));
      check(lineColumnAt(text, 99)).equals((line: 3, column: 2));
    });

    test(
      'findTextMatches finds case-insensitive and case-sensitive matches',
      () {
        const text = 'foo Foo FOO bar foo';
        final ci = findTextMatches(text, 'foo');
        check(ci.length).equals(4);
        check(ci.first).equals((start: 0, end: 3));
        check(ci.last).equals((start: 16, end: 19));

        final cs = findTextMatches(text, 'Foo', caseSensitive: true);
        check(cs.length).equals(1);
        check(cs.single).equals((start: 4, end: 7));

        check(findTextMatches(text, '')).isEmpty;
      },
    );

    test('computeToggleLineCommentEdit comments and uncomments blocks', () {
      const src = "start = a\n  a = 'x'\n";
      final commented = computeToggleLineCommentEdit(src, 0, src.length);
      check(commented.text).equals("// start = a\n//   a = 'x'\n");

      final uncommented = computeToggleLineCommentEdit(
        commented.text,
        commented.selectionStart,
        commented.selectionEnd,
      );
      check(uncommented.text).equals(src);

      final single = computeToggleLineCommentEdit(src, 12, 12);
      check(single.text).equals("start = a\n  // a = 'x'\n");
      final back = computeToggleLineCommentEdit(
        single.text,
        single.selectionStart,
        single.selectionEnd,
      );
      check(back.text).equals(src);
    });
  });
}
