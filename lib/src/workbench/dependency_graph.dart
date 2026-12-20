import 'dart:collection';
import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:more/graph.dart';

import 'model.dart';

/// Layout strategy for rendering the grammar dependency graph.
enum DependencyLayoutKind {
  /// Hierarchical Sugiyama layered layout.
  layered,

  /// Force/stress majorization layout.
  stress,

  /// Rooted tree/forest layout.
  tree,

  /// Concentric radial layout around the start rule.
  radial,
}

/// Call-graph representation of rule references inside a [GrammarModel].
@immutable
final class DependencyGraphModel {
  /// Creates a [DependencyGraphModel].
  const new({
    required this.graph,
    required this.startRule,
    required this.cycleRules,
    required this.unreachableRules,
    required this.undefinedRules,
  });

  /// Directed graph where edges record `(caller -> callee)` with call counts.
  final Graph<String, int> graph;

  /// Effective start rule name, if any.
  final String? startRule;

  /// Rules participating in a direct self-loop or multi-rule SCC cycle.
  final Set<String> cycleRules;

  /// Declared rules not reachable from [startRule].
  final Set<String> unreachableRules;

  /// Referenced rule names not declared in the source [GrammarModel].
  final Set<String> undefinedRules;
}

/// Builds a [DependencyGraphModel] from [model].
DependencyGraphModel buildDependencyGraph(GrammarModel model) {
  final graph = Graph<String, int>(isDirected: true);
  final declared = {for (final rule in model.rules) rule.name};
  final undefinedRules = <String>{};

  for (final rule in model.rules) {
    graph.addVertex(rule.name);
  }

  for (final rule in model.rules) {
    final paramSet = rule.parameterNames.toSet();
    final counts = <String, int>{};
    _collectRefs(rule.expression, paramSet, counts);
    for (final entry in counts.entries) {
      final target = entry.key;
      if (!declared.contains(target)) {
        undefinedRules.add(target);
        graph.addVertex(target);
      }
      graph.addEdge(rule.name, target, value: entry.value);
    }
  }

  final cycleRules = <String>{};
  for (final component in tarjanStronglyConnected(
    graph.vertices,
    successorsOf: graph.successorsOf,
    vertexStrategy: graph.vertexStrategy,
  )) {
    if (component.length > 1) {
      cycleRules.addAll(component);
    } else if (component.length == 1) {
      final v = component.first;
      if (graph.successorsOf(v).contains(v)) {
        cycleRules.add(v);
      }
    }
  }

  final startRule = model.effectiveStartRule;
  final unreachableRules = <String>{};
  if (startRule != null && declared.contains(startRule)) {
    final visited = <String>{startRule};
    final queue = Queue<String>()..add(startRule);
    while (queue.isNotEmpty) {
      final current = queue.removeFirst();
      for (final next in graph.successorsOf(current)) {
        if (visited.add(next)) {
          queue.add(next);
        }
      }
    }
    for (final rule in declared) {
      if (!visited.contains(rule)) {
        unreachableRules.add(rule);
      }
    }
  }

  return DependencyGraphModel(
    graph: graph,
    startRule: startRule,
    cycleRules: cycleRules,
    unreachableRules: unreachableRules,
    undefinedRules: undefinedRules,
  );
}

void _collectRefs(
  GrammarExpr expr,
  Set<String> params,
  Map<String, int> counts,
) {
  if (expr is RefExpr) {
    if (!params.contains(expr.name)) {
      counts[expr.name] = (counts[expr.name] ?? 0) + 1;
    }
    for (final arg in expr.arguments) {
      _collectRefs(arg, params, counts);
    }
    return;
  }
  for (final child in expr.childExpressions) {
    _collectRefs(child, params, counts);
  }
}

const _dgStyles = '''
.dg-svg { font-family: "JetBrains Mono", ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 12px; }
.dg-edge { fill: none; stroke: #64748b; stroke-width: 1.5; }
.dg-edge-cycle { stroke: #d9534f; stroke-width: 1.8; }
.dg-node { cursor: pointer; }
.dg-node rect { fill: #ffffff; stroke: #0e5f8e; stroke-width: 1.5; transition: fill 0.15s; }
.dg-node:hover rect { fill: #eef5fb; }
.dg-node text { fill: #003962; font-weight: 500; }
.dg-node-start rect { fill: #e6f2fa; stroke: #003962; stroke-width: 2.2; }
.dg-node-start text { font-weight: 700; }
.dg-node-cycle rect { fill: #fdf2f2; stroke: #d9534f; stroke-width: 1.8; }
.dg-node-cycle text { fill: #a61717; }
.dg-node-unreachable rect { fill: #f8fafc; stroke: #94a3b8; stroke-dasharray: 4 3; }
.dg-node-unreachable text { fill: #64748b; }
.dg-node-undefined rect { fill: #fff8eb; stroke: #e67e22; stroke-dasharray: 3 2; }
.dg-node-undefined text { fill: #9a5204; }
.dg-node-selected rect { stroke: #003962; stroke-width: 2.8; fill: #dbeafe; }
''';

