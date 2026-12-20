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

    test(
      'sanitizes hyphenated & reserved rule names and toggles action comments',
      () {
        const model = GrammarModel(
          name: 'ActionDemo',
          rules: [
            GrammarRule(
              name: 'sub-rule',
              expression: SequenceExpr([
                ActionExpr(
                  BuiltinCharExpr(BuiltinChar.digit),
                  'map',
                  code: 'int.parse',
                ),
                RefExpr('class'),
              ]),
            ),
            GrammarRule(name: 'class', expression: StringLiteralExpr('cls')),
          ],
        );

        final withComments = exportDartGrammar(
          model,
          preserveActionComments: true,
        );
        check(withComments).contains('// Stripped action(s): map(int.parse)');
        check(withComments).contains('sub_rule()');
        check(withComments).contains('class_rule()');
        check(parseDart(withComments).declarations).isNotEmpty;

        final withoutComments = exportDartGrammar(
          model,
          preserveActionComments: false,
        );
        check(withoutComments.contains('Stripped action')).isFalse;
        check(parseDart(withoutComments).declarations).isNotEmpty;
      },
    );

    test('preserves escaped character classes and asymmetric trim across Dart round-trip', () {
      final model = parsePeg(r'''
start <- line '\n' eof
line <- [^\r\n]+
ws <- [ \t]+
caret <- [\^]
rhs <- 'x'@trim(after: ws)
''', name: 'Escaped');

      final exported = exportDartGrammar(model);
      check(exported).contains(r"pattern('^\r\n')");
      check(exported).contains(r"pattern(' \t')");
      check(exported).contains("char('^')");
      check(exported).contains('.trim(null, ref0(ws))');

      final reimported = importDartGrammar(exported);
      final compiled = compileGrammar(reimported);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, 'hello world\n').succeeded).isTrue;
      check(runPlayground(compiled, 'hello\r\n').succeeded).isFalse;
      check(runPlayground(compiled, ' \t ', ruleName: 'ws').succeeded).isTrue;
      check(runPlayground(compiled, r'\t', ruleName: 'ws').succeeded).isFalse;
      check(runPlayground(compiled, '^', ruleName: 'caret').succeeded).isTrue;
      check(runPlayground(compiled, 'a', ruleName: 'caret').succeeded).isFalse;
    });
  });
}
