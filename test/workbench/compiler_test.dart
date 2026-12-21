import 'package:checks/checks.dart';
import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';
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
  });
}