/// Renders [depGraph] as an interactive SVG using `package:more/graph.dart`.
String renderDependencyGraphSvg(
  DependencyGraphModel depGraph, {
  DependencyLayoutKind layout = DependencyLayoutKind.layered,
  String? selectedRule,
}) {
  final graph = depGraph.graph;
  if (graph.vertices.isEmpty) {
    return '<svg class="dg-svg" xmlns="http://www.w3.org/2000/svg" '
        'viewBox="0 0 240 48" width="240" height="48">'
        '<style>$_dgStyles</style>'
        '<text x="16" y="28" fill="#64748b">No rules to display</text>'
        '</svg>';
  }

  const nodeHeight = 30.0;
  LayoutSize sizeOf(String label) =>
      (width: math.max(70.0, label.length * 7.8 + 24.0), height: nodeHeight);

  final strategy = switch (layout) {
    DependencyLayoutKind.layered => const LayeredLayout<String>(
      orientation: LayoutOrientation.topToBottom,
      vertexDistance: 28,
      layerDistance: 48,
    ),
    DependencyLayoutKind.stress => const StressLayout<String>(
      seed: 42,
      vertexDistance: 64,
    ),
    DependencyLayoutKind.tree => TreeLayout<String>(
      roots:
          depGraph.startRule != null &&
              graph.vertices.contains(depGraph.startRule)
          ? [depGraph.startRule!]
          : null,
      orientation: LayoutOrientation.topToBottom,
      vertexDistance: 28,
      layerDistance: 48,
    ),
    DependencyLayoutKind.radial => RadialLayout<String>(
      root:
          depGraph.startRule != null &&
              graph.vertices.contains(depGraph.startRule)
          ? depGraph.startRule
          : null,
      vertexDistance: 36,
      layerDistance: 84,
    ),
  };

  final result = graph.layout(
    strategy,
    vertexSize: sizeOf,
    packComponents: true,
    componentDirection: LayoutOrientation.leftToRight,
    removeOverlaps:
        layout == DependencyLayoutKind.stress ||
        layout == DependencyLayoutKind.radial,
    normalize: true,
  );

  const pad = 32.0;
  var maxX = 160.0;
  var maxY = 80.0;
  for (final entry in result.positions.entries) {
    final s = sizeOf(entry.key);
    var right = entry.value.x + s.width / 2;
    if (graph.successorsOf(entry.key).contains(entry.key)) {
      right += 28.0;
    }
    maxX = math.max(maxX, right);
    maxY = math.max(maxY, entry.value.y + s.height / 2);
  }
  for (final route in result.edgeRoutes.values) {
    for (final pt in route) {
      maxX = math.max(maxX, pt.x);
      maxY = math.max(maxY, pt.y);
    }
  }
  final width = maxX + pad * 2;
  final height = maxY + pad * 2;

  final out = StringBuffer()
    ..writeln(
      '<svg class="dg-svg" xmlns="http://www.w3.org/2000/svg" '
      'viewBox="0 0 ${_fmt(width)} ${_fmt(height)}" '
      'width="${_fmt(width)}" height="${_fmt(height)}">',
    )
    ..writeln('<style>$_dgStyles</style>')
    ..writeln(
      '<defs>'
      '<marker id="dg-arrow" viewBox="0 0 10 10" refX="9" refY="5" '
      'markerWidth="6" markerHeight="6" orient="auto-start-reverse">'
      '<path d="M 0 1 L 10 5 L 0 9 z" fill="#64748b"/>'
      '</marker>'
      '<marker id="dg-arrow-cycle" viewBox="0 0 10 10" refX="9" refY="5" '
      'markerWidth="6" markerHeight="6" orient="auto-start-reverse">'
      '<path d="M 0 1 L 10 5 L 0 9 z" fill="#d9534f"/>'
      '</marker>'
      '</defs>',
    );

  // Draw edges
  for (final edge in graph.edges) {
    final src = result.positions[edge.source];
    final dst = result.positions[edge.target];
    if (src == null || dst == null) continue;
    final isCycleEdge =
        depGraph.cycleRules.contains(edge.source) &&
        depGraph.cycleRules.contains(edge.target);
    final edgeClass = isCycleEdge ? 'dg-edge dg-edge-cycle' : 'dg-edge';
    final marker = isCycleEdge ? 'url(#dg-arrow-cycle)' : 'url(#dg-arrow)';

    if (edge.source == edge.target) {
      final s = sizeOf(edge.source);
      final sx = src.x + pad + s.width / 2;
      final sy = src.y + pad;
      out.writeln(
        '<path class="$edgeClass" marker-end="$marker" '
        'd="M${_fmt(sx)} ${_fmt(sy - 5)} '
        'C${_fmt(sx + 28)} ${_fmt(sy - 26)} ${_fmt(sx + 28)} ${_fmt(sy + 26)} '
        '${_fmt(sx)} ${_fmt(sy + 5)}"/>',
      );
      continue;
    }

    final route = result.edgeRoutes[(edge.source, edge.target)];
    final srcSize = sizeOf(edge.source);
    final dstSize = sizeOf(edge.target);
    if (route != null && route.isNotEmpty) {
      // `LayeredLayout.edgeRoutes` holds only intermediate dummy bend points.
      final start = _clipToRectBorder(
        src.x,
        src.y,
        srcSize.width / 2,
        srcSize.height / 2,
        route.first.x,
        route.first.y,
      );
      final end = _clipToRectBorder(
        dst.x,
        dst.y,
        dstSize.width / 2,
        dstSize.height / 2,
        route.last.x,
        route.last.y,
      );
      final pts = <({double x, double y})>[
        (x: start.x + pad, y: start.y + pad),
        for (final p in route) (x: p.x + pad, y: p.y + pad),
        (x: end.x + pad, y: end.y + pad),
      ];
      final path = StringBuffer('M${_fmt(pts.first.x)} ${_fmt(pts.first.y)}');
      for (var i = 1; i < pts.length - 2; i++) {
        final midX = (pts[i].x + pts[i + 1].x) / 2;
        final midY = (pts[i].y + pts[i + 1].y) / 2;
        path.write(
          ' Q${_fmt(pts[i].x)} ${_fmt(pts[i].y)} ${_fmt(midX)} ${_fmt(midY)}',
        );
      }
      final ctrl = pts[pts.length - 2];
      final last = pts.last;
      path.write(
        ' Q${_fmt(ctrl.x)} ${_fmt(ctrl.y)} ${_fmt(last.x)} ${_fmt(last.y)}',
      );
      out.writeln('<path class="$edgeClass" marker-end="$marker" d="$path"/>');
    } else {
      final isReciprocal = graph
          .successorsOf(edge.target)
          .contains(edge.source);
      if (layout == DependencyLayoutKind.stress ||
          layout == DependencyLayoutKind.radial ||
          (dst.y - src.y).abs() < 1.0) {
        final start = _clipToRectBorder(
          src.x,
          src.y,
          srcSize.width / 2,
          srcSize.height / 2,
          dst.x,
          dst.y,
        );
        final end = _clipToRectBorder(
          dst.x,
          dst.y,
          dstSize.width / 2,
          dstSize.height / 2,
          src.x,
          src.y,
        );
        final sx = start.x + pad;
        final sy = start.y + pad;
        final ex = end.x + pad;
        final ey = end.y + pad;
        if (isReciprocal) {
          final dx = ex - sx;
          final dy = ey - sy;
          final len = math.sqrt(dx * dx + dy * dy);
          if (len > 0) {
            final cx = (sx + ex) / 2 - (dy / len) * 14.0;
            final cy = (sy + ey) / 2 + (dx / len) * 14.0;
            out.writeln(
              '<path class="$edgeClass" marker-end="$marker" '
              'd="M${_fmt(sx)} ${_fmt(sy)} Q${_fmt(cx)} ${_fmt(cy)} '
              '${_fmt(ex)} ${_fmt(ey)}"/>',
            );
          } else {
            out.writeln(
              '<path class="$edgeClass" marker-end="$marker" '
              'd="M${_fmt(sx)} ${_fmt(sy)} L${_fmt(ex)} ${_fmt(ey)}"/>',
            );
          }
        } else {
          out.writeln(
            '<path class="$edgeClass" marker-end="$marker" '
            'd="M${_fmt(sx)} ${_fmt(sy)} L${_fmt(ex)} ${_fmt(ey)}"/>',
          );
        }
      } else {
        final isDownward = dst.y > src.y;
        final shift = isReciprocal ? (isDownward ? -8.0 : 8.0) : 0.0;
        final x1 = src.x + pad + shift;
        final y1 = isDownward
            ? src.y + pad + srcSize.height / 2
            : src.y + pad - srcSize.height / 2;
        final x2 = dst.x + pad + shift;
        final y2 = isDownward
            ? dst.y + pad - dstSize.height / 2
            : dst.y + pad + dstSize.height / 2;
        final midY = (y1 + y2) / 2;
        out.writeln(
          '<path class="$edgeClass" marker-end="$marker" '
          'd="M${_fmt(x1)} ${_fmt(y1)} C${_fmt(x1)} ${_fmt(midY)} '
          '${_fmt(x2)} ${_fmt(midY)} ${_fmt(x2)} ${_fmt(y2)}"/>',
        );
      }
    }
  }

  // Draw vertices
  for (final v in graph.vertices) {
    final pos = result.positions[v];
    if (pos == null) continue;
    final s = sizeOf(v);
    final x = pos.x + pad - s.width / 2;
    final y = pos.y + pad - s.height / 2;
    final classes = <String>['dg-node'];
    if (v == depGraph.startRule) classes.add('dg-node-start');
    if (depGraph.cycleRules.contains(v)) classes.add('dg-node-cycle');
    if (depGraph.unreachableRules.contains(v)) {
      classes.add('dg-node-unreachable');
    }
    if (depGraph.undefinedRules.contains(v)) classes.add('dg-node-undefined');
    if (v == selectedRule) classes.add('dg-node-selected');

    out
      ..writeln('<g class="${classes.join(' ')}" data-rule="${_esc(v)}">')
      ..writeln(
        '<rect x="${_fmt(x)}" y="${_fmt(y)}" '
        'width="${_fmt(s.width)}" height="${_fmt(s.height)}" rx="5" ry="5"/>',
      )
      ..writeln(
        '<text x="${_fmt(x + s.width / 2)}" y="${_fmt(y + s.height / 2 + 4.2)}" '
        'text-anchor="middle">${_esc(v)}</text>',
      )
      ..writeln('</g>');
  }

  out.writeln('</svg>');
  return out.toString();
}

