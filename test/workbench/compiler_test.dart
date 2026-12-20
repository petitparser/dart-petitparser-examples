import 'package:checks/checks.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('compileGrammar & runPlayground', () {
    test('compiles and runs valid PEG grammar with trace', () {
      final model = parsePeg('''
        start <- expr eof
        expr <- number ('+' number)*
        number <- digit+@flatten@trim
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
      // `@trim` on `number` consumes the trailing space after `34`.
      check(partial.matchedPosition).equals(8);
    });

    test('supports parameterized rules with typed parameters', () {
      final model = parsePeg('''
        start <- wrapped(digit+) eof
        wrapped(@type('List<String>') p) <- '(' p ')'
      ''');
      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, '(42)').succeeded).isTrue;
      check(runPlayground(compiled, '42').succeeded).isFalse;
    });

    test('executes @pick, @permute, and position live in Playground', () {
      final model = parsePeg('''
        start <- ('(' digit+@flatten ')') @pick(1) eof
        last <- (letter digit) @pick(-1)
        swap <- (letter digit letter) @permute(2, 0, -2)
        pos <- 'ab' position 'cd'
        oob <- (letter digit) @pick(5)
        withAction <- /* inline */ digit+@flatten @map('int.parse')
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

      final oobRes = runPlayground(compiled, 'a7', ruleName: 'oob');
      check(oobRes.succeeded).isFalse;

      final actionRes = runPlayground(compiled, '99', ruleName: 'withAction');
      check(actionRes.succeeded).isTrue;
      check(actionRes.value).equals('99');
    });

    test('attributes lint issues to their nearest enclosing rule', () {
      final model = parsePeg('''
        start <- b eof
        b <- 'hi'@flatten
      ''');
      final compiled = compileGrammar(model);
      final flattenIssues = compiled.lintIssues
          .where((i) => i.title == 'Unnecessary flatten')
          .toList();
      check(flattenIssues).isNotEmpty;
      check(compiled.owningRuleOf(flattenIssues.first.parser)).equals('b');
      check(compiled.ruleLintCount('start')).equals(0);
      check(compiled.ruleLintCount('b')).isGreaterThan(0);
    });

    test('reports diagnose entries on failure', () {
      final model = parsePeg('''
        start <- '(' digit+ ')' eof
      ''');
      final compiled = compileGrammar(model);
      final result = runPlayground(compiled, '(12x)');
      check(result.succeeded).isFalse;
      check(result.diagnoseEntries).isNotEmpty;
      check(result.diagnoseEntries.first.position).equals(3);
    });

    test('blocks left-recursive grammars via lint gate', () {
      final model = parsePeg('''
        start <- expr eof
        expr <- expr '+' term / term
        term <- digit+
      ''');
      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isFalse;
      final result = runPlayground(compiled, '1+2');
      check(result.succeeded).isFalse;
      check(result.blockedByLintErrors).isTrue;
    });

    test('aborts catastrophic backtracking via step budget', () {
      final model = parsePeg('''
        start <- s eof
        s <- 'a' s 'b' / 'a' s 'c' / 'd'
      ''');
      final compiled = compileGrammar(model);
      final result = runPlayground(compiled, '${'a' * 14}z', maxSteps: 200);
      check(result.succeeded).isFalse;
      check(result.stepLimitExceeded).isTrue;
    });

    test('handles empty grammar and undefined references gracefully', () {
      final empty = compileGrammar(const GrammarModel(rules: []));
      check(empty.diagnostics).isNotEmpty;

      final undef = compileGrammar(parsePeg('start <- missing'));
      check(undef.diagnostics).isNotEmpty;

      final badClass = compileGrammar(
        const GrammarModel(
          rules: [GrammarRule(name: 'start', expression: CharClassExpr('z-a'))],
        ),
      );
      check(badClass.diagnostics).isNotEmpty;
    });
  });
}
