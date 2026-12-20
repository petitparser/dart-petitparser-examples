import 'package:checks/checks.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('Dependency graph', () {
    test('detects cycles, unreachable, and undefined rules', () {
      final model = parsePeg('''
        start <- expr missing
        expr <- expr '+' term / term
        term <- digit+
        dead <- 'unused'
      ''');
      final dg = buildDependencyGraph(model);
      check(dg.startRule).equals('start');
      check(dg.cycleRules).contains('expr');
      check(dg.unreachableRules).contains('dead');
      check(dg.undefinedRules).contains('missing');

      for (final layout in DependencyLayoutKind.values) {
        final svg = renderDependencyGraphSvg(
          dg,
          layout: layout,
          selectedRule: 'expr',
        );
        check(svg).contains('<svg');
        check(svg).contains('data-rule="expr"');
        check(svg).contains('dg-node-cycle');
        check(svg).contains('dg-node-unreachable');
        check(svg).contains('dg-node-undefined');
      }

      final dot = exportDependencyDot(dg);
      check(dot).contains('digraph');
      check(dot).contains('expr');

      final mermaid = exportDependencyMermaid(dg);
      check(mermaid).contains('flowchart TD');
      check(mermaid).contains('-->');
    });

    test('renders empty graph cleanly', () {
      final dg = buildDependencyGraph(const GrammarModel(rules: []));
      check(renderDependencyGraphSvg(dg)).contains('No rules to display');
    });

    test(
      'connects multi-layer routed edges to source and target node borders',
      () {
        final model = parsePeg('''
        a <- b d
        b <- c
        c <- d
        d <- a 'x'
      ''');
        final dg = buildDependencyGraph(model);
        final svg = renderDependencyGraphSvg(
          dg,
          layout: DependencyLayoutKind.layered,
        );

        final rectPattern = RegExp(
          r'<rect x="(-?\d+(?:\.\d+)?)" y="(-?\d+(?:\.\d+)?)" '
          r'width="(-?\d+(?:\.\d+)?)" height="(-?\d+(?:\.\d+)?)"',
        );
        final rects = [
          for (final m in rectPattern.allMatches(svg))
            (
              left: double.parse(m.group(1)!),
              top: double.parse(m.group(2)!),
              right: double.parse(m.group(1)!) + double.parse(m.group(3)!),
              bottom: double.parse(m.group(2)!) + double.parse(m.group(4)!),
            ),
        ];
        check(rects.length).equals(4);

        bool isOnAnyRectBorder(double x, double y) {
          const tol = 1.5;
          for (final r in rects) {
            final nearX =
                ((x - r.left).abs() <= tol || (x - r.right).abs() <= tol) &&
                y >= r.top - tol &&
                y <= r.bottom + tol;
            final nearY =
                ((y - r.top).abs() <= tol || (y - r.bottom).abs() <= tol) &&
                x >= r.left - tol &&
                x <= r.right + tol;
            if (nearX || nearY) return true;
          }
          return false;
        }

        final edgePattern = RegExp(
          r'<path class="dg-edge[^"]*"[^>]*d="([^"]+)"',
        );
        final pairPattern = RegExp(r'(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)');
        final edges = edgePattern.allMatches(svg).toList();
        check(edges).isNotEmpty;

        for (final edgeMatch in edges) {
          final d = edgeMatch.group(1)!;
          final pairs = pairPattern.allMatches(d).toList();
          check(pairs.length).isGreaterOrEqual(2);
          final startX = double.parse(pairs.first.group(1)!);
          final startY = double.parse(pairs.first.group(2)!);
          final endX = double.parse(pairs.last.group(1)!);
          final endY = double.parse(pairs.last.group(2)!);
          check(
            isOnAnyRectBorder(startX, startY),
            because: 'edge start ($startX, $startY) in "$d" must touch a node',
          ).isTrue;
          check(
            isOnAnyRectBorder(endX, endY),
            because: 'edge end ($endX, $endY) in "$d" must touch a node',
          ).isTrue;
        }
      },
    );
  });
}
