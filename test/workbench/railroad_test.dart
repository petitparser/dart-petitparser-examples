import 'package:checks/checks.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('Railroad SVG rendering', () {
    test('renders single rule with clickable non-terminals', () {
      final model = parsePeg('''
        expr <- (term % '+')@trim
        term <- ('(' expr ')' / digit+@flatten)
      ''');
      final svg = renderRuleRailroadSvg(model.rules.first);
      check(svg).contains('<svg');
      check(svg).contains('data-rule="term"');
      check(svg).contains('</svg>');
    });

    test('renders full grammar and empty grammar', () {
      final model = parsePeg('''
        start <- &letter word* !digit failure('x') epsilon
        other <- 'a' / 'b'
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

      final emptySvg = renderGrammarRailroadSvg(const GrammarModel(rules: []));
      check(emptySvg).contains('No rules defined');
    });
  });
}
