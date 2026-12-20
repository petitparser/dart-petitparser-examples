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

    test('parses multi-line rules without semicolons', () {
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
      check(model.rules[1].name).equals('expr');
      check(model.rules[1].expression).isA<SequenceExpr>();
      check(model.rules[2].name).equals('term');
    });

    test('supports alternative assign ops, params, escapes, and modifiers', () {
      final model = parsePeg(r'''
        sep(item, delim) ::= item % delim;
        lit = 'a\n\r\t\'\\\x41\u0042'i;
        cls <- [^"\\]+@flatten@trim@token@end;
        rng <- digit{2} letter{1,3} word{2,};
        la <- &letter !digit failure('oops') epsilon;
        ident_ext <- digit_ext;
        digit_ext <- digit;
      ''');
      check(model.rules).length.equals(7);
      check(model.rules[0].parameters).deepEquals(['item', 'delim']);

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
start(a, b) <- 'hi'i [a-z] digit+ word?@trim(ws)@flatten('num') {1,3}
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
      check(html).contains('class="hl-ref-selected"');

      final stripped = html
          .replaceAll(RegExp('<[^>]+>'), '')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&amp;', '&');
      check(stripped).equals(sample);
    });
  });
}
