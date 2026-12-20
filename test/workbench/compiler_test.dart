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

    test('supports parameterized rules', () {
      final model = parsePeg('''
        start <- wrapped(digit+) eof
        wrapped(p) <- '(' p ')'
      ''');
      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, '(42)').succeeded).isTrue;
      check(runPlayground(compiled, '42').succeeded).isFalse;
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
