import 'package:checks/checks.dart';
import 'package:petitparser_examples/src/workbench/railroad.dart'
    show railroadSvgStyles;
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('Railroad SVG rendering', () {
    test(
      'renders single rule with clickable non-terminals and optional styles',
      () {
        final model = parsePeg('''
        expr = (term % '+').trim()
        term = ('(' expr ')' / digit+.flatten())
      ''');
        final withStyle = renderRuleRailroadSvg(model.rules.first);
        check(withStyle).contains('<svg');
        check(withStyle).contains('<style>');
        check(withStyle).contains('data-rule="term"');
        check(withStyle).contains('.trim');
        check(withStyle).contains('</svg>');

        final withoutStyle = renderRuleRailroadSvg(
          model.rules.first,
          includeStyles: false,
        );
        check(withoutStyle.contains('<style>')).isFalse;
        check(railroadSvgStyles).contains('.rr-track');
      },
    );

    test('renders all AST node kinds and badges accurately', () {
      final model = parsePeg(r'''
        start =
            wrap(digit)
          / 'hello'i
          / [a-z<>&"]
          / digit{2,4}
          / digit.plusString()
          / any*.lazy('*/')
          / any+.greedy('!')
          / (digit %+ ',')
          / (digit %{0,3} ';')
          / 'x'?
          / &letter !digit
          / ('(' digit ')').pick(1)
          / (letter digit).permute(1, 0)
          / 'a'.skip('(', ')').token().end().label('tag')
          / /* note */ digit+.flatten().map { int.parse }
          / failure('bad <err>')
          / epsilon position eof
        wrap(inner) = '[' inner ']'
      ''');
      final svg = renderGrammarRailroadSvg(model, selectedRule: 'start');
      check(svg).contains('<svg');
      check(svg).contains('data-rule="wrap"');
      check(svg).contains('&quot;hello&quot;i');
      check(svg).contains('[a-z&lt;&gt;&amp;&quot;]');
      check(svg).contains('2..4');
      check(svg).contains('lazy 0..∞');
      check(svg).contains('greedy 1..∞');
      check(svg).contains('.pick(1)');
      check(svg).contains('.permute(1, 0)');
      check(svg).contains('.skip');
      check(svg).contains('.token');
      check(svg).contains('.end');
      check(svg).contains('tag');
      check(svg).contains('fail: bad &lt;err&gt;');
      check(svg).contains('position');
      check(svg).contains('</svg>');
    });

    test('renders full grammar and empty grammar', () {
      final model = parsePeg('''
        start = &letter word* !digit failure('x') epsilon
        other = 'a' / 'b'
      ''');
      final svg = renderGrammarRailroadSvg(model, selectedRule: 'other');
      check(svg).contains('<svg');
      check(svg).contains('data-rule-section="start"');
      check(svg).contains('data-rule-section="other"');
      check(svg).contains('<text class="rr-title" data-rule="start"');
      check(svg).contains('<text class="rr-title" data-rule="other"');
      check(svg).contains('rr-rule-selected');
      check(svg).contains('rr-rule-bg');
      check(svg).contains('</svg>');

      final emptySvg = renderGrammarRailroadSvg(GrammarModel(rules: const []));
      check(emptySvg).contains('No rules defined');
    });

    test('renders escaped literals, 0..1 bypass, limit, separated badge, and custom trim/skip tags', () {
      const rule = GrammarRule(
        name: 'r',
        expression: SequenceExpr([
          StringLiteralExpr('a\nb\rc\td'),
          RepeatExpr(StringLiteralExpr('o'), 0, 1),
          RepeatExpr(
            BuiltinCharExpr(BuiltinChar.any),
            0,
            null,
            mode: RepeatMode.lazy,
            limit: StringLiteralExpr('*/'),
          ),
          SeparatedExpr(
            BuiltinCharExpr(BuiltinChar.digit),
            StringLiteralExpr(','),
            min: 2,
            max: 4,
          ),
          ModifierExpr(
            StringLiteralExpr('x'),
            GrammarModifier.trim,
            before: RefExpr('ws'),
          ),
          ModifierExpr(
            StringLiteralExpr('y'),
            GrammarModifier.skip,
            before: StringLiteralExpr('('),
            after: StringLiteralExpr(')'),
          ),
        ]),
      );
      final svg = renderRuleRailroadSvg(rule);
      check(svg).contains(r'a\nb\rc\td');
      check(svg).contains('until');
      check(svg).contains('2..4');
      check(svg).contains('.trim(ws)');
      check(svg).contains('.skip(');
    });
  });
}
