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

    test('preserves LabeledParser names and character classes', () {
      final root = seq2(
        digit().plusString().labeled('number'),
        pattern('a-f').times(2).labeled('hexPair'),
      ).end();
      final model = decompileParser(root, name: 'Sample');
      check(model.ruleByName('number')).isNotNull();
      check(model.ruleByName('hexPair')).isNotNull();
      final compiled = compileGrammar(model);
      check(runPlayground(compiled, '42ab').succeeded).isTrue;
      check(runPlayground(compiled, '42zz').succeeded).isFalse;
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
        check(peg).contains('@pick(1)');
        check(peg).contains('@permute(1, 0)');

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
  });
}
