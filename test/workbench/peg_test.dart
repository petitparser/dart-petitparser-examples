import 'package:checks/checks.dart';
import 'package:petitparser/reflection.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('PegGrammarDefinition', () {
    test('has zero linter issues', () {
      final issues = linter(PegGrammarDefinition().build());
      check(issues).isEmpty;
    });

    test(
      'parses multi-line rules without semicolons and preserves comments',
      () {
        final model = parsePeg('''
        // Expression grammar
        # Hash comment
        /* Block
           comment */
        start <- expr eof
        expr <- term (('+' / '-') term)*
        term <- digit+
      ''');
        check(model.rules).length.equals(3);
        check(model.rules[0].name).equals('start');
        check(model.rules[0].docComment)
            .equals('Expression grammar\nHash comment\nBlock\ncomment');
        check(model.rules[1].name).equals('expr');
        check(model.rules[1].expression).isA<SequenceExpr>();
        check(model.rules[2].name).equals('term');
      },
    );

    test(
      'separates file doc comments from first rule doc comments at blank line',
      () {
        final model = parsePeg('''
// File-level overview
// Second line

// Start rule docs
start <- /* inner */ digit+ eof

// Helper docs
helper <- letter+
''');
        check(model.docComment).equals('File-level overview\nSecond line');
        check(model.rules[0].docComment).equals('Start rule docs');
        check(model.rules[1].docComment).equals('Helper docs');

        final printed = printPeg(model);
        check(parsePeg(printed)).equals(model);
      },
    );

    test('supports alternative assign ops, params, escapes, and modifiers', () {
      final model = parsePeg(r'''
        sep(item, delim) ::= item % delim;
        lit = 'a\n\r\t\'\\\x41\u0042'i;
        cls <- [^"\\]+@flatten@trim@token@end;
        rng <- digit{2} letter{1,3} word{2,};
        la <- &letter !digit failure('oops') epsilon position;
        ident_ext <- digit_ext;
        digit_ext <- digit;
      ''');
      check(model.rules).length.equals(7);
      check(model.rules[0].parameterNames).deepEquals(['item', 'delim']);

      final litExpr = model.rules[1].expression;
      final litCheck = check(litExpr).isA<StringLiteralExpr>();
      litCheck.has('ignoreCase', (e) => e.ignoreCase).isTrue;
      litCheck.has('value', (e) => e.value).equals("a\n\r\t'\\AB");

      // digit_ext must parse as a RefExpr, not BuiltinChar.digit + '_ext'
      check(model.rules[5].expression)
          .isA<RefExpr>()
          .has('name', (r) => r.name)
          .equals('digit_ext');
    });

    test('round-trips file, rule, param, portable combinator, and action annotations', () {
      const source = r"""
// Multi-language expression grammar
@name(dart: 'CalcDefinition', java: 'CalcGrammar', kotlin: 'CalcParser')
@lang('dart')
@header("import 'dart:math' as math;")
@header(java: 'package demo;')
@member('''
int scale(int x) => x * 2;
''')

// Entry point
@type(dart: 'num', kotlin: 'Double')
start <- (position '(' expr ')' @pick(2) eof) @pick(1)

@generic(dart: 'T', java: '<T>', kotlin: 'T')
@type('T')
wrap(@type('T') inner) <- ('[' inner ']') @pick(1)

@type('num')
expr <-
    (number '+' number) @permute(0, 2) @map('(a, b) => a + b')
  / number

@type('int')
number <-
  digit+@flatten@trim
    @where('(s) => s.length < 10', message: 'too large')
    @map(dart: 'int.parse', java: 'Integer::parseInt', kotlin: 'String::toInt')
    @cast('int')

pair <- (digit digit) @map('makePair', arity: 2)
items <- digit+ @castList('String')
unit <- 'ok' @constant('true')
custom <- digit @callCC('(c, ctx) => c(ctx)')
""";
      final first = parsePeg(source);
      check(first.name).equals('CalcDefinition');
      check(first.defaultLanguage).equals('dart');
      check(first.headers).length.equals(2);
      check(first.members).length.equals(1);
      check(first.docComment).equals('Multi-language expression grammar');
      check(first.ruleByName('start')!.docComment).equals('Entry point');
      check(first.ruleByName('wrap')!.generic?.resolve('dart')).equals('T');
      check(first.ruleByName('wrap')!.parameters.single.type?.resolve('dart'))
          .equals('T');

      final printed = printPeg(first);
      final second = parsePeg(printed);
      check(second).equals(first);

      // includeActions: false strips host-language actions/headers/members/types
      // but keeps @pick, @permute, and position.
      final stripped = printPeg(first, includeActions: false);
      check(stripped.contains('@header')).isFalse;
      check(stripped.contains('@member')).isFalse;
      check(stripped.contains('@type')).isFalse;
      check(stripped.contains('@map')).isFalse;
      check(stripped.contains('@where')).isFalse;
      check(stripped).contains('@pick(2)');
      check(stripped).contains('@permute(0, 2)');
      check(stripped).contains('position');
      check(parsePeg(stripped).rules.length).equals(first.rules.length);
    });

    test('round-trips triple-quoted strings and smart quote edge cases', () {
      final samples = <String>[
        'simple',
        "has 'single' quotes",
        'has "double" quotes',
        '''has 'single' and "double" quotes''',
        "ends with '",
        "ends with ''",
        "contains '''triple''' inside",
        'line1\nline2\nline3',
        '\nstarts with newline',
        'has \r\n crlf and \\backslash\\',
        '''multi\nwith '''
            "'''"
            ' and """',
      ];
      for (final sample in samples) {
        final expr = ActionExpr(
          const BuiltinCharExpr(BuiltinChar.digit),
          ActionKind.constant,
          TargetCode.single(sample),
        );
        final model = GrammarModel(
          rules: [GrammarRule(name: 'start', expression: expr)],
        );
        final printed = printPeg(model);
        final reparsed = parsePeg(printed);
        final reparsedAction = reparsed.rules.single.expression as ActionExpr;
        check(
          reparsedAction.code.defaultValue,
          because: 'Failed round-trip for ${sample.codeUnits} via $printed',
        ).equals(sample);
      }

      // Smart quote selection checks.
      check(formatPegString('plain')).equals("'plain'");
      check(formatPegString("it's")).equals('"it\'s"');
      check(formatPegString('''a'b"c''', allowMultiline: true))
          .equals("'''a'b\"c'''");
      check(formatPegString('a\nb', allowMultiline: true))
          .equals("'''\na\nb'''");
    });

    test('round-trips parsePeg -> printPeg -> parsePeg', () {
      const source = '''
start <- expr eof
expr <-
    'a'
  / 'b'
  / 'c'
  / 'd'
  / 'e'
list(x) <- (x % ',')@trim
item <- [a-z]+@flatten@token
''';
      final first = parsePeg(source, name: 'RoundTrip');
      final printed = printPeg(first);
      final second = parsePeg(printed, name: 'RoundTrip');
      check(second).equals(first);
    });

    test('supports arguments on @trim, @flatten, @end, @skip, and @label', () {
      const source = r'''
start <- item@trim(ws)@end('EOF expected')
ws <- [ \t]+
item <- num@label('custom')
num <- digit+@flatten('number expected')
pair <- 'x'@skip('(', ')')
named <- 'y'@skip(before: '{', after: '}')@trim(after: ws)
seqAfterMod <- word+@trim (digit+)
''';
      final model = parsePeg(source, name: 'ModArgs');
      final printed = printPeg(model);
      check(parsePeg(printed, name: 'ModArgs')).equals(model);

      // Verify seqAfterMod parses as a sequence, not @trim(digit+)
      final seqExpr = model.ruleByName('seqAfterMod')!.expression;
      check(seqExpr).isA<SequenceExpr>();

      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, '  42  ').succeeded).isTrue;
      check(runPlayground(compiled, 'abc').succeeded).isFalse;
      check(
        runPlayground(
          compileGrammar(model, startRule: 'pair'),
          '(x)',
        ).succeeded,
      ).isTrue;
      check(
        runPlayground(
          compileGrammar(model, startRule: 'named'),
          '{y} ',
        ).succeeded,
      ).isTrue;
      check(runPlayground(compiled, 'abc', ruleName: 'num').failureMessage)
          .equals('number expected');
      check(runPlayground(compiled, '42!', ruleName: 'start').failureMessage)
          .equals('EOF expected');
    });

    test(
      'supports %+, %{m,n}, @lazy, @greedy, and modifier precedence on %',
      () {
        const source = '''
start <- list eof
list <- item %+ (','@trim)
bounded <- digit %{2,3} ':'
comment <- '/*' any*@lazy('*/') '*/'
greedy <- any+@greedy('!') '!'
item <- digit+
''';
        final model = parsePeg(source, name: 'V2Peg');
        final printed = printPeg(model);
        check(parsePeg(printed, name: 'V2Peg')).equals(model);

        final compiled = compileGrammar(model);
        check(compiled.isSafeToRun).isTrue;
        check(runPlayground(compiled, '1, 2, 3').succeeded).isTrue;
        check(runPlayground(compiled, '').succeeded).isFalse;
        check(
          runPlayground(compiled, '/* hi */', ruleName: 'comment').succeeded,
        ).isTrue;
        check(runPlayground(compiled, '1:2', ruleName: 'bounded').succeeded)
            .isTrue;
        check(runPlayground(compiled, '1', ruleName: 'bounded').succeeded)
            .isFalse;
      },
    );
  });

  group('highlightPegHtml', () {
    test('preserves exact characters and emits token classes', () {
      const sample = '''// Comment line
/* Block <tag> & comment */
@name('Demo')
@lang('dart')
@header("""
import 'dart:math';
""")
@type('int')
start(@type('int') a, b) <- 'hi'i [a-z] position digit+ word?@trim(ws)@flatten('num')@pick(-1)@map(\'\'\'
(x) => x
\'\'\') {1,3}
ws <- " " | '\\t'
unclosed <- 'oops''';
      final html = highlightPegHtml(sample);
      check(html).contains('class="hl-comment"');
      check(html).contains('class="hl-rule"');
      check(html).contains('class="hl-assign"');
      check(html).contains('class="hl-string"');
      check(html).contains('class="hl-class"');
      check(html).contains('class="hl-modifier"');
      check(html).contains('class="hl-builtin"');
      check(html).contains('class="hl-op"');
      check(html).contains('class="hl-ref"');
      check(html).contains('class="hl-number"');
      check(html).contains('data-hl-rule="start"');
      check(html).contains('data-hl-rule="ws"');

      // Strip HTML tags and unescape entities: must match source verbatim.
      final stripped = html
          .replaceAll(RegExp('<[^>]+>'), '')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&amp;', '&');
      check(stripped).equals(sample);
    });

    test('highlights selected rule definition and references', () {
      const sample = '''start <- word@trim(ws)
ws <- ' ' ''';
      final html = highlightPegHtml(sample, selectedRule: 'ws');
      check(html).contains('class="hl-rule hl-rule-selected"');
      check(html).contains('class="hl-ref hl-ref-selected"');

      final stripped = html
          .replaceAll(RegExp('<[^>]+>'), '')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&amp;', '&');
      check(stripped).equals(sample);
    });

    test(
      'highlights rules with triple-quoted param types and multiline params',
      () {
        final singleLine = highlightPegHtml(
          "wrap(@type('''it's T''') x) <- x",
          selectedRule: 'wrap',
        );
        check(singleLine).contains('class="hl-rule hl-rule-selected"');

        final multiLine = highlightPegHtml(
          "wrap(\n  /* note */ @type('int') x,\n) <- x",
          selectedRule: 'wrap',
        );
        check(multiLine).contains('class="hl-rule hl-rule-selected"');
      },
    );
  });

  group('PEG edge cases', () {
    test(
      'preserves nested SequenceExpr grouping across printPeg -> parsePeg',
      () {
        const inner = SequenceExpr([
          StringLiteralExpr('a'),
          StringLiteralExpr('b'),
        ]);
        const outer = ActionExpr(
          SequenceExpr([StringLiteralExpr('x'), inner, StringLiteralExpr('y')]),
          ActionKind.map,
          TargetCode.single('(x, pair, y) => pair'),
        );
        const model = GrammarModel(
          rules: [GrammarRule(name: 'start', expression: outer)],
        );
        final peg = printPeg(model);
        check(peg).contains("('x' ('a' 'b') 'y')@map('(x, pair, y) => pair')");
        final reparsed = parsePeg(peg);
        check(reparsed.ruleByName('start')!.expression).equals(outer);
      },
    );

    test('supports hyphenated identifiers starting with built-ins and shadowed rule names', () {
      const peg = '''
start <- digit-list position-end newline
digit-list <- digit+
position-end <- position
newline <- newline
''';
      final model = parsePeg(peg);
      final seq = model.ruleByName('start')!.expression as SequenceExpr;
      check(seq.children[0]).equals(const RefExpr('digit-list'));
      check(seq.children[1]).equals(const RefExpr('position-end'));
      check(seq.children[2]).equals(const RefExpr('newline'));
      check(model.ruleByName('newline')!.expression)
          .equals(const BuiltinCharExpr(BuiltinChar.newline));
      check(compileGrammar(model).isSafeToRun).isTrue;
    });

    test(
      'preserves comments between rule annotations and before choice slashes',
      () {
        const peg = '''
@generic('T')
// Doc between annotations
@type('T')
wrap(x) <- x

alt <- 'a'
  // Second alternative
  / 'b'
''';
        final model = parsePeg(peg);
        check(model.ruleByName('wrap')!.docComment)
            .equals('Doc between annotations');
        final altChoice = model.ruleByName('alt')!.expression as ChoiceExpr;
        check(altChoice.children[1]).equals(
          const CommentExpr(StringLiteralExpr('b'), 'Second alternative'),
        );
      },
    );
  });
}
