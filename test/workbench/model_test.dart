import 'package:checks/checks.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('TargetCode', () {
    test('resolves language-specific and default values', () {
      const single = TargetCode.single('int.parse');
      check(single.resolve('dart')).equals('int.parse');
      check(single.resolve('dart', defaultLanguage: 'dart'))
          .equals('int.parse');
      check(single.resolve('java', defaultLanguage: 'dart')).isNull;
      check(single.resolveName('java', defaultLanguage: 'dart'))
          .equals('int.parse');

      const multi = TargetCode(
        defaultValue: 'int.parse',
        byLanguage: {'java': 'Integer::parseInt', 'kotlin': 'String::toInt'},
      );
      check(multi.resolve('dart', defaultLanguage: 'dart')).equals('int.parse');
      check(multi.resolve('java', defaultLanguage: 'dart'))
          .equals('Integer::parseInt');
      check(multi.resolve('kotlin', defaultLanguage: 'dart'))
          .equals('String::toInt');
      check(multi.resolve('python', defaultLanguage: 'dart')).isNull;
      check(multi.resolveName('python', defaultLanguage: 'dart'))
          .equals('int.parse');
      check(multi.primaryValue).equals('int.parse');

      const langOnly = TargetCode(byLanguage: {'java': 'Foo'});
      check(langOnly.primaryValue).equals('Foo');
      check(langOnly.resolve('dart')).isNull;
      check(langOnly.resolve('java')).equals('Foo');
      check(langOnly.resolveName('dart')).equals('Foo');
    });

    test('round-trips JSON serialization', () {
      const single = TargetCode.single('num');
      check(TargetCode.fromJson(single.toJson())).equals(single);

      const multi = TargetCode(
        defaultValue: 'num',
        byLanguage: {'java': 'Number', 'kotlin': 'Number'},
      );
      check(TargetCode.fromJson(multi.toJson())).equals(multi);

      const empty = TargetCode();
      check(empty.isEmpty).isTrue;
      check(empty.isNotEmpty).isFalse;
      check(TargetCode.fromJson(empty.toJson())).equals(empty);
    });
  });

  group('GrammarModel', () {
    test('effectiveStartRule, resolveClassName, and resolveStartType', () {
      const a = GrammarRule(
        name: 'alpha',
        type: TargetCode(defaultValue: 'int', byLanguage: {'kotlin': 'Int'}),
        expression: BuiltinCharExpr(BuiltinChar.digit),
      );
      const s = GrammarRule(
        name: 'start',
        type: TargetCode.single('num'),
        expression: RefExpr('alpha'),
      );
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

      const named = GrammarModel(
        name: 'Fallback',
        definitionName: TargetCode(
          defaultValue: 'CalcDefinition',
          byLanguage: {'java': 'CalcGrammar'},
        ),
        defaultLanguage: 'dart',
        rules: [a, s],
      );
      check(named.resolveClassName('dart')).equals('CalcDefinition');
      check(named.resolveClassName('java')).equals('CalcGrammar');
      check(named.resolveClassName('kotlin')).equals('CalcDefinition');
      check(named.resolveClassName('dart', overrideClassName: 'Custom'))
          .equals('Custom');
      check(named.resolveStartType('dart', 'Object?')).equals('num');
      check(named.resolveStartType('kotlin', 'Any?')).equals('Any?');

      const alphaStart = GrammarModel(defaultLanguage: 'dart', rules: [a]);
      check(alphaStart.resolveStartType('dart', 'Object?')).equals('int');
      check(alphaStart.resolveStartType('kotlin', 'Any?')).equals('Int');
      check(alphaStart.resolveStartType('java', 'Object')).equals('Object');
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
        parameters: [
          GrammarParameter('sep', type: TargetCode.single('String')),
        ],
        type: TargetCode.single('List<String>'),
        generic: TargetCode.single('T'),
        expression: SeparatedExpr(
          BuiltinCharExpr(BuiltinChar.digit),
          RefExpr('sep'),
        ),
        docComment: 'numbers',
      );
      const model = GrammarModel(
        name: 'Test',
        definitionName: TargetCode.single('TestDefinition'),
        defaultLanguage: 'dart',
        headers: [TargetCode.single("import 'dart:math';")],
        members: [TargetCode.single('final int x = 1;')],
        docComment: 'Top doc',
        rules: [rule],
        diagnostics: [diag],
      );
      check(model.ruleByName('num')).equals(rule);
      check(model.ruleByName('absent')).isNull;
      check(model.copyWith(name: 'Other').name).equals('Other');
      check(model.toString()).contains('1 rules');
      check(rule.toString()).contains("num(@type('String') sep)");
      check(rule.parameterNames).deepEquals(['sep']);
      check(model).equals(
        const GrammarModel(
          name: 'Test',
          definitionName: TargetCode.single('TestDefinition'),
          defaultLanguage: 'dart',
          headers: [TargetCode.single("import 'dart:math';")],
          members: [TargetCode.single('final int x = 1;')],
          docComment: 'Top doc',
          rules: [rule],
          diagnostics: [diag],
        ),
      );
      check(model.hashCode).equals(
        const GrammarModel(
          name: 'Test',
          definitionName: TargetCode.single('TestDefinition'),
          defaultLanguage: 'dart',
          headers: [TargetCode.single("import 'dart:math';")],
          members: [TargetCode.single('final int x = 1;')],
          docComment: 'Top doc',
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

      const pos = BuiltinCharExpr(BuiltinChar.position);
      check(pos.toString()).equals('position');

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

      const pick = PickExpr(seq, -1);
      check(pick.childExpressions).length.equals(1);
      check(pick.toString()).contains('@pick(-1)');

      const perm = PermuteExpr(seq, [1, 0]);
      check(perm.childExpressions).length.equals(1);
      check(perm.toString()).contains('@permute(1, 0)');

      const cmt = CommentExpr(lit, 'note');
      check(cmt.childExpressions).length.equals(1);
      check(cmt.toString()).contains('/* note */');

      const act = ActionExpr(
        lit,
        ActionKind.map,
        TargetCode.single('(x) => x'),
        arity: 2,
      );
      check(act.childExpressions).length.equals(1);
      check(act.toString()).contains('@map');

      const whereAct = ActionExpr(
        lit,
        ActionKind.where,
        TargetCode.single('(x) => x.isNotEmpty'),
        message: 'non-empty',
      );
      check(whereAct.toString()).contains('@where');
    });
  });

  group('JSON IR serialization', () {
    test(
      'round-trips every GrammarExpr subtype and model metadata losslessly',
      () {
        const model = GrammarModel(
          name: 'FullIR',
          definitionName: TargetCode(
            defaultValue: 'FullIRDefinition',
            byLanguage: {'java': 'FullIRGrammar'},
          ),
          defaultLanguage: 'dart',
          headers: [
            TargetCode.single("import 'dart:math';"),
            TargetCode(byLanguage: {'java': 'package demo;'}),
          ],
          members: [TargetCode.single('int helper() => 1;')],
          docComment: 'Full IR doc',
          startRule: 'start',
          diagnostics: [
            ImportDiagnostic(
              DiagnosticSeverity.info,
              'info note',
              ruleName: 'start',
            ),
          ],
          rules: [
            GrammarRule(
              name: 'start',
              type: TargetCode.single('Object?'),
              generic: TargetCode.single('T'),
              docComment: 'Entry rule',
              expression: SequenceExpr([
                RefExpr(
                  'wrap',
                  arguments: [BuiltinCharExpr(BuiltinChar.digit)],
                ),
                StringLiteralExpr('ok', ignoreCase: true),
                CharClassExpr('a-z'),
                BuiltinCharExpr(BuiltinChar.position),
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
                PickExpr(
                  SequenceExpr([
                    StringLiteralExpr('('),
                    BuiltinCharExpr(BuiltinChar.digit),
                    StringLiteralExpr(')'),
                  ]),
                  1,
                ),
                PermuteExpr(
                  SequenceExpr([
                    BuiltinCharExpr(BuiltinChar.letter),
                    BuiltinCharExpr(BuiltinChar.digit),
                  ]),
                  [1, 0],
                ),
                CommentExpr(StringLiteralExpr('tag'), 'inline tag'),
                ModifierExpr(
                  ActionExpr(
                    BuiltinCharExpr(BuiltinChar.letter),
                    ActionKind.map,
                    TargetCode(
                      defaultValue: 'int.parse',
                      byLanguage: {'java': 'Integer::parseInt'},
                    ),
                    arity: 1,
                  ),
                  GrammarModifier.skip,
                  before: StringLiteralExpr('('),
                  after: StringLiteralExpr(')'),
                  label: 'lbl',
                  message: 'msg',
                ),
                ActionExpr(
                  BuiltinCharExpr(BuiltinChar.word),
                  ActionKind.where,
                  TargetCode.single('(w) => w != "if"'),
                  message: 'reserved',
                ),
              ]),
            ),
            GrammarRule(
              name: 'wrap',
              parameters: [
                GrammarParameter('p', type: TargetCode.single('String')),
              ],
              type: TargetCode.single('String'),
              expression: RefExpr('p'),
            ),
          ],
        );

        final encoded = encodeGrammarJson(model);
        final decoded = decodeGrammarJson(encoded);
        check(decoded).equals(model);

        final compact = encodeGrammarJson(model, pretty: false);
        check(decodeGrammarJson(compact)).equals(model);
      },
    );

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