/// Exports [depGraph] in Graphviz DOT format using `package:more/graph.dart`.
String exportDependencyDot(DependencyGraphModel depGraph) =>
    depGraph.graph.toDot(
      graphAttributes: const {'rankdir': 'TB'},
      vertexLabel: (v) => v,
      vertexAttributes: (v) {
        if (depGraph.cycleRules.contains(v)) {
          return const {
            'color': '#d9534f',
            'style': 'filled',
            'fillcolor': '#fdf2f2',
          };
        }
        if (v == depGraph.startRule) {
          return const {
            'color': '#003962',
            'style': 'filled',
            'fillcolor': '#e6f2fa',
          };
        }
        if (depGraph.undefinedRules.contains(v)) {
          return const {'color': '#e67e22', 'style': 'dashed'};
        }
        if (depGraph.unreachableRules.contains(v)) {
          return const {'color': '#94a3b8', 'style': 'dashed'};
        }
        return const {};
      },
      edgeLabel: (edge) => edge.value > 1 ? '${edge.value}x' : '',
    );

/// Exports [depGraph] as a Mermaid `flowchart TD` diagram.
String exportDependencyMermaid(DependencyGraphModel depGraph) {
  final out = StringBuffer()..writeln('flowchart TD');
  final ids = <String, String>{};
  var idx = 0;
  String idOf(String name) => ids.putIfAbsent(name, () => 'n${idx++}');

  for (final v in depGraph.graph.vertices) {
    final id = idOf(v);
    final label = v.replaceAll('"', '#quot;');
    if (v == depGraph.startRule) {
      out.writeln('  $id(["$label"])');
    } else if (depGraph.undefinedRules.contains(v)) {
      out.writeln('  $id{{"$label"}}');
    } else {
      out.writeln('  $id["$label"]');
    }
  }
  for (final edge in depGraph.graph.edges) {
    final src = idOf(edge.source);
    final dst = idOf(edge.target);
    if (edge.value > 1) {
      out.writeln('  $src -->|${edge.value}x| $dst');
    } else {
      out.writeln('  $src --> $dst');
    }
  }
  return out.toString();
}

({double x, double y}) _clipToRectBorder(
  double cx,
  double cy,
  double halfW,
  double halfH,
  double targetX,
  double targetY,
) {
  final dx = targetX - cx;
  final dy = targetY - cy;
  if (dx == 0 && dy == 0) return (x: cx, y: cy + halfH);
  final tx = dx == 0 ? double.infinity : halfW / dx.abs();
  final ty = dy == 0 ? double.infinity : halfH / dy.abs();
  final t = math.min(tx, ty);
  return (x: cx + dx * t, y: cy + dy * t);
}

String _fmt(double v) => v.toStringAsFixed(1);

String _esc(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
