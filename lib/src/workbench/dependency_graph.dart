import 'dart:collection';
import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:more/graph.dart';

import 'escaping.dart';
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
    this.sccIndex = const {},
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

  /// Maps each vertex name to its strongly connected component index.
  final Map<String, int> sccIndex;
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
  final sccIndex = <String, int>{};
  var componentId = 0;
  for (final component in tarjanStronglyConnected(
    graph.vertices,
    successorsOf: graph.successorsOf,
    vertexStrategy: graph.vertexStrategy,
  )) {
    for (final v in component) {
      sccIndex[v] = componentId;
    }
    componentId++;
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
    sccIndex: sccIndex,
  );
}

/// Returns a neighborhood subgraph centered on [centerRule] containing every
/// vertex reachable within [maxHops] incoming or outgoing edges.
///
/// Returns [model] unchanged when [centerRule] is not in [model] or
/// [maxHops] is negative.
DependencyGraphModel scopeDependencyGraph(
  DependencyGraphModel model,
  String centerRule, {
  int maxHops = 1,
}) {
  if (maxHops < 0 || !model.graph.vertices.contains(centerRule)) {
    return model;
  }
  final kept = <String>{centerRule};
  final queue = Queue<(String, int)>()..add((centerRule, 0));
  while (queue.isNotEmpty) {
    final (vertex, depth) = queue.removeFirst();
    if (depth >= maxHops) continue;
    for (final next in model.graph.successorsOf(vertex)) {
      if (kept.add(next)) {
        queue.add((next, depth + 1));
      }
    }
    for (final prev in model.graph.predecessorsOf(vertex)) {
      if (kept.add(prev)) {
        queue.add((prev, depth + 1));
      }
    }
  }
  final sub = Graph<String, int>(isDirected: true);
  for (final v in model.graph.vertices) {
    if (kept.contains(v)) sub.addVertex(v);
  }
  for (final edge in model.graph.edges) {
    if (kept.contains(edge.source) && kept.contains(edge.target)) {
      sub.addEdge(edge.source, edge.target, value: edge.value);
    }
  }
  return DependencyGraphModel(
    graph: sub,
    startRule: kept.contains(model.startRule) ? model.startRule : null,
    cycleRules: model.cycleRules.intersection(kept),
    unreachableRules: model.unreachableRules.intersection(kept),
    undefinedRules: model.undefinedRules.intersection(kept),
    sccIndex: {
      for (final entry in model.sccIndex.entries)
        if (kept.contains(entry.key)) entry.key: entry.value,
    },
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
  String idPrefix = 'dg',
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

  final vertexCount = graph.vertices.length;
  final strategy = switch (layout) {
    DependencyLayoutKind.layered => _FastLayeredLayout(
      root:
          depGraph.startRule != null &&
              graph.vertices.contains(depGraph.startRule)
          ? depGraph.startRule
          : null,
      vertexDistance: 28,
      layerDistance: 48,
    ),
    DependencyLayoutKind.stress => StressLayout<String>(
      seed: 42,
      vertexDistance: 64,
      iterations: vertexCount > 100 ? 40 : 100,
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
        (layout == DependencyLayoutKind.stress ||
            layout == DependencyLayoutKind.radial) &&
        vertexCount <= 150,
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

  final safePrefix = escapeHtmlAttr(idPrefix);
  final arrowId = '$safePrefix-arrow';
  final arrowCycleId = '$safePrefix-arrow-cycle';
  final out = StringBuffer()
    ..writeln(
      '<svg class="dg-svg" xmlns="http://www.w3.org/2000/svg" '
      'viewBox="0 0 ${_fmt(width)} ${_fmt(height)}" '
      'width="${_fmt(width)}" height="${_fmt(height)}">',
    )
    ..writeln('<style>$_dgStyles</style>')
    ..writeln(
      '<defs>'
      '<marker id="$arrowId" viewBox="0 0 10 10" refX="9" refY="5" '
      'markerWidth="6" markerHeight="6" orient="auto-start-reverse">'
      '<path d="M 0 1 L 10 5 L 0 9 z" fill="#64748b"/>'
      '</marker>'
      '<marker id="$arrowCycleId" viewBox="0 0 10 10" refX="9" refY="5" '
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
    final srcScc = depGraph.sccIndex[edge.source];
    final isCycleEdge =
        depGraph.cycleRules.contains(edge.source) &&
        depGraph.cycleRules.contains(edge.target) &&
        srcScc != null &&
        srcScc == depGraph.sccIndex[edge.target];
    final edgeClass = isCycleEdge ? 'dg-edge dg-edge-cycle' : 'dg-edge';
    final marker = isCycleEdge ? 'url(#$arrowCycleId)' : 'url(#$arrowId)';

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
      ..writeln(
        '<g class="${classes.join(' ')}" data-rule="${escapeHtmlAttr(v)}">',
      )
      ..writeln(
        '<rect x="${_fmt(x)}" y="${_fmt(y)}" '
        'width="${_fmt(s.width)}" height="${_fmt(s.height)}" rx="5" ry="5"/>',
      )
      ..writeln(
        '<text x="${_fmt(x + s.width / 2)}" y="${_fmt(y + s.height / 2 + 4.2)}" '
        'text-anchor="middle">${escapeHtmlAttr(v)}</text>',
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

final class _LayerNode {
  new({
    this.vertex,
    required this.rank,
    required this.width,
    required this.height,
  });

  final String? vertex;
  final int rank;
  final double width;
  final double height;
  final List<_LayerNode> preds = [];
  final List<_LayerNode> succs = [];
  int order = 0;
  double x = 0;
  double y = 0;
}

/// Fast Sugiyama-style layered layout that avoids super-cubic adjacent
/// transposition passes so large grammars (200+ rules) lay out in milliseconds.
final class _FastLayeredLayout extends GraphLayout<String> {
  const new({this.root, this.vertexDistance = 28.0, this.layerDistance = 48.0});

  final String? root;
  final double vertexDistance;
  final double layerDistance;

  @override
  LayoutResult<String> layoutComponent(LayoutInput<String> input) {
    final allVertices = input.vertices.toList(growable: false);
    final (sizes, _) = input.computeExtents(allVertices);
    if (allVertices.isEmpty) return LayoutResult.empty<String>();
    if (allVertices.length == 1) {
      return LayoutResult<String>(
        positions: {allVertices.first: const LayoutPoint(0, 0)},
        vertexSizes: sizes,
      );
    }

    final vertexSet = allVertices.toSet();
    final (dagSucc, forwardEdges, reversedEdges) = _removeCyclesIterative(
      allVertices,
      vertexSet,
      input.successorsOf,
      root: root,
    );
    final ranks = _assignTightenedRanks(allVertices, dagSucc);

    var maxRank = 0;
    for (final r in ranks.values) {
      if (r > maxRank) maxRank = r;
    }

    final layers = List<List<_LayerNode>>.generate(maxRank + 1, (_) => []);
    final realNodes = <String, _LayerNode>{};
    for (final v in allVertices) {
      final sz = sizes[v]!;
      final r = ranks[v]!;
      final node = _LayerNode(
        vertex: v,
        rank: r,
        width: sz.width,
        height: sz.height,
      );
      realNodes[v] = node;
      layers[r].add(node);
    }

    const maxDummyNodes = 2000;
    var dummyCount = 0;
    final dummyChains = <(String, String), List<_LayerNode>>{};
    for (final u in allVertices) {
      final uNode = realNodes[u]!;
      final uRank = uNode.rank;
      for (final v in dagSucc[u]!) {
        final vNode = realNodes[v]!;
        final vRank = vNode.rank;
        final span = vRank - uRank;
        if (span <= 0) continue;
        if (span == 1 || dummyCount + span - 1 > maxDummyNodes) {
          uNode.succs.add(vNode);
          vNode.preds.add(uNode);
        } else {
          final chain = <_LayerNode>[];
          var prev = uNode;
          for (var r = uRank + 1; r < vRank; r++) {
            final dummy = _LayerNode(rank: r, width: 6.0, height: 1.0);
            layers[r].add(dummy);
            prev.succs.add(dummy);
            dummy.preds.add(prev);
            chain.add(dummy);
            prev = dummy;
            dummyCount++;
          }
          prev.succs.add(vNode);
          vNode.preds.add(prev);
          dummyChains[(u, v)] = chain;
        }
      }
    }

    // Fast barycenter crossing-reduction sweeps: O(sweeps * (N log N + E)).
    var totalNodes = 0;
    for (final layer in layers) {
      totalNodes += layer.length;
      for (var i = 0; i < layer.length; i++) {
        layer[i].order = i;
      }
    }
    final sweeps = totalNodes > 300 ? 6 : 12;
    for (var sweep = 0; sweep < sweeps; sweep++) {
      if (sweep.isEven) {
        for (var l = 1; l < layers.length; l++) {
          _sortLayerByBarycenter(layers[l], usePredecessors: true);
        }
      } else {
        for (var l = layers.length - 2; l >= 0; l--) {
          _sortLayerByBarycenter(layers[l], usePredecessors: false);
        }
      }
    }

    // Assign vertical layer coordinates.
    var currentY = 0.0;
    var prevMaxH = 0.0;
    for (var l = 0; l < layers.length; l++) {
      final layer = layers[l];
      var maxH = 0.0;
      for (final node in layer) {
        if (node.height > maxH) maxH = node.height;
      }
      if (l > 0) {
        currentY += (prevMaxH + maxH) / 2.0 + layerDistance;
      }
      for (final node in layer) {
        node.y = currentY;
      }
      prevMaxH = maxH;
    }

    // Assign overlap-free horizontal coordinates via centered barycenter passes.
    for (final layer in layers) {
      _packCentered(layer, vertexDistance);
    }
    for (var pass = 0; pass < 4; pass++) {
      if (pass.isEven) {
        for (var l = 1; l < layers.length; l++) {
          _alignLayerHorizontally(
            layers[l],
            vertexDistance,
            usePredecessors: true,
          );
        }
      } else {
        for (var l = layers.length - 2; l >= 0; l--) {
          _alignLayerHorizontally(
            layers[l],
            vertexDistance,
            usePredecessors: false,
          );
        }
      }
    }

    final positions = <String, LayoutPoint>{
      for (final v in allVertices)
        v: LayoutPoint(realNodes[v]!.x, realNodes[v]!.y),
    };
    final edgeRoutes = <(String, String), List<LayoutPoint>>{};
    for (final entry in dummyChains.entries) {
      final edge = entry.key;
      final reverseEdge = (edge.$2, edge.$1);
      final hasForward = forwardEdges.contains(edge);
      final hasReversed = reversedEdges.contains(reverseEdge);
      if (hasForward && hasReversed) {
        edgeRoutes[edge] = [
          for (final n in entry.value) LayoutPoint(n.x - 6.0, n.y),
        ];
        edgeRoutes[reverseEdge] = [
          for (final n in entry.value.reversed) LayoutPoint(n.x + 6.0, n.y),
        ];
      } else if (hasReversed) {
        edgeRoutes[reverseEdge] = [
          for (final n in entry.value.reversed) LayoutPoint(n.x, n.y),
        ];
      } else if (hasForward) {
        edgeRoutes[edge] = [for (final n in entry.value) LayoutPoint(n.x, n.y)];
      }
    }

    return LayoutResult<String>(
      positions: positions,
      edgeRoutes: edgeRoutes,
      vertexSizes: sizes,
    );
  }
}

(Map<String, List<String>>, Set<(String, String)>, Set<(String, String)>)
_removeCyclesIterative(
  List<String> allVertices,
  Set<String> vertexSet,
  Iterable<String> Function(String) successorsOf, {
  String? root,
}) {
  final dagSets = <String, Set<String>>{
    for (final v in allVertices) v: <String>{},
  };
  final forward = <(String, String)>{};
  final reversed = <(String, String)>{};
  final inDegree = <String, int>{for (final v in allVertices) v: 0};
  final adj = <String, List<String>>{};
  for (final u in allVertices) {
    final next = <String>[];
    for (final v in successorsOf(u)) {
      if (u == v || !vertexSet.contains(v)) continue;
      next.add(v);
      inDegree[v] = (inDegree[v] ?? 0) + 1;
    }
    adj[u] = next;
  }

  // Visit start rule first, then zero-in-degree roots, then remaining vertices.
  final startOrder = <String>[
    if (root != null && vertexSet.contains(root)) root,
    for (final v in allVertices)
      if (v != root && inDegree[v] == 0) v,
    for (final v in allVertices)
      if (v != root && inDegree[v] != 0) v,
  ];

  final visited = <String>{};
  final onStack = <String>{};
  final stack = <(String, int)>[];

  for (final start in startOrder) {
    if (!visited.add(start)) continue;
    onStack.add(start);
    stack.add((start, 0));
    while (stack.isNotEmpty) {
      final (u, idx) = stack.last;
      final neighbors = adj[u]!;
      if (idx >= neighbors.length) {
        stack.removeLast();
        onStack.remove(u);
        continue;
      }
      stack[stack.length - 1] = (u, idx + 1);
      final v = neighbors[idx];
      if (onStack.contains(v)) {
        dagSets[v]!.add(u);
        reversed.add((u, v));
      } else {
        dagSets[u]!.add(v);
        forward.add((u, v));
        if (visited.add(v)) {
          onStack.add(v);
          stack.add((v, 0));
        }
      }
    }
  }

  final dag = <String, List<String>>{
    for (final entry in dagSets.entries)
      entry.key: entry.value.toList(growable: false),
  };
  return (dag, forward, reversed);
}

Map<String, int> _assignTightenedRanks(
  List<String> allVertices,
  Map<String, List<String>> dagSucc,
) {
  final inDegree = <String, int>{for (final v in allVertices) v: 0};
  final preds = <String, List<String>>{for (final v in allVertices) v: []};
  for (final u in allVertices) {
    for (final v in dagSucc[u]!) {
      inDegree[v] = inDegree[v]! + 1;
      preds[v]!.add(u);
    }
  }

  final queue = Queue<String>();
  for (final v in allVertices) {
    if (inDegree[v] == 0) queue.add(v);
  }
  final rank = <String, int>{for (final v in allVertices) v: 0};
  while (queue.isNotEmpty) {
    final u = queue.removeFirst();
    final nextRank = rank[u]! + 1;
    for (final v in dagSucc[u]!) {
      if (nextRank > rank[v]!) rank[v] = nextRank;
      final remaining = inDegree[v]! - 1;
      inDegree[v] = remaining;
      if (remaining == 0) queue.add(v);
    }
  }

  // Pull vertices closer to their successors to minimize long-edge spans.
  for (var iter = 0; iter < 6; iter++) {
    var improved = false;
    for (final u in allVertices) {
      final succs = dagSucc[u]!;
      if (succs.isEmpty) continue;
      var minSucc = 0x7fffffff;
      for (final v in succs) {
        final r = rank[v]!;
        if (r < minSucc) minSucc = r;
      }
      final maxAllowed = minSucc - 1;
      if (maxAllowed > rank[u]! && preds[u]!.length <= succs.length) {
        rank[u] = maxAllowed;
        improved = true;
      }
    }
    if (!improved) break;
  }

  var minRank = 0x7fffffff;
  for (final r in rank.values) {
    if (r < minRank) minRank = r;
  }
  if (minRank != 0 && minRank < 0x7fffffff) {
    for (final v in allVertices) {
      rank[v] = rank[v]! - minRank;
    }
  }
  return rank;
}

void _sortLayerByBarycenter(
  List<_LayerNode> layer, {
  required bool usePredecessors,
}) {
  if (layer.length <= 1) return;
  final scores = List<double>.filled(layer.length, 0);
  final indexed = List<int>.generate(layer.length, (i) => i);
  for (var i = 0; i < layer.length; i++) {
    final node = layer[i];
    final neighbors = usePredecessors ? node.preds : node.succs;
    var sum = 0.0;
    var count = 0;
    final targetRank = usePredecessors ? node.rank - 1 : node.rank + 1;
    for (final n in neighbors) {
      if (n.rank == targetRank) {
        sum += n.order;
        count++;
      }
    }
    scores[i] = count == 0 ? i.toDouble() : sum / count;
  }
  indexed.sort((a, b) {
    final cmp = scores[a].compareTo(scores[b]);
    return cmp != 0 ? cmp : layer[a].order.compareTo(layer[b].order);
  });
  final reordered = [for (final idx in indexed) layer[idx]];
  for (var i = 0; i < reordered.length; i++) {
    reordered[i].order = i;
    layer[i] = reordered[i];
  }
}

void _packCentered(List<_LayerNode> layer, double gap) {
  if (layer.isEmpty) return;
  var cursor = 0.0;
  for (var i = 0; i < layer.length; i++) {
    final node = layer[i];
    if (i > 0) cursor += gap;
    node.x = cursor + node.width / 2.0;
    cursor += node.width;
  }
  final center = cursor / 2.0;
  for (final node in layer) {
    node.x -= center;
  }
}

void _alignLayerHorizontally(
  List<_LayerNode> layer,
  double gap, {
  required bool usePredecessors,
}) {
  final n = layer.length;
  if (n == 0) return;
  final desired = List<double>.filled(n, 0);
  for (var i = 0; i < n; i++) {
    final node = layer[i];
    final neighbors = usePredecessors ? node.preds : node.succs;
    var sum = 0.0;
    var count = 0;
    final targetRank = usePredecessors ? node.rank - 1 : node.rank + 1;
    for (final nb in neighbors) {
      if (nb.rank == targetRank) {
        sum += nb.x;
        count++;
      }
    }
    desired[i] = count == 0 ? node.x : sum / count;
  }

  // Left-to-right compaction preserving minimum inter-node spacing.
  final leftX = List<double>.of(desired);
  for (var i = 1; i < n; i++) {
    final minSep = (layer[i - 1].width + layer[i].width) / 2.0 + gap;
    if (leftX[i] < leftX[i - 1] + minSep) {
      leftX[i] = leftX[i - 1] + minSep;
    }
  }

  // Right-to-left compaction preserving minimum inter-node spacing.
  final rightX = List<double>.of(desired);
  for (var i = n - 2; i >= 0; i--) {
    final minSep = (layer[i].width + layer[i + 1].width) / 2.0 + gap;
    if (rightX[i] > rightX[i + 1] - minSep) {
      rightX[i] = rightX[i + 1] - minSep;
    }
  }

  // Averaging left- and right-biased placements stays strictly overlap-free.
  for (var i = 0; i < n; i++) {
    layer[i].x = (leftX[i] + rightX[i]) / 2.0;
  }
}
