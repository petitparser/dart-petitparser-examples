import 'package:checks/checks.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('GrammarModel', () {
    test('effectiveStartRule precedence', () {
      const a = GrammarRule(
        name: 'alpha',
        expression: BuiltinCharExpr(BuiltinChar.digit),
      );
      const s = GrammarRule(name: 'start', expression: RefExpr('alpha'));
      check(const GrammarModel(rules: []).effectiveStartRule).isNull;
      check(const GrammarModel(rules: [a]).effectiveStartRule).equals('alpha');
      check(const GrammarModel(rules: [a, s]).effectiveStartRule)
          .equals('start');
      check(
        const GrammarModel(
          rules: [a, s],
          startRule: 'alpha',
        ).effectiveStartRule,
      ).equals('alpha');
      check(
        const GrammarModel(
          rules: [a, s],
          startRule: 'missing',
        ).effectiveStartRule,
      ).equals('start');
    });

    test('equality, copyWith, and toString', () {
      const diag = ImportDiagnostic(
        DiagnosticSeverity.warning,
        'placeholder',
        ruleName: 'r',
      );
      check(diag.toString()).equals('[warning] r: placeholder');
      check(const ImportDiagnostic(DiagnosticSeverity.info, 'hi').toString())
          .equals('[info] hi');

      const rule = GrammarRule(
        name: 'num',
        parameters: ['sep'],
        expression: SeparatedExpr(
          BuiltinCharExpr(BuiltinChar.digit),
          RefExpr('sep'),
        ),
        docComment: 'numbers',
      );
      const model = GrammarModel(
        name: 'Test',
        rules: [rule],
        diagnostics: [diag],
      );
      check(model.ruleByName('num')).equals(rule);
      check(model.ruleByName('absent')).isNull;
      check(model.copyWith(name: 'Other').name).equals('Other');
      check(model.toString()).contains('1 rules');
      check(rule.toString()).contains('num(sep)');
      check(model).equals(
        const GrammarModel(name: 'Test', rules: [rule], diagnostics: [diag]),
      );
      check(model.hashCode).equals(
        const GrammarModel(
          name: 'Test',
          rules: [rule],
          diagnostics: [diag],
        ).hashCode,
      );
    });
  });

  group('GrammarExpr nodes', () {
    test('equality and childExpressions', () {
      const ref = RefExpr('a', arguments: [BuiltinCharExpr(BuiltinChar.word)]);
      check(ref).equals(
        const RefExpr('a', arguments: [BuiltinCharExpr(BuiltinChar.word)]),
      );
      check(ref.childExpressions).length.equals(1);
      check(ref.toString()).equals('a(word)');

      const lit = StringLiteralExpr('hi', ignoreCase: true);
      check(lit.childExpressions).isEmpty;
      check(lit.toString()).equals("'hi'i");

      const cc = CharClassExpr('a-z');
      check(cc.toString()).equals('[a-z]');

      const fail = FailureExpr('boom');
      check(fail.toString()).equals("failure('boom')");

      const seq = SequenceExpr([lit, cc]);
      check(seq.childExpressions).length.equals(2);

      const ch = ChoiceExpr([lit, cc]);
      check(ch.childExpressions).length.equals(2);

      const rep = RepeatExpr(lit, 1, 3, mode: RepeatMode.lazy, limit: cc);
      check(rep.childExpressions).length.equals(2);
      check(rep.toString()).contains('{1,3}');

      const opt = OptionalExpr(lit);
      check(opt.toString()).contains('?');

      const la = LookaheadExpr(lit, positive: false);
      check(la.toString()).equals("!'hi'i");

      const mod = ModifierExpr(
        lit,
        GrammarModifier.skip,
        before: cc,
        after: BuiltinCharExpr(BuiltinChar.eof),
      );
      check(mod.childExpressions).length.equals(3);

      const act = ActionExpr(lit, 'map', code: '(x) => x');
      check(act.childExpressions).length.equals(1);
      check(act.toString()).contains('map');
    });
  });

  group('JSON IR serialization', () {
    test('round-trips every GrammarExpr subtype losslessly', () {
      const model = GrammarModel(
        name: 'FullIR',
        startRule: 'start',
        diagnostics: [
          ImportDiagnostic(
            DiagnosticSeverity.info,
            'stripped action',
            ruleName: 'start',
          ),
        ],
        rules: [
          GrammarRule(
            name: 'start',
            docComment: 'Entry rule',
            expression: SequenceExpr([
              RefExpr('wrap', arguments: [BuiltinCharExpr(BuiltinChar.digit)]),
              StringLiteralExpr('ok', ignoreCase: true),
              CharClassExpr('a-z'),
              FailureExpr('oops'),
              ChoiceExpr([
                RepeatExpr(
                  BuiltinCharExpr(BuiltinChar.any),
                  0,
                  5,
                  mode: RepeatMode.lazy,
                  limit: StringLiteralExpr(';'),
                ),
                SeparatedExpr(
                  BuiltinCharExpr(BuiltinChar.word),
                  StringLiteralExpr(','),
                  min: 1,
                  max: 4,
                  includeSeparators: false,
                  optionalSeparatorAtEnd: true,
                ),
              ]),
              OptionalExpr(
                LookaheadExpr(StringLiteralExpr('!'), positive: false),
              ),
              ModifierExpr(
                ActionExpr(
                  BuiltinCharExpr(BuiltinChar.letter),
                  'map',
                  code: 'int.parse',
                ),
                GrammarModifier.skip,
                before: StringLiteralExpr('('),
                after: StringLiteralExpr(')'),
                label: 'lbl',
                message: 'msg',
              ),
            ]),
          ),
          GrammarRule(
            name: 'wrap',
            parameters: ['p'],
            expression: RefExpr('p'),
          ),
        ],
      );

      final encoded = encodeGrammarJson(model);
      final decoded = decodeGrammarJson(encoded);
      check(decoded).equals(model);

      final compact = encodeGrammarJson(model, pretty: false);
      check(decodeGrammarJson(compact)).equals(model);
    });

    test('throws FormatException on invalid JSON IR', () {
      check(() => decodeGrammarJson('[]')).throws<FormatException>();
      check(() => decodeGrammarJson('{}')).throws<FormatException>();
      check(
        () => decodeGrammarJson(
          '{"rules": [{"name": "a", "expression": {"type": "bogus"}}]}',
        ),
      ).throws<FormatException>();
    });
  });
}
