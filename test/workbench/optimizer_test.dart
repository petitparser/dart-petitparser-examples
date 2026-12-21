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
        start = item eof
        item = ('a' / 'b' / 'c') ('x'? )?
        dup = digit+.flatten().flatten()
      ''', name: 'OptDemo');
        final compiled = compileGrammar(model);

        final result = optimizeGrammar(compiled);
        check(result.beforeNodeCount).isGreaterThan(result.afterNodeCount);
        check(result.changes).isNotEmpty;
        check(result.simplifiedRuleCount).isGreaterThan(0);

        check(runPlayground(compiled, 'b').succeeded).isTrue;

        final recompiled = compileGrammar(result.optimizedModel);
        check(recompiled.isSafeToRun).isTrue;
        check(runPlayground(recompiled, 'a').succeeded).isTrue;
        check(runPlayground(recompiled, 'cx').succeeded).isTrue;
        check(runPlayground(recompiled, 'z').succeeded).isFalse;

        final dartCode = exportDartGrammar(result.optimizedModel);
        check(dartCode).contains('class OptDemoDefinition');
        check(parseDart(dartCode).declarations).isNotEmpty;
      },
    );

    test(
      'reaches a fixed point on RepeatingCharacterParser without no-op loop',
      () {
        final model = parsePeg('start = digit+.flatten() eof');
        final firstOpt = optimizeGrammar(compileGrammar(model));
        check(printPegRule(firstOpt.optimizedModel.ruleByName('start')!))
            .contains('digit.plusString()');

        // Optimizing the already-optimized model must produce 0 changed rules!
        final secondOpt = optimizeGrammar(
          compileGrammar(firstOpt.optimizedModel),
        );
        check(secondOpt.simplifiedRuleCount).equals(0);
      },
    );

    test('preserves parameterized rules when running Apply All', () {
      final model = parsePeg('''
start = wrap(digit+) eof
wrap(inner) = '(' inner ')'
''');
      final opt = optimizeGrammar(compileGrammar(model));
      check(opt.optimizedModel.ruleByName('wrap')).isNotNull();
      check(opt.optimizedModel.ruleByName('wrap')!.parameterNames)
          .deepEquals(['inner']);

      final recompiled = compileGrammar(opt.optimizedModel);
      check(recompiled.isSafeToRun).isTrue;
      check(runPlayground(recompiled, '(42)').succeeded).isTrue;
    });

    test('supports full label-removing optimization mode', () {
      final model = parsePeg('''
        start = a eof
        a = b
        b = 'x' / 'y' / 'z'
      ''');
      final compiled = compileGrammar(model);
      final inlined = optimizeGrammar(compiled, removeLabels: true);
      check(inlined.afterNodeCount).isLessThan(inlined.beforeNodeCount);
      check(inlined.optimizedParser.accept('y')).isTrue;
    });

    test('preserves actions, comments, portable combinators, and metadata across optimization', () {
      final model = parsePeg(r'''
// Grammar-level doc
grammar OptActionDefinition(dart)
header {
  import 'dart:math';
}
member {
  int k = 1;
}

// Start rule doc
start: int = (position item eof).pick(1)

// Item doc
item: int = /* tag */ ('a' / 'b' / 'c').where({ (c) => c != "z" }, message: 'bad').map { (c) => c.codeUnitAt(0) }
''');
      final compiled = compileGrammar(model);

      for (final removeLabels in [false, true]) {
        final opt = optimizeGrammar(compiled, removeLabels: removeLabels);
        final out = opt.optimizedModel;
        check(out.definitionName).equals(model.definitionName);
        check(out.language).equals('dart');
        check(out.headers).deepEquals(model.headers);
        check(out.members).deepEquals(model.members);
        check(out.docComment).equals('Grammar-level doc');

        final startRule = out.ruleByName('start')!;
        check(startRule.docComment).equals('Start rule doc');
        check(startRule.type).equals('int');

        final peg = printPeg(out);
        check(peg).contains('grammar OptActionDefinition(dart)');
        check(peg).contains('position');
        check(peg).contains('.pick(1)');
        check(peg).contains('/* tag */');
        check(peg).contains('.where(');
        check(peg).contains('.map {');
        check(peg).contains('[a-c]');

        final dartCode = exportDartGrammar(opt.optimizedModel);
        check(
          dartCode,
        ).contains('class OptActionDefinition extends GrammarDefinition<int>');
        check(dartCode).contains(".where((c) => c != \"z\", message: 'bad')");
        check(dartCode).contains('.map((c) => c.codeUnitAt(0))');
        check(parseDart(dartCode).declarations).isNotEmpty;
      }
    });

    test('preserves Latin-1 / Unicode char classes and handles cyclic grammars safely', () {
      final latinModel = parsePeg(r'start = [\x00-\xff]+ eof');
      final latinCompiled = compileGrammar(latinModel);
      final latinOpt = optimizeGrammar(latinCompiled);
      final latinRecompiled = compileGrammar(latinOpt.optimizedModel);
      check(runPlayground(latinRecompiled, '\u00ff').succeeded).isTrue;

      final cyclicModel = parsePeg('''
          start = expr eof
          expr = expr '+' digit / digit
        ''');
      final cyclicCompiled = compileGrammar(cyclicModel);
      final cyclicOpt = optimizeGrammar(cyclicCompiled);
      check(cyclicOpt.optimizedModel.rules).isNotEmpty;
    });

    test('does not synthesize unreachable helper rules for identical typed action rule bodies', () {
      final model = parsePeg('''
