import 'dart:io';

import 'package:checks/checks.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('importDartGrammar', () {
    test('imports real repository JsonDefinition', () {
      final source = File('lib/src/json/definition.dart').readAsStringSync();
      final model = importDartGrammar(source);
      check(model.name).equals('Json');
      check(model.ruleByName('start')).isNotNull();
      check(model.ruleByName('object')).isNotNull();
      check(model.ruleByName('array')).isNotNull();
      check(model.ruleByName('numberToken')).isNotNull();
      // Expect info diagnostic about stripped semantic actions and warning for
      // external jsonEscapeChars constant.
      check(model.diagnostics.any((d) => d.severity == DiagnosticSeverity.info))
          .isTrue;
      check(
        model.diagnostics.any((d) => d.severity == DiagnosticSeverity.warning),
      ).isTrue;

      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, '{"a": [1, true, null]}').succeeded).isTrue;
    });

    test('imports ExpressionBuilder block body', () {
      const source = '''
class CalcDefinition extends GrammarDefinition<num> {
  @override
  Parser<num> start() {
    final builder = ExpressionBuilder<num>();
    builder.group()
      ..primitive(digit().plusString())
      ..wrapper(char('('), char(')'));
    builder.group()
      ..prefix(char('-'));
    builder.group()
      ..left(char('*'))
      ..right(char('^'));
    builder.group()
      ..left(char('+'));
    return builder.build();
  }
}
''';
      final model = importDartGrammar(source);
      check(model.name).equals('Calc');
      check(model.rules).length.equals(1);
      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;
    });

    test('reports error on invalid Dart syntax or empty class', () {
      final bad = importDartGrammar('class {{{');
      check(bad.rules).isEmpty;
      check(bad.diagnostics.first.severity).equals(DiagnosticSeverity.error);

      final empty = importDartGrammar('class Empty {}');
      check(empty.rules).isEmpty;
      check(empty.diagnostics.first.severity).equals(DiagnosticSeverity.error);
    });
  });
}
