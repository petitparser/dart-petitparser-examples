import 'package:checks/checks.dart';
import 'package:petitparser/petitparser.dart';
import 'package:petitparser_examples/dart.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('optimizeGrammar', () {
    test(
      'simplifies character choices, redundant optionals, and exports Dart 3',
      () {
        final model = parsePeg('''
        start <- item eof
        item <- ('a' / 'b' / 'c') ('x'? )?
        dup <- digit+@flatten@flatten
      ''', name: 'OptDemo');
        final compiled = compileGrammar(model);

        final result = optimizeGrammar(compiled);
        check(result.beforeNodeCount).isGreaterThan(result.afterNodeCount);
        check(result.fullyInlinedNodeCount)
            .isLessOrEqual(result.afterNodeCount);
        check(result.changes).isNotEmpty;
        check(result.simplifiedRuleCount).isGreaterThan(0);

        // Original compiled parser must remain untouched and runnable.
        check(runPlayground(compiled, 'b').succeeded).isTrue;

        // Optimized parser must accept the same language.
        final recompiled = compileGrammar(result.optimizedModel);
        check(recompiled.isSafeToRun).isTrue;
        check(runPlayground(recompiled, 'a').succeeded).isTrue;
        check(runPlayground(recompiled, 'cx').succeeded).isTrue;
        check(runPlayground(recompiled, 'z').succeeded).isFalse;

        // Exported optimized Dart 3 must parse cleanly with lib/dart.dart.
        final dartCode = result.exportDart();
        check(dartCode).contains('class OptDemoDefinition');
        check(parseDart(dartCode).declarations).isNotEmpty;
      },
    );

    test('supports full label-removing optimization mode', () {
      final model = parsePeg('''
        start <- a eof
        a <- b
        b <- 'x' / 'y' / 'z'
      ''');
      final compiled = compileGrammar(model);
      final inlined = optimizeGrammar(compiled, removeLabels: true);
      check(inlined.afterNodeCount).isLessThan(inlined.beforeNodeCount);
      check(inlined.afterNodeCount).equals(inlined.fullyInlinedNodeCount);
      check(inlined.optimizedParser.accept('y')).isTrue;
    });

    test('preserves Latin-1 / Unicode char classes and handles cyclic grammars safely', () {
      final latinModel = parsePeg(r'start <- [\x00-\xff]+ eof');
      final latinCompiled = compileGrammar(latinModel);
      final latinOpt = optimizeGrammar(latinCompiled);
      final latinRecompiled = compileGrammar(latinOpt.optimizedModel);
      check(runPlayground(latinRecompiled, '\u00ff').succeeded).isTrue;

      final cyclicModel = parsePeg('''
          start <- expr eof
          expr <- expr '+' digit / digit
        ''');
      final cyclicCompiled = compileGrammar(cyclicModel);
      final cyclicOpt = optimizeGrammar(cyclicCompiled);
      check(cyclicOpt.optimizedModel.rules).isNotEmpty;
    });
  });
}