grammar SameBody(dart)
start: String = a / b
a: String = (/* note */ 'x' 'y').map { (p, q) => p + q }
b: String = (/* note */ 'x' 'y').map { (p, q) => p + q }
''');
      final opt = optimizeGrammar(compileGrammar(model));
      check(opt.optimizedModel.ruleByName('rule_1')).isNull;
      final dart = exportDartGrammar(opt.optimizedModel);
      check(dart).contains(
        "Parser<String> a() => seq2(/* note */ char('x'), char('y')).map2((p, q) => p + q);",
      );
      check(dart).contains(
        "Parser<String> b() => seq2(/* note */ char('x'), char('y')).map2((p, q) => p + q);",
      );
    });

    test('reports human-readable reasons and supports single-rule apply', () {
      final model = parsePeg('''
        start = chars lit flat eof
        chars = 'a' / 'b' / 'c'
        lit = ('h' 'i').flatten('hi')
        flat = 'ok'.flatten()
      ''');
      final compiled = compileGrammar(model);
      final opt = optimizeGrammar(compiled);

      final charsDiff = opt.ruleDiffs.firstWhere((d) => d.ruleName == 'chars');
      check(charsDiff.changed).isTrue;
      check(
        charsDiff.reasons.any(
          (r) => r.contains('Merged character choice alternatives'),
        ),
      ).isTrue;

      final litDiff = opt.ruleDiffs.firstWhere((d) => d.ruleName == 'lit');
      check(litDiff.changed).isTrue;
      check(
        litDiff.reasons.any((r) => r.contains('Merged consecutive literals')),
      ).isTrue;

      final flatDiff = opt.ruleDiffs.firstWhere((d) => d.ruleName == 'flat');
      check(flatDiff.changed).isTrue;
      check(flatDiff.reasons.any((r) => r.contains('redundant .flatten()')))
          .isTrue;

      final partial = applyRuleOptimization(model, opt, 'lit');
      check(printPegRule(partial.ruleByName('lit')!)).equals("lit = 'hi'");
      check(printPegRule(partial.ruleByName('chars')!))
          .equals("chars = 'a' / 'b' / 'c'");
      check(printPegRule(partial.ruleByName('flat')!))
          .equals("flat = 'ok'.flatten()");
    });

    test(
      'assigns sequential indices and applies a single change in isolation',
      () {
        final model = parsePeg('''
        start = multi other eof
        multi = ('a' / 'b' / 'c') ('h' 'i').flatten('hi')
        other = 'ok'.flatten()
      ''');
        final compiled = compileGrammar(model);
        final opt = optimizeGrammar(compiled);

        check(opt.changes.length).isGreaterOrEqual(3);
        for (var i = 0; i < opt.changes.length; i++) {
          check(opt.changes[i].index).equals(i);
        }

        final litChange = opt.changes.firstWhere(
          (c) =>
              c.ruleName == 'multi' &&
              c.reason.contains('Merged consecutive literals'),
        );
        final updated = applyOptimizationChange(compiled, opt, litChange.index);

        // Only the literal-merge rewrite inside `multi` should be applied.
        final multiPeg = printPegRule(updated.ruleByName('multi')!);
        check(multiPeg).contains("'hi'");
        check(multiPeg).contains("'a' / 'b' / 'c'");
        // `other` must remain untouched.
        check(printPegRule(updated.ruleByName('other')!))
            .equals("other = 'ok'.flatten()");

        // Out-of-range index returns the original model unchanged.
        check(applyOptimizationChange(compiled, opt, -1)).equals(model);
        check(applyOptimizationChange(compiled, opt, 9999)).equals(model);
      },
    );

    test(
      'optimizeRuleParser caches label-preserving parsers for non-start rules',
      () {
        final model = parsePeg('''
start = used eof
used = 'a' 'b' / 'c'
unused = ('x' / 'y' / 'z') '!'
''');
        final compiled = compileGrammar(model);
        final opt = optimizeGrammar(compiled);

        final startParser = optimizeRuleParser(compiled, opt, 'start');
        check(identical(startParser, opt.optimizedParser)).isTrue;

        final usedFirst = optimizeRuleParser(compiled, opt, 'used');
        final usedSecond = optimizeRuleParser(compiled, opt, 'used');
        check(identical(usedFirst, usedSecond)).isTrue;
        check(usedFirst.accept('ab')).isTrue;
        check(usedFirst.accept('c')).isTrue;

        final unusedFirst = optimizeRuleParser(compiled, opt, 'unused');
        final unusedSecond = optimizeRuleParser(compiled, opt, 'unused');
        check(identical(unusedFirst, unusedSecond)).isTrue;
        check(unusedFirst.accept('y!')).isTrue;
        final trace = runPlayground(
          compiled,
          'y!',
          ruleName: 'unused',
          customParser: unusedFirst,
          labeledOnlyTrace: true,
        );
        check(trace.succeeded).isTrue;
        check(trace.traceEntries.any((e) => e.label == 'unused')).isTrue;
      },
    );
  });
}
