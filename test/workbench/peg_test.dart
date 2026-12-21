import 'package:checks/checks.dart';
import 'package:petitparser/petitparser.dart' show ParserException;
import 'package:petitparser/reflection.dart';
import 'package:petitparser_examples/src/workbench/peg/peg_printer.dart'
    show formatPegString;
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
        /* Block
           comment */
        start = expr eof
        expr = term (('+' / '-') term)*
        term = digit+
      ''');
        check(model.rules).length.equals(3);
        check(model.rules[0].name).equals('start');
        check(model.rules[0].docComment)
            .equals('Expression grammar\nBlock\ncomment');
        check(model.rules[1].name).equals('expr');
        check(model.rules[1].expression).isA<SequenceExpr>();
        check(model.rules[2].name).equals('term');
      },
    );

    test('attaches trailing end-of-line comments to their own rule', () {
      final model = parsePeg('''
start = expr eof // entry rule
expr = digit+ // digits
''');
      check(model.ruleByName('start')!.docComment).equals('entry rule');
      check(model.ruleByName('expr')!.docComment).equals('digits');
    });

    test(
      'separates file doc comments from first rule doc comments at blank line',
      () {
        final model = parsePeg('''
// File-level overview
// Second line

// Start rule docs
start = /* inner */ digit+ eof

