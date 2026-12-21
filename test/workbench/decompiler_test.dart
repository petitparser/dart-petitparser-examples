import 'package:checks/checks.dart';
import 'package:petitparser/petitparser.dart';
import 'package:petitparser_examples/json.dart';
import 'package:petitparser_examples/math.dart';
import 'package:petitparser_examples/uri.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('decompileParser', () {
    test('decompiles live JsonDefinition().build() cleanly', () {
      final model = decompileParser(JsonDefinition().build(), name: 'Json');
      check(model.rules).isNotEmpty;
      check(model.effectiveStartRule).isNotNull();
      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;
      check(
        runPlayground(compiled, '{"ok": true, "nums": [1, 2, 3]}').succeeded,
      ).isTrue;
    });

    test('decompiles live uri and mathParser', () {
      final uriModel = decompileParser(uri, name: 'Uri');
      check(uriModel.rules).isNotEmpty;
      final uriPeg = printPeg(uriModel);
      check(parsePeg(uriPeg).rules).isNotEmpty;

      final mathModel = decompileParser(mathParser, name: 'Math');
      check(mathModel.rules).isNotEmpty;
      check(compileGrammar(mathModel).isSafeToRun).isTrue;
    });

    test('preserves LabeledParser names, character classes, and high-BMP Unicode ranges', () {
      final root = seq4(
        digit().plusString().labeled('number'),
        pattern('a-f').times(2).labeled('hexPair'),
        pattern('\u0300-\u036f').labeled('combining'),
        pattern('\u0100-\u04ff\u0600-\ufffd').labeled('wideBmp'),
      ).end();
      final model = decompileParser(root, name: 'Sample');
      check(model.ruleByName('number')).isNotNull();
      check(model.ruleByName('hexPair')).isNotNull();
      check(model.ruleByName('combining')).isNotNull();
      check(model.ruleByName('wideBmp')).isNotNull();

      final compiled = compileGrammar(model);
      check(runPlayground(compiled, '42ab\u0301\u0410').succeeded).isTrue;
      check(runPlayground(compiled, '42ab\u0301\u0627').succeeded).isTrue;
      check(runPlayground(compiled, '42ab\u02ff\u0410').succeeded).isFalse;
      check(runPlayground(compiled, '42ab\u0301\u0550').succeeded).isFalse;
      check(runPlayground(compiled, '42zz\u0301\u0410').succeeded).isFalse;
    });

    test('decompiles RepeatingCharacterParser to RepeatExpr(asString: true) with message', () {
      final root = seq4(
        digit().plusString(message: 'digits expected').labeled('p'),
        letter().starString().labeled('s'),
        word().timesString(3).labeled('t'),
        digit().repeatString(2, 4).labeled('r'),
      ).end();
      final model = decompileParser(root, name: 'CharRep');
      final pExpr = model.ruleByName('p')!.expression as RepeatExpr;
      check(pExpr.asString).isTrue;
      check(pExpr.min).equals(1);
      check(pExpr.max).isNull;
      check(pExpr.message).equals('digits expected');

      final peg = printPeg(model);
      check(peg).contains("digit.plusString(message: 'digits expected')");
      check(peg).contains('letter.starString()');
      check(peg).contains('word.timesString(3)');
      check(peg).contains('digit.repeatString(2, 4)');

      final recompiled = compileGrammar(parsePeg(peg));
      check(runPlayground(recompiled, '12abc_1299').succeeded).isTrue;
      check(runPlayground(recompiled, 'x', ruleName: 'p').failureMessage)
          .equals('digits expected');
    });

    test('decompiles greedy/lazy repeaters, separated lists, lookahead, and modifiers', () {
      final root = [
        seq3(
          string('/*'),
          any().starLazy(string('*/')),
          string('*/'),
        ).labeled('lazyComment'),
        seq2(any().plusGreedy(char('!')), char('!')).labeled('greedyBang'),
        digit().plusSeparated(char(',')).labeled('sepList'),
        digit().repeatSeparated(char(';'), 2, 3).labeled('boundedSep'),
        seq2(letter().and(), word()).labeled('posLa'),
        seq2(digit().not(), any()).labeled('negLa'),
        char('x').optional().labeled('opt'),
        char('y').trim(char(' '), char('\t')).labeled('asymTrim'),
        char('z').skip(before: char('('), after: char(')')).labeled('skipped'),
        word().plus().token().labeled('tok'),
        word().plus().flatten(message: 'word expected').labeled('flat'),
        string('hi', ignoreCase: true).labeled('ciStr'),
        failure(message: 'nope').labeled('fail'),
        seq4(
          uppercase(),
          lowercase(),
          newline(),
          epsilon(),
        ).labeled('builtins'),
      ].toChoiceParser().end();

      final model = decompileParser(root, name: 'AllCombinators');
      final peg = printPeg(model);
      final reparsed = parsePeg(peg);
      final compiled = compileGrammar(reparsed);
      check(compiled.isSafeToRun).isTrue;

      check(
        runPlayground(compiled, '/* hi */', ruleName: 'lazyComment').succeeded,
      ).isTrue;
      check(runPlayground(compiled, 'a!b!', ruleName: 'greedyBang').succeeded)
          .isTrue;
      check(runPlayground(compiled, '1,2,3', ruleName: 'sepList').succeeded)
          .isTrue;
      check(runPlayground(compiled, '1;2', ruleName: 'boundedSep').succeeded)
          .isTrue;
      check(runPlayground(compiled, '1', ruleName: 'boundedSep').succeeded)
          .isFalse;
      check(runPlayground(compiled, 'a', ruleName: 'posLa').succeeded).isTrue;
      check(runPlayground(compiled, '1', ruleName: 'posLa').succeeded).isFalse;
      check(runPlayground(compiled, 'a', ruleName: 'negLa').succeeded).isTrue;
      check(runPlayground(compiled, '1', ruleName: 'negLa').succeeded).isFalse;
      check(runPlayground(compiled, '', ruleName: 'opt').succeeded).isTrue;
      check(runPlayground(compiled, ' y\t', ruleName: 'asymTrim').succeeded)
          .isTrue;
      check(runPlayground(compiled, '(z)', ruleName: 'skipped').succeeded)
          .isTrue;
      check(runPlayground(compiled, 'abc', ruleName: 'tok').succeeded).isTrue;
      check(runPlayground(compiled, 'abc', ruleName: 'flat').succeeded).isTrue;
      check(runPlayground(compiled, 'HI', ruleName: 'ciStr').succeeded).isTrue;
      check(runPlayground(compiled, 'x', ruleName: 'fail').succeeded).isFalse;
      check(runPlayground(compiled, 'Aa\n', ruleName: 'builtins').succeeded)
          .isTrue;
    });

    test('breaks cycles and deduplicates unlabeled shared sub-parsers', () {
      final expr = undefined<Object?>();
      final sharedAtom = seq2(char('<'), digit()).flatten();
      expr.set(
        [
          seq3(char('('), expr, char(')')),
          seq2(sharedAtom, sharedAtom),
        ].toChoiceParser(),
      );
      final model = decompileParser(expr.end(), name: 'Cyclic');
      // Cycle and shared node must produce named rules and terminate cleanly.
      check(model.rules.length).isGreaterOrEqual(2);
      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, '((<1<2))').succeeded).isTrue;
    });

    test(
      'decompiles PickParser, PermuteParser, and PositionParser faithfully',
      () {
        final root = seq3(
          position(),
          [char('('), digit(), char(')')].toSequenceParser().pick(1),
          [letter(), digit()].toSequenceParser().permute(const [1, 0]),
        ).end();
        final model = decompileParser(root, name: 'Portable');
        final peg = printPeg(model);
        check(peg).contains('position');
        check(peg).contains('.pick(1)');
        check(peg).contains('.permute(1, 0)');

        final recompiled = compileGrammar(parsePeg(peg));
        check(recompiled.isSafeToRun).isTrue;
        final res = runPlayground(recompiled, '(5)a9');
        check(res.succeeded).isTrue;
        check(res.value).isA<List<Object?>>().deepEquals([
          0,
          '5',
          ['9', 'a'],
        ]);
      },
    );

    test('preserves ChoiceParser failureJoiner on decompilation', () {
      final parser = [
        string('ab'),
        string('ac'),
      ].toChoiceParser(failureJoiner: selectFarthest);
      final model = decompileParser(parser, name: 'Joiner');
      check((model.ruleByName('start')!.expression as ChoiceExpr).failureJoiner)
          .equals(ChoiceFailureJoiner.selectFarthest);
      check(printPeg(model)).contains('.failureJoiner(selectFarthest)');
    });

    test('preserves optionalWith, trailing separated, end message, and inline labels', () {
      const peg = '''
start = (opt / list / zeroList / tagged).end('must finish')
opt = digit.optionalWith { '0' }
list = (letter %+ ',').trailing()
zeroList = (letter % ',').trailing()
tagged = 'hi'.label('greeting')
''';
      final model = parsePeg(peg);
      final compiled = compileGrammar(model);
      final decompiled = decompileParser(
        compiled.parser,
        ruleNames: compiled.rules.keys.toSet(),
      );
      check(decompiled.ruleByName('greeting')).isNull;
      check(printPegRule(decompiled.ruleByName('opt')!))
          .contains(".optionalWith { '0' }");
      check(printPegRule(decompiled.ruleByName('list')!))
          .contains("(letter %+ ',').trailing()");
      check(printPegRule(decompiled.ruleByName('zeroList')!))
          .contains("(letter % ',').trailing()");
      check(printPegRule(decompiled.ruleByName('start')!))
          .contains(".end('must finish')");
      check(printPegRule(decompiled.ruleByName('tagged')!))
          .contains(".label('greeting')");
    });
  });
}
