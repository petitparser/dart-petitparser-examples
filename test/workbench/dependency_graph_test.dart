import 'package:checks/checks.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('Dependency graph', () {
    test('detects cycles, unreachable, and undefined rules', () {
      final model = parsePeg('''
        start = expr missing
        expr = expr '+' term / term
        term = digit+
        dead = 'unused'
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
      final dg = buildDependencyGraph(GrammarModel(rules: const []));
      check(renderDependencyGraphSvg(dg)).contains('No rules to display');
    });

    test('scopeDependencyGraph extracts incoming and outgoing hops', () {
      final model = parsePeg('''
        start = a
        a = b
        b = c
        c = d
        d = 'x'
        dead = 'y'
      ''');
      final dg = buildDependencyGraph(model);

      final hop1 = scopeDependencyGraph(dg, 'b', maxHops: 1);
      check(hop1.graph.vertices.toSet()).deepEquals({'a', 'b', 'c'});
      check(hop1.startRule).isNull;
      check(hop1.graph.successorsOf('a').toSet()).deepEquals({'b'});
      check(hop1.graph.successorsOf('b').toSet()).deepEquals({'c'});
      check(hop1.graph.successorsOf('c')).isEmpty;

      final hop2 = scopeDependencyGraph(dg, 'b', maxHops: 2);
      check(hop2.graph.vertices.toSet())
          .deepEquals({'start', 'a', 'b', 'c', 'd'});
      check(hop2.startRule).equals('start');
      check(hop2.unreachableRules).isEmpty;

      final unknown = scopeDependencyGraph(dg, 'nonexistent', maxHops: 1);
      check(identical(unknown, dg)).isTrue;
    });

    test(
      'connects multi-layer routed edges to source and target node borders',
      () {
        final model = parsePeg('''
        a = b d
        b = c
        c = d
        d = a 'x'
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

    test('lays out large dense cyclic grammars quickly without hanging or overlapping', () {
      final buf = StringBuffer('start = r0 eof\n');
      const count = 210;
      for (var i = 0; i < count; i++) {
        final next1 = 'r${(i + 1) % count}';
        final next2 = 'r${(i + 7) % count}';
        final back = 'r${(i + count - 13) % count}';
        buf.writeln("r$i = $next1 / $next2 / $back / 'x'");
      }
      final model = parsePeg(buf.toString());
      final dg = buildDependencyGraph(model);
      check(dg.graph.vertices.length).equals(count + 1);
      check(dg.cycleRules.length).equals(count);

      for (final layout in DependencyLayoutKind.values) {
        final sw = Stopwatch()..start();
        final svg = renderDependencyGraphSvg(
          dg,
          layout: layout,
          selectedRule: 'r0',
        );
        sw.stop();
        check(svg).contains('<svg');
        check(svg).contains('data-rule="start"');
        check(svg).contains('data-rule="r${count - 1}"');
        check(
          sw.elapsedMilliseconds,
          because: '${layout.name} layout must finish fast on large graphs',
        ).isLessThan(2000);
      }

      // Verify layered layout places vertices without bounding-box overlap.
      final layeredSvg = renderDependencyGraphSvg(
        dg,
        layout: DependencyLayoutKind.layered,
      );
      final rectPattern = RegExp(
        r'<rect x="(-?\d+(?:\.\d+)?)" y="(-?\d+(?:\.\d+)?)" '
        r'width="(-?\d+(?:\.\d+)?)" height="(-?\d+(?:\.\d+)?)"',
      );
      final rects = [
        for (final m in rectPattern.allMatches(layeredSvg))
          (
            left: double.parse(m.group(1)!),
            top: double.parse(m.group(2)!),
            right: double.parse(m.group(1)!) + double.parse(m.group(3)!),
            bottom: double.parse(m.group(2)!) + double.parse(m.group(4)!),
          ),
      ];
      check(rects.length).equals(count + 1);
      for (var i = 0; i < rects.length; i++) {
        for (var j = i + 1; j < rects.length; j++) {
          final a = rects[i];
          final b = rects[j];
          final overlaps =
              a.left < b.right &&
              a.right > b.left &&
              a.top < b.bottom &&
              a.bottom > b.top;
          check(overlaps).isFalse;
        }
      }
    });

    test(
      'routes both directions of reciprocal multi-layer edges distinctly',
      () {
        // a -> b -> c creates rank(a)=0, rank(b)=1, rank(c)=2, so both (a, c)
        // and (c, a) span 2 layers and share a dummy-node chain.
        final model = parsePeg('''
          a = b / c
          b = c
          c = a / 'x'
        ''');
        final dg = buildDependencyGraph(model);
        final svg = renderDependencyGraphSvg(
          dg,
          layout: DependencyLayoutKind.layered,
        );
        final edgePaths = RegExp(r'<path class="dg-edge[^"]*"[^>]*d="([^"]+)"')
            .allMatches(svg)
            .map((m) => m.group(1)!)
            .toList();
        // Expect 4 edges: (a,b), (b,c), (a,c), (c,a).
        check(edgePaths.length).equals(4);
        // Both multi-layer reciprocal edges (a,c) and (c,a) must use routed
        // quadratic spline paths (`Q`), and their paths must be distinct.
        final routed = edgePaths.where((d) => d.contains(' Q')).toList();
        check(routed.length).equals(2);
        check(routed[0] == routed[1]).isFalse;
      },
    );

    test(
      'does not color bridge edges between disjoint cycles as cycle edges',
      () {
        final model = parsePeg('''
        a = a / b
        b = b / 'x'
      ''');
        final dg = buildDependencyGraph(model);
        check(dg.cycleRules).deepEquals({'a', 'b'});
        check(dg.sccIndex['a'] == dg.sccIndex['b']).isFalse;
        final svg = renderDependencyGraphSvg(dg);
        final cycleEdges = 'dg-edge dg-edge-cycle'.allMatches(svg).length;
        // Only self-loops (a->a) and (b->b), never bridge (a->b).
        check(cycleEdges).equals(2);
      },
    );

    test('scopes SVG marker IDs with idPrefix', () {
      final model = parsePeg('''
start = a
a = a / 'x'
''');
      final svg = renderDependencyGraphSvg(
        buildDependencyGraph(model),
        idPrefix: 'wb-custom',
      );
      check(svg).contains('id="wb-custom-arrow"');
      check(svg).contains('id="wb-custom-arrow-cycle"');
      check(svg).contains('url(#wb-custom-arrow)');
      check(svg).contains('url(#wb-custom-arrow-cycle)');
    });
  });
}