// Helper docs
helper = letter+
''');
        check(model.docComment).equals('File-level overview\nSecond line');
        check(model.rules[0].docComment).equals('Start rule docs');
        check(model.rules[1].docComment).equals('Helper docs');

        final printed = printPeg(model);
        check(parsePeg(printed)).equals(model);
      },
    );

    test(
      'supports params, escapes including \\u{...}, and dot-chained modifiers',
      () {
        final model = parsePeg(r'''
        sep(item, delim) = item % delim;
        lit = 'a\n\r\t\'\\\x41\u0042\u{1F600}'i;
        cls = [^"\\]+.flatten().trim().token().end();
        rng = digit{2} letter{1,3} word{2,};
        strRep = digit.plusString('digits') letter.starString() word.timesString(3) any.repeatString(1, 4);
        la = &letter !digit failure('oops') epsilon position;
        ident_ext = digit_ext;
        digit_ext = digit;
      ''');
        check(model.rules).length.equals(8);
        check(model.rules[0].parameterNames).deepEquals(['item', 'delim']);

        final litExpr = model.rules[1].expression;
        final litCheck = check(litExpr).isA<StringLiteralExpr>();
        litCheck.has('ignoreCase', (e) => e.ignoreCase).isTrue;
        litCheck.has('value', (e) => e.value).equals("a\n\r\t'\\AB\u{1F600}");

        // digit_ext must parse as a RefExpr, not BuiltinChar.digit + '_ext'
        check(model.rules[6].expression)
            .isA<RefExpr>()
            .has('name', (r) => r.name)
            .equals('digit_ext');

        final printed = printPeg(model);
        check(parsePeg(printed)).equals(model);
      },
    );

    test('round-trips v1 native headers, types, generics, balanced code blocks, and actions', () {
      const source = r'''
// Expression grammar with Dart actions
grammar CalcDefinition(dart)

header {
  import 'dart:math' as math;
}

member {
  int scale(int x) {
    final msg = "a } brace"; // comment with }
    return x * 2;
  }
}

// Entry point
start: num = (position '(' expr ')'.pick(2) eof).pick(1)

wrap<T>(inner: T): T = ('[' inner ']').pick(1)

expr: num =
    (number '+' number).permute(0, 2).map { (a, b) => a + b }
  / number

number: int =
  digit+.flatten().trim()
    .where({ (s) => s.length < 10 }, message: 'too large')
    .map { int.parse }
    .cast<int>()

pair = (digit digit).map({ makePair }, arity: 2)
items = digit+.castList<String>()
unit = 'ok'.constant { true }
custom = digit.callCC { (c, ctx) => c(ctx) }
''';
      final first = parsePeg(source);
      check(first.name).equals('CalcDefinition');
      check(first.definitionName).equals('CalcDefinition');
      check(first.language).equals('dart');
      check(first.headers).length.equals(1);
      check(first.members).length.equals(1);
      check(first.members.single).contains('a } brace');
      check(first.docComment).equals('Expression grammar with Dart actions');
      check(first.ruleByName('start')!.docComment).equals('Entry point');
      check(first.ruleByName('wrap')!.generic).equals('T');
      check(first.ruleByName('wrap')!.parameters.single.type).equals('T');

      final printed = printPeg(first);
      final second = parsePeg(printed);
      check(second).equals(first);

      // includeActions: false strips host-language actions/headers/members/types
      // but keeps .pick, .permute, and position.
      final stripped = printPeg(first, includeActions: false);
      check(stripped.contains('header {')).isFalse;
      check(stripped.contains('member {')).isFalse;
      check(stripped.contains('.map')).isFalse;
      check(stripped.contains('.where')).isFalse;
      check(stripped).contains('.pick(2)');
      check(stripped).contains('.permute(0, 2)');
      check(stripped).contains('position');
      check(parsePeg(stripped).rules.length).equals(first.rules.length);
    });

    test('round-trips arbitrary action code strings including unbalanced braces and quotes', () {
      final samples = <String>[
        'simple',
        "has 'single' quotes",
        'has "double" quotes',
        "has 'single' and \"double\" quotes",
        'unbalanced } brace',
        'unbalanced { brace',
        "it's unclosed",
        'foo // trailing line comment',
        '/* unclosed block comment',
        'line1\nline2\nline3',
        'has \r\n crlf and \\backslash\\',
        'nested { a: { b: 1 } }',
      ];
      for (final sample in samples) {
        final expr = ActionExpr(
          const BuiltinCharExpr(BuiltinChar.digit),
          ActionKind.constant,
          sample,
        );
        final model = GrammarModel(
          rules: [GrammarRule(name: 'start', expression: expr)],
        );
        final printed = printPeg(model);
        final reparsed = parsePeg(printed);
        final reparsedAction = reparsed.rules.single.expression as ActionExpr;
        check(
          reparsedAction.code,
          because: 'Failed round-trip for ${sample.codeUnits} via $printed',
        ).equals(sample);
      }

      check(formatPegString('plain')).equals("'plain'");
      check(formatPegString("it's")).equals('"it\'s"');
    });

    test(
      'escapes unpaired surrogates while preserving valid surrogate pairs',
      () {
        const pair = '\uD83D\uDE00'; // 😀
        const loneHigh = '\uD800';
        const loneLow = '\uDC00';
        check(formatPegString(pair)).equals("'$pair'");
        check(formatPegString(loneHigh)).equals(r"'\ud800'");
        check(formatPegString(loneLow)).equals(r"'\udc00'");

        final model = GrammarModel(
          rules: const [
            GrammarRule(name: 'start', expression: StringLiteralExpr(loneHigh)),
          ],
        );
        final reparsed = parsePeg(printPeg(model));
        check(reparsed).equals(model);
      },
    );

    test('round-trips parsePeg -> printPeg -> parsePeg', () {
      const source = '''
start = expr eof
expr =
    'a'
  / 'b'
  / 'c'
  / 'd'
  / 'e'
list(x) = (x % ',').trim()
item = [a-z]+.flatten().token()
''';
      final first = parsePeg(source, name: 'RoundTrip');
      final printed = printPeg(first);
      final second = parsePeg(printed, name: 'RoundTrip');
      check(second).equals(first);
    });

    test('supports arguments on .trim, .flatten, .end, .skip, and .label', () {
      const source = r'''
start = item.trim(ws).end('EOF expected')
ws = [ \t]+
item = num.label('custom')
num = digit+.flatten('number expected')
pair = 'x'.skip('(', ')')
named = 'y'.skip(before: '{', after: '}').trim(after: ws)
seqAfterMod = word+.trim() (digit+)
''';
      final model = parsePeg(source, name: 'ModArgs');
      final printed = printPeg(model);
      check(parsePeg(printed, name: 'ModArgs')).equals(model);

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

    test('supports %+, %{m,n}, .lazy, .greedy, and % RHS binding looser than postfix', () {
      // Notice `item %+ ','.trim()` works WITHOUT parentheses around `','.trim()`!
      const source = '''
start = list eof
list = item %+ ','.trim()
bounded = digit %{2,3} ':'
comment = '/*' any*.lazy('*/') '*/'
greedy = any+.greedy('!') '!'
item = digit+
''';
      final model = parsePeg(source, name: 'V1Peg');
      final printed = printPeg(model);
      check(printed).contains("item %+ ','.trim()");
      check(parsePeg(printed, name: 'V1Peg')).equals(model);

      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, '1, 2, 3').succeeded).isTrue;
      check(runPlayground(compiled, '').succeeded).isFalse;
      check(runPlayground(compiled, '/* hi */', ruleName: 'comment').succeeded)
          .isTrue;
      check(runPlayground(compiled, '1:2', ruleName: 'bounded').succeeded)
          .isTrue;
      check(runPlayground(compiled, '1', ruleName: 'bounded').succeeded)
          .isFalse;
    });
  });

  group('peg_lexer & highlightPegHtml', () {
    test(
      'lexPeg preserves exact 1:1 characters and scans definitions/refs',
      () {
        const sample = '''// Comment line
/* Block <tag> & comment */
grammar Demo(dart)
header {
  import 'dart:math';
}
start<T>(a: int, b): T = 'hi'i [a-z] position digit+ word?.trim(ws).flatten('num').pick(-1).map { (x) => x } {1,3}
ws = " " / '\\t'
unclosed = 'oops''';

        final tokens = lexPeg(sample);
        check(tokens.map((t) => t.text(sample)).join()).equals(sample);

        final defs = scanPegRuleDefinitions(sample);
        check(defs.map((d) => d.name).toList())
            .deepEquals(['start', 'ws', 'unclosed']);

        final wsRefOffset = sample.indexOf('.trim(ws)') + 6;
        check(pegProductionRefAt(sample, wsRefOffset)).equals('ws');
        // Inside a comment or string should return null.
        check(pegProductionRefAt(sample, 5)).isNull;

        final html = highlightPegHtml(sample);
        check(html).contains('class="hl-comment"');
        check(html).contains('class="hl-keyword"');
        check(html).contains('class="hl-rule"');
        check(html).contains('class="hl-type"');
        check(html).contains('class="hl-param"');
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

        final stripped = html
            .replaceAll(RegExp('<[^>]+>'), '')
            .replaceAll('&lt;', '<')
            .replaceAll('&gt;', '>')
            .replaceAll('&amp;', '&');
        check(stripped).equals(sample);
      },
    );

    test('highlights selected rule definition and references', () {
      const sample = '''start = word.trim(ws)
ws = ' ' ''';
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

    test('highlights rules with generic and multiline typed params', () {
      final singleLine = highlightPegHtml(
        'wrap<T extends Object>(x: T): T = x',
        selectedRule: 'wrap',
      );
      check(singleLine).contains('class="hl-rule hl-rule-selected"');

      final multiLine = highlightPegHtml(
        'wrap(\n  /* note */ x: int,\n): int = x',
        selectedRule: 'wrap',
      );
      check(multiLine).contains('class="hl-rule hl-rule-selected"');
    });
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
          '(x, pair, y) => pair',
        );
        final model = GrammarModel(
          rules: const [GrammarRule(name: 'start', expression: outer)],
        );
        final peg = printPeg(model);
        check(peg).contains("('x' ('a' 'b') 'y').map { (x, pair, y) => pair }");
        final reparsed = parsePeg(peg);
        check(reparsed.ruleByName('start')!.expression).equals(outer);
      },
    );

    test('supports hyphenated identifiers starting with built-ins and shadowed rule names', () {
      const peg = '''
start = digit-list position-end newline
digit-list = digit+
position-end = position
newline = newline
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

    test('preserves comments before choice slashes', () {
      const peg = '''
alt = 'a'
  // Second alternative
  / 'b'
''';
      final model = parsePeg(peg);
      final altChoice = model.ruleByName('alt')!.expression as ChoiceExpr;
      check(
        altChoice.children[1],
      ).equals(const CommentExpr(StringLiteralExpr('b'), 'Second alternative'));
    });

    test(
      'round-trips single-line // comments and unbalanced header/member blocks',
      () {
        final model = GrammarModel(
          name: 'Comments',
          language: 'dart',
          headers: const [
            "import 'dart:math'; // needed for pow",
            'unbalanced { header',
          ],
          members: const ['final int k = 1; // constant'],
          rules: const [
            GrammarRule(name: 'start', expression: StringLiteralExpr('a')),
          ],
        );
        final peg = printPeg(model);
        final reparsed = parsePeg(peg, name: model.name);
        check(reparsed).equals(model);
      },
    );

    test('parses parameterized rules named grammar, comments before dot/percent, and word-adjacent quotes in code blocks', () {
      const peg = r'''
grammar(x) = x
  // trim whitespace
  .trim()
list = 'a' /* sep */ % ','
action = 'b'.map { foo_r'\'' }
parenArgs = ('a' 'b').map({ 1 }, arity: 2)
''';
      final model = parsePeg(peg);
      check(model.ruleByName('grammar')).isNotNull();
      check(model.ruleByName('grammar')!.parameterNames).deepEquals(['x']);
      check(model.ruleByName('list')!.expression).isA<SeparatedExpr>();
      check((model.ruleByName('action')!.expression as ActionExpr).code)
          .equals(r"foo_r'\''");
      final parenAction =
          model.ruleByName('parenArgs')!.expression as ActionExpr;
      check(parenAction.code).equals('1');
      check(parenAction.arity).equals(2);
      // Dropped legacy trailing-block form after parens is rejected.
      check(() => parsePeg("bad = ('a' 'b').map(arity: 2) { 1 }"))
          .throws<ParserException>();
      check(() => parsePeg("bad = ('a' 'b').permute([1, 0])"))
          .throws<ParserException>();
    });

    test('handles wrapped builtin-shadowing rules and navigation', () {
      const peg = '''
digit = digit.trim()
start = digit eof
''';
      final model = parsePeg(peg);
      final compiled = compileGrammar(model);
      check(compiled.lintIssues.where((i) => i.type == LinterType.error))
          .isEmpty;
      check(runPlayground(compiled, ' 5 ').succeeded).isTrue;

      const navSrc = 'digit = [0-9]\nstart = digit';
      final caret = navSrc.lastIndexOf('digit') + 2;
      check(pegProductionRefAt(navSrc, caret)).equals('digit');
    });

    test('matches cached-token highlighting and navigation with uncached', () {
      const peg = '''
// unclosed style comment check
start = pair '!' [a-z]
pair = 'a' 'b' / digit+
''';
      final tokens = lexPeg(peg);
      check(highlightPegHtml(peg, selectedRule: 'pair', tokens: tokens))
          .equals(highlightPegHtml(peg, selectedRule: 'pair'));
      check(findRuleReferencesInRule(peg, 'start', 'pair', tokens: tokens))
          .deepEquals(findRuleReferencesInRule(peg, 'start', 'pair'));
      check(findTerminalTokensInRule(peg, 'pair', "'a'", tokens: tokens))
          .deepEquals(findTerminalTokensInRule(peg, 'pair', "'a'"));
      check(findTerminalTokensInRule(peg, 'start', 'a-z', tokens: tokens))
          .deepEquals(findTerminalTokensInRule(peg, 'start', 'a-z'));
    });

    test('lexes incomplete tokens cleanly without throwing', () {
      for (final broken in [
        "start = 'unclosed",
        'start = [abc',
        'start = /* unclosed',
        'start = .map { unclosed',
        'start<T = digit',
      ]) {
        final tokens = lexPeg(broken);
        final rebuilt = tokens.map((t) => t.text(broken)).join();
        check(rebuilt).equals(broken);
      }
    });

    test('round-trips optionalWith, failureJoiner, and trailing', () {
      const peg = '''
choice = ('ab' / 'ac').failureJoiner(selectFarthest)
joined = ('xy' / 'xz').failureJoiner(selectFarthestJoined)
first = ('p' / 'q').failureJoiner(selectFirst)
opt = digit.optionalWith { '0' }
list = (letter %+ ',').trailing()
start = choice / joined / first / opt / list
''';
      final model = parsePeg(peg);
      check(
        (model.ruleByName('choice')!.expression as ChoiceExpr).failureJoiner,
      ).equals(ChoiceFailureJoiner.selectFarthest);
      check(
        (model.ruleByName('joined')!.expression as ChoiceExpr).failureJoiner,
      ).equals(ChoiceFailureJoiner.selectFarthestJoined);
      check((model.ruleByName('first')!.expression as ChoiceExpr).failureJoiner)
          .equals(ChoiceFailureJoiner.selectFirst);
      check((model.ruleByName('opt')!.expression as OptionalExpr).defaultValue)
          .equals("'0'");
      check(
        (model.ruleByName('list')!.expression as SeparatedExpr)
            .optionalSeparatorAtEnd,
      ).isTrue;

      final reprinted = printPeg(model);
      check(parsePeg(reprinted)).equals(model);
    });

    test('preserves failureJoiner on multi-line choices, escapes optionalWith, and rejects invalid trailing', () {
      const longPeg = '''
choice = (
    'first_alternative_one'
  / 'second_alternative_two'
  / 'third_alternative_three'
  / 'fourth_alternative_four'
).failureJoiner(selectFarthest)
optQuoted = digit.optionalWith('unbalanced {')
optBlock = digit.optionalWith { 1 + 2 }
start = choice / optQuoted / optBlock
''';
      final model = parsePeg(longPeg);
      final printed = printPeg(model);
      check(printed).contains('.failureJoiner(selectFarthest)');
      check(printed).contains(".optionalWith('unbalanced {')");
      check(printed).contains('.optionalWith { 1 + 2 }');
      check(parsePeg(printed)).equals(model);

      final optBlockTokens = lexPeg('start = digit.optionalWith { 42 }');
      final codeBlocks = [
        for (final t in optBlockTokens)
          if (t.kind == PegTokenKind.codeBlock)
            t.text('start = digit.optionalWith { 42 }'),
      ];
      check(codeBlocks).deepEquals(['{ 42 }']);

      check(() => parsePeg("start = 'a'.trailing()")).throws<ParserException>();
      check(() => parsePeg("start = letter %+ ','.trailing()"))
          .throws<ParserException>();
    });

    test(
      'highlightPegHtml marks rules shadowing built-ins as selectable refs',
      () {
        const peg = "newline = '\\n'\nstart = newline eof\n";
        final html = highlightPegHtml(peg, selectedRule: 'newline');
        check(html).contains(
          '<span class="hl-ref hl-ref-selected" data-hl-rule="newline">newline</span>',
        );
        check(html).contains('<span class="hl-builtin">eof</span>');
      },
    );
  });
}
