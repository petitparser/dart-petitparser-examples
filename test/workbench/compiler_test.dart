import 'package:checks/checks.dart';
import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';
import 'package:petitparser_examples/src/workbench/compiler.dart'
    show normalizeCharClassPattern;
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('compileGrammar & runPlayground', () {
    test('compiles and runs valid PEG grammar with trace', () {
      final model = parsePeg('''
        start = expr eof
        expr = number ('+' number)*
        number = digit+.flatten().trim()
      ''');
      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;
      check(compiled.rules.keys).contains('expr');

      final analysis = compiled.analyzeRule('expr');
      check(analysis).isNotNull();
      check(analysis!.isNullable).isFalse;
      check(analysis.firstSet).isNotEmpty;

      final result = runPlayground(compiled, '12 + 34');
      check(result.succeeded).isTrue;
      check(result.matchedPosition).equals(7);
      check(result.traceEntries).isNotEmpty;
      check(result.diagnoseEntries).isEmpty;

      final partial = runPlayground(compiled, '12 + 34 xyz', ruleName: 'expr');
      check(partial.succeeded).isTrue;
      check(partial.matchedPosition).equals(8);
    });

    test('supports parameterized rules with typed parameters', () {
      final model = parsePeg('''
        start = wrapped(digit+) eof
        wrapped(p: List<String>) = '(' p ')'
      ''');
      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, '(42)').succeeded).isTrue;
      check(runPlayground(compiled, '42').succeeded).isFalse;
    });

    test('executes .pick, .permute, and position live and soundly under fastParseOn', () {
      final model = parsePeg('''
        start = ('(' digit+.flatten() ')').pick(1) eof
        last = (letter digit).pick(-1)
        swap = (letter digit letter).permute(2, 0, -2)
        pos = 'ab' position 'cd'
        oobPick = (letter digit).pick(5)
        oobPerm = (letter digit).permute(0, 5)
        withAction = /* inline */ digit+.flatten().map { int.parse }
      ''');
      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;

      final pickRes = runPlayground(compiled, '(42)');
      check(pickRes.succeeded).isTrue;
      check(pickRes.value).isA<List<Object?>>().deepEquals(['42', null]);

      final lastRes = runPlayground(compiled, 'a7', ruleName: 'last');
      check(lastRes.succeeded).isTrue;
      check(lastRes.value).equals('7');

      final swapRes = runPlayground(compiled, 'a7z', ruleName: 'swap');
      check(swapRes.succeeded).isTrue;
      check(swapRes.value).isA<List<Object?>>().deepEquals(['z', 'a', '7']);

      final posRes = runPlayground(compiled, 'abcd', ruleName: 'pos');
      check(posRes.succeeded).isTrue;
      check(posRes.value).isA<List<Object?>>().deepEquals(['ab', 2, 'cd']);

      final oobRes = runPlayground(compiled, 'a7', ruleName: 'oobPick');
      check(oobRes.succeeded).isFalse;
      // fastParseOn (via .accept) must agree with parse() on out-of-bounds pick/permute!
      check(compiled.rules['oobPick']!.accept('a7')).isFalse;
      check(compiled.rules['oobPerm']!.accept('a7')).isFalse;
      check(compiled.rules['last']!.accept('a7')).isTrue;
      check(compiled.rules['swap']!.accept('a7z')).isTrue;

      final actionRes = runPlayground(compiled, '99', ruleName: 'withAction');
      check(actionRes.succeeded).isTrue;
      check(actionRes.value).equals('99');
    });

    test('preserves <String> on RepeatExpr so CharacterRepeater fires', () {
      final model = parsePeg('start = digit+.flatten() eof');
      final compiled = compileGrammar(model);
      final optimized = optimize(compiled.parser);
      final hasCharRepeater = allParser(optimized)
          .any((p) => p is RepeatingCharacterParser);
      check(hasCharRepeater).isTrue;
    });

    test('normalizes character classes with dash ranges and rejects empty negation', () {
      // Range starting at literal '-' (`[a\--z]`) must split cleanly instead of throwing.
      final model = parsePeg(r'start = [a\--z]+ eof');
      final compiled = compileGrammar(model);
      check(compiled.diagnostics).isEmpty;
      check(runPlayground(compiled, 'a-0Az').succeeded).isTrue;
      check(runPlayground(compiled, '!').succeeded).isFalse;

      // Empty negation `[^]` must report a FormatException diagnostic.
      check(() => normalizeCharClassPattern('^')).throws<FormatException>();
      final emptyNeg = compileGrammar(
        GrammarModel(
          rules: const [
            GrammarRule(name: 'start', expression: CharClassExpr('^')),
          ],
        ),
      );
      check(emptyNeg.diagnostics).isNotEmpty;

      // Escaped literal caret `[\^]` matches literal '^'.
      final literalCaret = compileGrammar(parsePeg(r'start = [\^] eof'));
      check(runPlayground(literalCaret, '^').succeeded).isTrue;
      check(runPlayground(literalCaret, 'a').succeeded).isFalse;
    });

    test(
      'computes isRuleNullable accurately on unreachable nullable rules',
      () {
        final model = parsePeg('''
        start = 'a' eof
        unreachableOpt = 'b'?
        unreachableReq = 'c'
      ''');
        final compiled = compileGrammar(model);
        check(compiled.isRuleNullable('start')).isFalse;
        check(compiled.isRuleNullable('unreachableOpt')).isTrue;
        check(compiled.isRuleNullable('unreachableReq')).isFalse;
      },
    );

    test('attributes lint issues to enclosing rule and includes LinterType.info intentionally', () {
      final model = parsePeg('''
        start = b eof
        b = 'hi'.flatten()
        dead = 'x'
      ''');
      final compiled = compileGrammar(model);
      final flattenIssues = compiled.lintIssues
          .where((i) => i.title == 'Unnecessary flatten')
          .toList();
      check(flattenIssues).isNotEmpty;
      check(compiled.owningRuleOf(flattenIssues.first.parser)).equals('b');
      check(compiled.ruleLintCount('start')).equals(0);
      check(compiled.ruleLintCount('b')).isGreaterThan(0);

      // LinterType.info issues (if emitted by linter) are excluded from default
      // warning/error count and included when includeInfo: true.
      final infoIssues = compiled.lintIssues
          .where((i) => i.type == LinterType.info)
          .toList();
      for (final info in infoIssues) {
        final owner = compiled.owningRuleOf(info.parser);
        if (owner != null) {
          check(compiled.ruleLintCount(owner, includeInfo: true))
              .isGreaterOrEqual(compiled.ruleLintCount(owner));
        }
      }
    });

    test('reports diagnose entries on failure', () {
      final model = parsePeg('''
        start = '(' digit+ ')' eof
      ''');
      final compiled = compileGrammar(model);
      final result = runPlayground(compiled, '(12x)');
      check(result.succeeded).isFalse;
      check(result.diagnoseEntries).isNotEmpty;
      check(result.diagnoseEntries.first.position).equals(3);
    });

    test('blocks left-recursive grammars via lint gate', () {
      final model = parsePeg('''
        start = expr eof
        expr = expr '+' term / term
        term = digit+
      ''');
      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isFalse;
      final result = runPlayground(compiled, '1+2');
      check(result.succeeded).isFalse;
      check(result.blockedByLintErrors).isTrue;
    });

    test('aborts catastrophic backtracking via step budget and preserves partial diagnostics', () {
      final model = parsePeg('''
        start = s eof
        s = 'a' s 'b' / 'a' s 'c' / 'd'
      ''');
      final compiled = compileGrammar(model);
      final result = runPlayground(compiled, '${'a' * 14}z', maxSteps: 200);
      check(result.succeeded).isFalse;
      check(result.stepLimitExceeded).isTrue;
      check(result.traceEntries).isNotEmpty;
      check(result.profileEntries).isNotEmpty;
      check(result.progressEntries).isNotEmpty;
      check(result.positionHits).isNotEmpty;
    });

    test('handles empty grammar and undefined references gracefully', () {
      final empty = compileGrammar(GrammarModel(rules: const []));
      check(empty.diagnostics).isNotEmpty;

      final undef = compileGrammar(parsePeg('start = missing'));
      check(undef.diagnostics).isNotEmpty;

      final badClass = compileGrammar(
        GrammarModel(
          rules: const [
            GrammarRule(name: 'start', expression: CharClassExpr('z-a')),
          ],
        ),
      );
      check(badClass.diagnostics).isNotEmpty;

      // Supplementary-plane braced escape in a character class reports a clean
      // diagnostic error rather than throwing an uncaught RangeError.
      check(() => normalizeCharClassPattern(r'\u{1F600}-\u{1F64F}'))
          .throws<FormatException>();
      final suppClass = compileGrammar(
        GrammarModel(
          rules: const [
            GrammarRule(
              name: 'start',
              expression: CharClassExpr(r'\u{1F600}-\u{1F64F}'),
            ),
          ],
        ),
      );
      check(suppClass.diagnostics).isNotEmpty;
    });

    test(
      'links FIRST and FOLLOW set entries back to owning production rules',
      () {
        final model = parsePeg('''
        start = expr eof
        expr = term (('+' / '-') term)*
        term = factor (('*' / '/') factor)*
        factor = '-' factor / primary
        primary = '(' expr ')' / number
        number = digit+
        unused = '!' digit+
      ''');
        final compiled = compileGrammar(model);

        final termAnalysis = compiled.analyzeRule('term');
        check(termAnalysis).isNotNull();
        final firstByLabel = {
          for (final entry in termAnalysis!.firstEntries)
            entry.label: entry.rules,
        };
        check(firstByLabel['"-"']).isNotNull().contains('factor');
        check(firstByLabel['"("']).isNotNull().contains('primary');
        check(firstByLabel['digit']).isNotNull().contains('number');
        check(termAnalysis.firstSet)
            .deepEquals([for (final e in termAnalysis.firstEntries) e.label]);

        final followByLabel = {
          for (final entry in termAnalysis.followEntries)
            entry.label: entry.rules,
        };
        check(followByLabel['"+"']).isNotNull().contains('expr');
        check(followByLabel['"-"']).isNotNull().contains('expr');
        check(followByLabel['")"']).isNotNull().contains('primary');
        check(followByLabel['eof']).isNotNull().contains('start');

        // Also works for unreachable rules.
        final unusedAnalysis = compiled.analyzeRule('unused');
        check(unusedAnalysis).isNotNull();
        final unusedFirst = {
          for (final entry in unusedAnalysis!.firstEntries)
            entry.label: entry.rules,
        };
        check(unusedFirst['"!"']).isNotNull().contains('unused');
      },
    );

    test('findTerminalTokenInRule locates escaped literals, classes, builtins, and .end/.trim', () {
      const source = r'''
start = val.end()
val = str / cls / ci / esc / builtins / trimmed
str = '\\u' '\r\n' '\x27' '\uFEFF'
cls = [^"\\] [\-+] [0-9A-Fa-f]
ci = 'a'i 'select'i
esc = '\\' '"'
builtins = any digit letter word uppercase lowercase whitespace newline position
trimmed = 'x'.trim()
''';
      final compiled = compileGrammar(parsePeg(source));

      String? matchedText(String rule, String label) {
        final hit = findTerminalTokensInRule(source, rule, label).firstOrNull;
        return hit == null ? null : source.substring(hit.start, hit.end);
      }

      // Verify actual FIRST/FOLLOW labels produced by analyzeRule match.
      final strFirst = compiled.analyzeRule('str')!.firstEntries;
      check(matchedText('str', strFirst.first.label)).equals(r"'\\u'");

      final clsFirst = compiled.analyzeRule('cls')!.firstEntries;
      check(matchedText('cls', clsFirst.first.label)).equals(r'[^"\\]');

      check(matchedText('str', r"'\r\n'")).equals(r"'\r\n'");
      check(matchedText('str', r'''"\'"''')).equals(r"'\x27'");
      check(matchedText('str', '"\uFEFF"')).equals(r"'\uFEFF'");
      check(matchedText('cls', '[+-]')).equals(r'[\-+]');
      check(matchedText('cls', '[0-9A-Fa-f]')).equals('[0-9A-Fa-f]');
      check(matchedText('ci', '"a" (case-insensitive)')).equals("'a'i");
      check(matchedText('ci', "'select'i")).equals("'select'i");
      check(matchedText('esc', r'"\\"')).equals(r"'\\'");
      check(matchedText('esc', r'"\""')).equals('\'"\'');
      check(matchedText('builtins', 'input')).equals('any');
      check(matchedText('builtins', 'digit')).equals('digit');
      check(matchedText('builtins', 'letter')).equals('letter');
      check(matchedText('builtins', 'letter or digit')).equals('word');
      check(matchedText('builtins', 'uppercase letter')).equals('uppercase');
      check(matchedText('builtins', 'lowercase letter')).equals('lowercase');
      check(matchedText('builtins', 'whitespace')).equals('whitespace');
      check(matchedText('builtins', 'newline')).equals('newline');
      check(matchedText('builtins', 'position')).equals('position');
      // Fallbacks when eof/whitespace originate from .end() / .trim().
      check(matchedText('start', 'eof')).equals('end');
      check(matchedText('trimmed', 'whitespace')).equals('trim');
    });

    test('findRuleReferencesInRule returns exact locations and snippets', () {
      const source = '''start = expr '+'
  expr
expr = digit / atom
atom = 'x'
digit = '0'
wrap(item) = item ',' item
''';
      final startRefs = findRuleReferencesInRule(source, 'start', 'expr');
      check(startRefs).length.equals(2);
      check(startRefs[0].line).equals(0);
      check(startRefs[0].column).equals(8);
      check(source.substring(startRefs[0].start, startRefs[0].end))
          .equals('expr');
      check(startRefs[0].snippet).equals("start = expr '+'");
      check(startRefs[1].line).equals(1);
      check(startRefs[1].column).equals(2);
      check(startRefs[1].snippet).equals('expr');

      // Rule shadowing builtin name (`digit`) still matches.
      final digitRefs = findRuleReferencesInRule(source, 'expr', 'digit');
      check(digitRefs).length.equals(1);
      check(digitRefs.single.line).equals(2);
      check(digitRefs.single.column).equals(7);
      check(digitRefs.single.snippet).equals('expr = digit / atom');

      // Shadowed parameter names are not top-level rule references.
      final paramRefs = findRuleReferencesInRule(source, 'wrap', 'item');
      check(paramRefs).isEmpty;

      // Unknown rule returns empty list.
      check(findRuleReferencesInRule(source, 'missing', 'expr')).isEmpty;
      check(findRuleReferencesInRule(source, 'start', 'missing')).isEmpty;
    });

    test('findTerminalTokensInRule returns all matches and fallbacks', () {
      const source = '''start = 'a'
  / 'a'
trimmed = 'x'.trim()
''';
      final aMatches = findTerminalTokensInRule(source, 'start', '"a"');
      check(aMatches).length.equals(2);
      check(aMatches[0].line).equals(0);
      check(aMatches[0].column).equals(8);
      check(aMatches[0].snippet).equals("start = 'a'");
      check(aMatches[1].line).equals(1);
      check(aMatches[1].column).equals(4);
      check(aMatches[1].snippet).equals("/ 'a'");

      final trimMatches = findTerminalTokensInRule(
        source,
        'trimmed',
        'whitespace',
      );
      check(trimMatches).length.equals(1);
      check(source.substring(trimMatches.single.start, trimMatches.single.end))
          .equals('trim');
      check(trimMatches.single.snippet).equals("trimmed = 'x'.trim()");
    });

    test('uses lexical scoping for parameterized rules', () {
      final model = parsePeg('''
start = f('X') eof
a = 'hello'
f(a) = g('Y')
g(b) = a b
''');
      final compiled = compileGrammar(model);
      check(runPlayground(compiled, 'helloY').succeeded).isTrue;
      check(runPlayground(compiled, 'XY').succeeded).isFalse;
    });

    test('selects first non-parameterized rule when a macro comes first', () {
      final model = parsePeg('''
tok(p) = p.trim()
start_expr = tok('ok') eof
''');
      check(model.effectiveStartRule).equals('start_expr');
      final compiled = compileGrammar(model);
      check(compiled.startRule).equals('start_expr');
      check(runPlayground(compiled, ' ok ').succeeded).isTrue;
    });

    test(
      'captures exact rule wrapper even when another rule uses .label()',
      () {
        final model = parsePeg('''
start = first second eof
first = 'a'.label('second')
second = 'b'
''');
        final compiled = compileGrammar(model);
        final secondTarget = compiled.rules['second']!;
        check(secondTarget.parse('b')).isA<Success>();
        check(secondTarget.parse('a')).isA<Failure>();
      },
    );

    test('warns when .pick or .permute wraps a SeparatedExpr', () {
      final model = parsePeg('''
start = (digit % ',').pick(0) / (digit % ',').permute(0)
''');
      final compiled = compileGrammar(model);
      final warnings = compiled.diagnostics
          .where((d) => d.severity == DiagnosticSeverity.warning)
          .toList();
      check(warnings.length).equals(2);
    });

    test('computes infoLintIssues lazily', () {
      final model = parsePeg('''
start = a b eof
a = 'x' 'y'
b = 'x' 'y'
''');
      final compiled = compileGrammar(model);
      check(compiled.hasComputedInfoLints).isFalse;
      final info = compiled.infoLintIssues;
      check(compiled.hasComputedInfoLints).isTrue;
      check(info).isNotEmpty;
    });

    test('Diagnose captures leaf farthest failure outside rule boundaries', () {
      final model = parsePeg("start = ('foo' 'bar') / 'baz'");
      final compiled = compileGrammar(model);
      final res = runPlayground(compiled, 'foo x', labeledOnlyTrace: true);
      check(res.succeeded).isFalse;
      check(res.diagnoseEntries.any((e) => e.position == 3)).isTrue;
    });

    test('Profile does not double-count recursive inclusive time', () {
      final model = parsePeg('''
start = expr eof
expr = '(' expr ')' / 'x'
''');
      final compiled = compileGrammar(model);
      final input = '${'(' * 25}x${')' * 25}';
      final res = runPlayground(compiled, input);
      check(res.succeeded).isTrue;
      final startEntry = res.profileEntries.firstWhere(
        (e) => e.label == 'start',
      );
      final exprEntry = res.profileEntries.firstWhere((e) => e.label == 'expr');
      check(exprEntry.elapsedMicroseconds)
          .isLessOrEqual(startEntry.elapsedMicroseconds + 10000);
    });

    test('supports customParser (e.g. optimized) and custom maxSteps', () {
      final model = parsePeg('''
start = expr eof
expr = (digit+ / 'x')
''');
      final compiled = compileGrammar(model);
      final optimized = optimize(compiled.parser);
      final res = runPlayground(
        compiled,
        '12345',
        customParser: optimized,
        maxSteps: 5000,
      );
      check(res.succeeded).isTrue;
      check(res.stepLimitExceeded).isFalse;
      final limited = runPlayground(
        compiled,
        '12345',
        customParser: optimized,
        maxSteps: 1,
      );
      check(limited.succeeded).isFalse;
      check(limited.stepLimitExceeded).isTrue;
    });

    test('honors ChoiceFailureJoiner and trailing SeparatedExpr', () {
      final choiceModel = parsePeg('''
last = ('a' 'b' / 'c') eof
farthest = ('a' 'b' / 'c').failureJoiner(selectFarthest) eof
''');
      final lastRes = runPlayground(
        compileGrammar(choiceModel),
        'ax',
        ruleName: 'last',
      );
      final farRes = runPlayground(
        compileGrammar(choiceModel),
        'ax',
        ruleName: 'farthest',
      );
      check(lastRes.succeeded).isFalse;
      check(farRes.succeeded).isFalse;
      check(lastRes.failurePosition).equals(0);
      check(farRes.failurePosition).equals(1);

      final trailModel = parsePeg("start = (letter %+ ',').trailing() eof");
      final compiledTrail = compileGrammar(trailModel);
      check(runPlayground(compiledTrail, 'a,b').succeeded).isTrue;
      check(runPlayground(compiledTrail, 'a,b,').succeeded).isTrue;
      check(runPlayground(compiledTrail, 'a,,b').succeeded).isFalse;

      final optTrailModel = parsePeg("start = (letter % ',').trailing() eof");
      final compiledOptTrail = compileGrammar(optTrailModel);
      check(runPlayground(compiledOptTrail, '').succeeded).isTrue;
      check(runPlayground(compiledOptTrail, 'a').succeeded).isTrue;
      check(runPlayground(compiledOptTrail, 'a,').succeeded).isTrue;
      check(runPlayground(compiledOptTrail, 'a,b,').succeeded).isTrue;
      check(runPlayground(compiledOptTrail, ',').succeeded).isFalse;
    });

    test('describeParser formats composite parsers without runtimeType', () {
      check(describeParser([char('a'), char('b')].toChoiceParser()))
          .equals('choice(2)');
      check(describeParser(seq2(char('a'), char('b')))).equals('sequence(2)');
      check(describeParser(char('a').optional())).equals('optional');
      check(describeParser(char('a').flatten())).equals('.flatten');
      check(describeParser(char('a').trim())).equals('.trim');
      check(describeParser(char('a').token())).equals('.token');
      check(describeParser(char('a').end())).equals('.end');
      check(describeParser(char('a').skip(before: char(' ')))).equals('.skip');
      check(describeParser(char('a').and())).equals('&');
      check(describeParser(char('a').not())).equals('!');
      check(describeParser(char('a').starSeparated(char(','))))
          .equals('separated(0..*)');
      check(describeParser(char('a').starLazy(char('b')))).equals('lazy(0..*)');
      check(describeParser(char('a').starGreedy(char('b'))))
          .equals('greedy(0..*)');
      check(describeParser(char('a').plus())).equals('repeat(1..*)');
      check(describeParser(char('a').map((v) => v))).equals('.map');
      check(describeParser(char('a').where((v) => true))).equals('.where');
      check(describeParser(char('a').cast<String>())).equals('.cast');
      check(describeParser(char('a').star().castList<String>()))
          .equals('.castList');
      check(describeParser(char('a').constant(1))).equals('.constant');
      check(describeParser(char('a').star().pick(0))).equals('.pick(0)');
      check(describeParser(char('a').star().permute([1, 0])))
          .equals('.permute(1, 0)');
      check(describeParser(undefined())).equals('ref');
    });
  });
}
