import 'package:checks/checks.dart';
import 'package:petitparser_examples/dart.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('exportDartGrammar', () {
    test('round-trips parsePeg -> exportDartGrammar -> parseDart -> importDartGrammar', () {
      const peg = '''
start <- expr eof
expr <- term ('+' term)*
term <- digit+@flatten@trim
''';
      final model = parsePeg(peg, name: 'Arith');
      final dartCode = exportDartGrammar(model);
      check(dartCode)
          .contains('class ArithDefinition extends GrammarDefinition');

      // Must parse cleanly with lib/dart.dart.
      final unit = parseDart(dartCode);
      check(unit.declarations).isNotEmpty;

      // Must re-import and compile cleanly.
      final reimported = importDartGrammar(dartCode);
      check(reimported.name).equals('Arith');
      final compiled = compileGrammar(reimported);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, '1 + 2').succeeded).isTrue;
    });

    test('synthesizes start() when absent and handles special escapes', () {
      const model = GrammarModel(
        name: '123-bad',
        rules: [
          GrammarRule(
            name: 'item',
            expression: SequenceExpr([
              StringLiteralExpr("a'\$\n", ignoreCase: true),
              CharClassExpr('a-z'),
              RepeatExpr(BuiltinCharExpr(BuiltinChar.word), 2, 4),
              LookaheadExpr(BuiltinCharExpr(BuiltinChar.eof), positive: false),
            ]),
          ),
        ],
      );
      final code = exportDartGrammar(model);
      check(code).contains('class G123badDefinition');
      check(code).contains('start() => ref0(item);');
      check(parseDart(code).declarations).isNotEmpty;
    });
  });
}
