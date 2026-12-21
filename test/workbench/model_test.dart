import 'package:checks/checks.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('GrammarModel', () {
    test('effectiveStartRule, matchesLanguage, resolveClassName, and resolveStartType', () {
      const a = GrammarRule(
        name: 'alpha',
        type: 'int',
        expression: BuiltinCharExpr(BuiltinChar.digit),
      );
      const s = GrammarRule(
        name: 'start',
        type: 'num',
        expression: RefExpr('alpha'),
      );
      check(GrammarModel(rules: const []).effectiveStartRule).isNull;
      check(GrammarModel(rules: const [a]).effectiveStartRule).equals('alpha');
      check(GrammarModel(rules: const [a, s]).effectiveStartRule)
          .equals('start');
      check(
        GrammarModel(
          rules: const [a, s],
          startRule: 'alpha',
        ).effectiveStartRule,
      ).equals('alpha');
      check(
        GrammarModel(
          rules: const [a, s],
          startRule: 'missing',
        ).effectiveStartRule,
      ).equals('start');

      final named = GrammarModel(
        name: 'Fallback',
        definitionName: 'CalcDefinition',
        language: 'dart',
        rules: const [a, s],
      );
      check(named.matchesLanguage('dart')).isTrue;
      check(named.matchesLanguage('DART')).isTrue;
      check(named.matchesLanguage('java')).isFalse;
      check(named.resolveClassName()).equals('CalcDefinition');
      check(named.resolveClassName(overrideClassName: 'Custom'))
          .equals('Custom');
      check(named.resolveStartType('dart', 'Object?')).equals('num');
      check(named.resolveStartType('kotlin', 'Any?')).equals('Any?');

      final agnostic = GrammarModel(rules: const [a]);
      check(agnostic.matchesLanguage('dart')).isTrue;
      check(agnostic.matchesLanguage('kotlin')).isTrue;
      check(agnostic.resolveStartType('dart', 'Object?')).equals('int');
      check(agnostic.resolveStartType('kotlin', 'Any?')).equals('int');
    });

    test(
      'equality, copyWith (including clearing nullable fields), and toString',
      () {
        const diag = GrammarDiagnostic(
          DiagnosticSeverity.warning,
          'placeholder',
          ruleName: 'r',
        );
        check(diag.toString()).equals('[warning] r: placeholder');
        check(const GrammarDiagnostic(DiagnosticSeverity.info, 'hi').toString())
            .equals('[info] hi');

        const rule = GrammarRule(
          name: 'num',
          parameters: [GrammarParameter('sep', type: 'String')],
          type: 'List<String>',
          generic: 'T',
          expression: SeparatedExpr(
            BuiltinCharExpr(BuiltinChar.digit),
            RefExpr('sep'),
          ),
          docComment: 'numbers',
        );
        final model = GrammarModel(
          name: 'Test',
          definitionName: 'TestDefinition',
          language: 'dart',
          headers: const ["import 'dart:math';"],
          members: const ['final int x = 1;'],
          docComment: 'Top doc',
          startRule: 'num',
          rules: const [rule],
          diagnostics: const [diag],
        );
        check(model.ruleByName('num')).equals(rule);
        check(model.ruleByName('absent')).isNull;
        check(model.copyWith(name: 'Other').name).equals('Other');

        // Explicit null clears nullable fields on GrammarModel and GrammarRule.
        final clearedModel = model.copyWith(
          definitionName: null,
          language: null,
          docComment: null,
          startRule: null,
        );
        check(clearedModel.definitionName).isNull;
        check(clearedModel.language).isNull;
        check(clearedModel.docComment).isNull;
        check(clearedModel.startRule).isNull;

        final clearedRule = rule.copyWith(
          docComment: null,
          type: null,
          generic: null,
        );
        check(clearedRule.docComment).isNull;
        check(clearedRule.type).isNull;
        check(clearedRule.generic).isNull;

        check(model.toString()).contains('1 rules');
        check(rule.toString()).contains('num(sep: String)');
        check(rule.parameterNames).deepEquals(['sep']);

        final copy = GrammarModel(
          name: 'Test',
          definitionName: 'TestDefinition',
          language: 'dart',
          headers: const ["import 'dart:math';"],
          members: const ['final int x = 1;'],
          docComment: 'Top doc',
          startRule: 'num',
          rules: const [rule],
          diagnostics: const [diag],
        );
        check(model).equals(copy);
        check(model.hashCode).equals(copy.hashCode);
      },
    );
  });

  group('GrammarExpr nodes & mapChildren / transformExpr', () {
    test('equality, childExpressions, and toString', () {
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

      const strRep = RepeatExpr(
        BuiltinCharExpr(BuiltinChar.digit),
        1,
        null,
        asString: true,
        message: 'digits',
      );
      check(strRep.asString).isTrue;
      check(strRep.message).equals('digits');
      check(strRep.toString()).contains('.plusString');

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
      check(pick.toString()).contains('.pick(-1)');

      const perm = PermuteExpr(seq, [1, 0]);
      check(perm.childExpressions).length.equals(1);
      check(perm.toString()).contains('.permute(1, 0)');

      const cmt = CommentExpr(lit, 'note');
      check(cmt.childExpressions).length.equals(1);
      check(cmt.toString()).contains('/* note */');

      const act = ActionExpr(lit, ActionKind.map, '(x) => x', arity: 2);
      check(act.childExpressions).length.equals(1);
      check(act.toString()).contains('.map');

      const whereAct = ActionExpr(
        lit,
        ActionKind.where,
        '(x) => x.isNotEmpty',
        message: 'non-empty',
      );
      check(whereAct.toString()).contains('.where');
    });

    test('transformExpr rewrites nested children across all node kinds', () {
      const tree = ActionExpr(
        ModifierExpr(
          PickExpr(
            PermuteExpr(
              CommentExpr(
                SequenceExpr([
                  ChoiceExpr([
                    OptionalExpr(LookaheadExpr(RefExpr('old'), positive: true)),
                    RepeatExpr(
                      RefExpr('old'),
                      1,
                      null,
                      mode: RepeatMode.lazy,
                      limit: RefExpr('old'),
                    ),
                    SeparatedExpr(RefExpr('old'), RefExpr('old'), min: 1),
                    RefExpr('call', arguments: [RefExpr('old')]),
                  ]),
                ]),
                'c',
              ),
              [0],
            ),
            0,
          ),
          GrammarModifier.skip,
          before: RefExpr('old'),
          after: RefExpr('old'),
        ),
        ActionKind.map,
        '(x) => x',
      );

      final rewritten = transformExpr(tree, (e) {
        if (e is RefExpr && e.name == 'old') {
          return RefExpr('fresh', arguments: e.arguments);
        }
        return e;
      });

      bool containsRef(GrammarExpr e, String target) {
        if (e is RefExpr && e.name == target) return true;
        return e.childExpressions.any((c) => containsRef(c, target));
      }

      check(containsRef(rewritten, 'old')).isFalse;
      check(containsRef(rewritten, 'fresh')).isTrue;
    });
  });

  group('JSON IR serialization (version 1)', () {
    test(
      'round-trips every GrammarExpr subtype and model metadata losslessly',
      () {
        final model = GrammarModel(
          name: 'FullIR',
          definitionName: 'FullIRDefinition',
          language: 'dart',
          headers: const ["import 'dart:math';"],
          members: const ['int helper() => 1;'],
          docComment: 'Full IR doc',
          startRule: 'start',
          diagnostics: const [
            GrammarDiagnostic(
              DiagnosticSeverity.info,
              'info note',
              ruleName: 'start',
            ),
          ],
          rules: const [
            GrammarRule(
              name: 'start',
              type: 'Object?',
              generic: 'T',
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
                  RepeatExpr(
                    BuiltinCharExpr(BuiltinChar.digit),
                    1,
                    null,
                    asString: true,
                    message: 'digits expected',
                  ),
                  SeparatedExpr(
                    BuiltinCharExpr(BuiltinChar.word),
                    StringLiteralExpr(','),
                    min: 1,
                    max: 4,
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
                    'int.parse',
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
                  '(w) => w != "if"',
                  message: 'reserved',
                ),
              ]),
            ),
            GrammarRule(
              name: 'wrap',
              parameters: [GrammarParameter('p', type: 'String')],
              type: 'String',
              expression: RefExpr('p'),
            ),
          ],
        );

        final encoded = encodeGrammarJson(model);
        check(encoded).contains('"version": 1');
        final decoded = decodeGrammarJson(encoded);
        check(decoded).equals(model);

        final compact = encodeGrammarJson(model, pretty: false);
        check(decodeGrammarJson(compact)).equals(model);
      },
    );

    test(
      'validates version == 1 and throws FormatException on invalid JSON IR',
      () {
        check(() => decodeGrammarJson('[]')).throws<FormatException>();
        check(() => decodeGrammarJson('{}')).throws<FormatException>();
        check(() => decodeGrammarJson('{"version": 2, "rules": []}'))
            .throws<FormatException>();
        check(() => decodeGrammarJson('{"version": 0, "rules": []}'))
            .throws<FormatException>();
        check(
          () => decodeGrammarJson(
            '{"version": 1, "rules": [{"name": "a", "expression": {"type": "bogus"}}]}',
          ),
        ).throws<FormatException>();
        check(
          () => decodeGrammarJson(
            '{"version": 1, "rules": [{"name": 42, "expression": {"type": "string", "value": "a"}}]}',
          ),
        ).throws<FormatException>();
        check(
          () => decodeGrammarJson(
            '{"version": 1, "rules": [{"name": "a", "expression": {"type": "builtin", "kind": "nope"}}]}',
          ),
        ).throws<FormatException>();
        check(
          () => decodeGrammarJson(
            '{"version": 1, "diagnostics": [{"severity": "bad", "message": "x"}], "rules": []}',
          ),
        ).throws<FormatException>();
        check(
          () => decodeGrammarJson(
            '{"version": 1, "rules": [{"name": "a", "expression": {"type": "repeat", "child": {"type": "string", "value": "a"}, "min": "x"}}]}',
          ),
        ).throws<FormatException>();
      },
    );

    test('round-trips failureJoiner, optionalWith defaultValue, and trailing separated', () {
      final model = GrammarModel(
        name: 'IrExtensions',
        rules: const [
          GrammarRule(
            name: 'choice',
            expression: ChoiceExpr([
              StringLiteralExpr('ab'),
              StringLiteralExpr('ac'),
            ], failureJoiner: ChoiceFailureJoiner.selectFarthest),
          ),
          GrammarRule(
            name: 'opt',
            expression: OptionalExpr(
              BuiltinCharExpr(BuiltinChar.digit),
              defaultValue: "'0'",
            ),
          ),
          GrammarRule(
            name: 'list',
            expression: SeparatedExpr(
              BuiltinCharExpr(BuiltinChar.letter),
              StringLiteralExpr(','),
              min: 1,
              optionalSeparatorAtEnd: true,
            ),
          ),
        ],
      );
      final decoded = decodeGrammarJson(encodeGrammarJson(model));
      check(decoded).equals(model);
      check(decoded.hashCode).equals(model.hashCode);
    });
  });
}
