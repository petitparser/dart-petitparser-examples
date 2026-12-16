import 'dart:collection';
import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:more/graph.dart';

import 'document.dart';
import 'model.dart';

/// Vertex in a genealogy [Graph] constructed from a [GedcomDocument].
///
/// The family tree is represented as a directed bipartite graph whose vertices
/// are either [IndividualGraphNode]s (people) or [FamilyGraphNode]s (marriage /
/// union junctions), connected by [GedcomGraphEdge.spouse] and
/// [GedcomGraphEdge.child] edges.
@immutable
sealed class GedcomGraphNode {
  const new();

  /// Unique cross-reference identifier of the underlying GEDCOM record.
  String get id;
}

/// Graph vertex representing a [GedcomIndividual].
@immutable
final class IndividualGraphNode extends GedcomGraphNode {
  /// Creates an [IndividualGraphNode] for [individual].
  const new(this.individual);

  /// The represented individual.
  final GedcomIndividual individual;

  @override
  String get id => individual.id;

  @override
  String toString() => 'IndividualGraphNode(@$id@ ${individual.displayName})';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is IndividualGraphNode && other.id == id;

  @override
  int get hashCode => Object.hash(IndividualGraphNode, id);
}

/// Graph vertex representing a [GedcomFamily] marriage/union junction.
@immutable
final class FamilyGraphNode extends GedcomGraphNode {
  /// Creates a [FamilyGraphNode] for [family].
  const new(this.family);

  /// The represented family.
  final GedcomFamily family;

  @override
  String get id => family.id;

  @override
  String toString() => 'FamilyGraphNode(@$id@)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is FamilyGraphNode && other.id == id;

  @override
  int get hashCode => Object.hash(FamilyGraphNode, id);
}

/// Directed edge types in a genealogy [Graph].
enum GedcomGraphEdge {
  /// Edge from an [IndividualGraphNode] (parent/spouse) to a [FamilyGraphNode].
  spouse,

  /// Edge from a [FamilyGraphNode] to an [IndividualGraphNode] (child).
  child,
}

/// Layout strategies available for rendering a genealogy graph via
/// `package:more/graph.dart`.
enum GedcomLayoutStrategy {
  /// Sugiyama hierarchical layered DAG layout ([LayeredLayout]).
  layered,

  /// Buchheim-Walker tree/forest layout ([TreeLayout]).
  tree,

  /// Concentric radial tree layout ([RadialLayout]).
  radial,
}

/// Computed graph and 2D layout for a genealogy view produced with
/// `package:more/graph.dart`.
@immutable
final class GedcomGraphLayout {
  /// Creates a [GedcomGraphLayout].
  const new({
    required this.graph,
    required this.layout,
    required this.generations,
    this.focusId,
  });

  /// The directed bipartite genealogy graph (`package:more/graph.dart`).
  final Graph<GedcomGraphNode, GedcomGraphEdge> graph;

  /// The computed 2D vertex positions, sizes, bounds, and edge routes.
  final LayoutResult<GedcomGraphNode> layout;

  /// Generation offset of each vertex (`0` = focus generation, negative =
  /// ancestors, positive = descendants) when computed in focused mode.
  final Map<GedcomGraphNode, int> generations;

  /// Cross-reference ID of the focused individual, if any.
  final String? focusId;

  /// Default rendered size of an individual person card.
  static const LayoutSize defaultPersonSize = (width: 204.0, height: 76.0);

  /// Default rendered size of a family union junction node.
  static const LayoutSize defaultFamilySize = (width: 26.0, height: 26.0);

  /// Returns the rendered size for [node].
  static LayoutSize defaultSizeOf(
    GedcomGraphNode node, {
    LayoutSize personSize = defaultPersonSize,
    LayoutSize familySize = defaultFamilySize,
  }) => switch (node) {
    IndividualGraphNode() => personSize,
    FamilyGraphNode() => familySize,
  };

  /// Builds a directed bipartite [Graph] containing all individuals and
  /// families in [document].
  static Graph<GedcomGraphNode, GedcomGraphEdge> buildFullGraph(
    GedcomDocument document,
  ) {
    final graph = Graph<GedcomGraphNode, GedcomGraphEdge>(isDirected: true);
    final personNodes = <String, IndividualGraphNode>{};

    for (final person in document.individuals) {
      if (person.id.isEmpty) continue;
      final node = IndividualGraphNode(person);
      personNodes[person.id] = node;
      graph.addVertex(node);
    }

    for (final family in document.families) {
      if (family.id.isEmpty) continue;
      final spouses = [
        for (final spouseId in family.spouseIds) ?personNodes[spouseId],
      ];
      final children = [
        for (final childId in family.childIds) ?personNodes[childId],
      ];
      if (spouses.isEmpty && children.isEmpty) continue;

      final famNode = FamilyGraphNode(family);
      graph.addVertex(famNode);
      for (final spouse in spouses) {
        graph.addEdge(spouse, famNode, value: GedcomGraphEdge.spouse);
      }
      for (final child in children) {
        graph.addEdge(famNode, child, value: GedcomGraphEdge.child);
      }
    }

    return graph;
  }

  /// Builds a focused pedigree + descendant [Graph] centered on [focus]
  /// (ancestors above, [focus] + spouses + optional siblings at generation `0`,
  /// descendants below) and computes its generational map.
  static ({
    Graph<GedcomGraphNode, GedcomGraphEdge> graph,
    Map<GedcomGraphNode, int> generations,
  })
  buildFocusedGraph(
    GedcomDocument document,
    GedcomIndividual focus, {
    int maxAncestorGenerations = 4,
    int maxDescendantGenerations = 4,
    bool includeSiblings = true,
  }) {
    final graph = Graph<GedcomGraphNode, GedcomGraphEdge>(isDirected: true);
    final generations = <GedcomGraphNode, int>{};
    final personNodes = <String, IndividualGraphNode>{};
    final includedFamilies = <String, FamilyGraphNode>{};

    IndividualGraphNode addPerson(GedcomIndividual person, int generation) {
      final existing = personNodes[person.id];
      if (existing != null) return existing;
      final node = IndividualGraphNode(person);
      personNodes[person.id] = node;
      graph.addVertex(node);
      generations[node] = generation;
      return node;
    }

    FamilyGraphNode addFamilyNode(GedcomFamily family, int generation) {
      final existing = includedFamilies[family.id];
      if (existing != null) return existing;
      final node = FamilyGraphNode(family);
      includedFamilies[family.id] = node;
      graph.addVertex(node);
      generations[node] = generation;
      return node;
    }

    void connectFamily(GedcomFamily family, int parentGeneration) {
      final famNode = addFamilyNode(family, parentGeneration);
      for (final spouseId in family.spouseIds) {
        final spouseNode = personNodes[spouseId];
        if (spouseNode != null) {
          graph.addEdge(spouseNode, famNode, value: GedcomGraphEdge.spouse);
        }
      }
      for (final childId in family.childIds) {
        final childNode = personNodes[childId];
        if (childNode != null) {
          graph.addEdge(famNode, childNode, value: GedcomGraphEdge.child);
        }
      }
    }

    addPerson(focus, 0);

    // 1. Walk ancestors upward (negative generations).
    final ancestorQueue = Queue<(GedcomIndividual, int)>()..add((focus, 0));
    final visitedAncestors = <String>{focus.id};
    final ancestorFamilies = <(GedcomFamily, int)>[];

    while (ancestorQueue.isNotEmpty) {
      final (current, gen) = ancestorQueue.removeFirst();
      if (-gen >= maxAncestorGenerations) continue;
      for (final fam in document.familiesAsChildOf(current)) {
        final parentGen = gen - 1;
        ancestorFamilies.add((fam, parentGen));
        for (final spouseId in fam.spouseIds) {
          final parent = document.individualById(spouseId);
          if (parent != null) {
            addPerson(parent, parentGen);
            if (visitedAncestors.add(parent.id)) {
              ancestorQueue.add((parent, parentGen));
            }
          }
        }
        // Include siblings of the focus individual at generation 0.
        if (includeSiblings && gen == 0) {
          for (final childId in fam.childIds) {
            final sibling = document.individualById(childId);
            if (sibling != null) {
              addPerson(sibling, 0);
            }
          }
        }
      }
    }

    // 2. Walk descendants downward (positive generations) including spouses.
    final descendantQueue = Queue<(GedcomIndividual, int)>()..add((focus, 0));
    final visitedDescendants = <String>{focus.id};
    final descendantFamilies = <(GedcomFamily, int)>[];

    while (descendantQueue.isNotEmpty) {
      final (current, gen) = descendantQueue.removeFirst();
      for (final fam in document.familiesAsSpouseOf(current)) {
        descendantFamilies.add((fam, gen));
        for (final spouseId in fam.spouseIds) {
          final spouse = document.individualById(spouseId);
          if (spouse != null) {
            addPerson(spouse, gen);
          }
        }
        if (gen < maxDescendantGenerations) {
          final childGen = gen + 1;
          for (final childId in fam.childIds) {
            final child = document.individualById(childId);
            if (child != null) {
              addPerson(child, childGen);
              if (visitedDescendants.add(child.id)) {
                descendantQueue.add((child, childGen));
              }
            }
          }
        }
      }
    }

    // 3. Connect all included family edges.
    for (final (fam, parentGen) in ancestorFamilies) {
      connectFamily(fam, parentGen);
    }
    for (final (fam, parentGen) in descendantFamilies) {
      connectFamily(fam, parentGen);
    }

    return (graph: graph, generations: generations);
  }

  /// Computes a 2D [GedcomGraphLayout] for [document] using
  /// `package:more/graph.dart` layout algorithms.
  ///
  /// When [focus] is provided and [fullDocument] is `false`, lays out the
  /// focused pedigree + descendant subgraph centered around [focus]. Otherwise
  /// lays out the entire [document].
  static GedcomGraphLayout compute(
    GedcomDocument document, {
    GedcomIndividual? focus,
    bool fullDocument = false,
    GedcomLayoutStrategy strategy = GedcomLayoutStrategy.layered,
    LayoutOrientation orientation = LayoutOrientation.topToBottom,
    LayoutSize personSize = defaultPersonSize,
    LayoutSize familySize = defaultFamilySize,
    double vertexDistance = 28.0,
    double? layerDistance,
    int maxAncestorGenerations = 4,
    int maxDescendantGenerations = 4,
    bool includeSiblings = true,
  }) {
    final Graph<GedcomGraphNode, GedcomGraphEdge> graph;
    final Map<GedcomGraphNode, int> generations;
    final String? focusId;

    if (!fullDocument && focus != null) {
      final focused = buildFocusedGraph(
        document,
        focus,
        maxAncestorGenerations: maxAncestorGenerations,
        maxDescendantGenerations: maxDescendantGenerations,
        includeSiblings: includeSiblings,
      );
      graph = focused.graph;
      generations = focused.generations;
      focusId = focus.id;
    } else {
      graph = buildFullGraph(document);
      generations = const {};
      focusId = focus?.id;
    }

    if (graph.vertices.isEmpty) {
      return GedcomGraphLayout(
        graph: graph,
        layout: LayoutResult.empty<GedcomGraphNode>(),
        generations: generations,
        focusId: focusId,
      );
    }

    LayoutSize sizeOf(GedcomGraphNode node) =>
        defaultSizeOf(node, personSize: personSize, familySize: familySize);

    final GraphLayout<GedcomGraphNode> layoutStrategy;
    switch (strategy) {
      case GedcomLayoutStrategy.layered:
        int Function(GedcomGraphNode)? layerOf;
        if (generations.isNotEmpty) {
          // Assign even ranks to individuals and odd ranks to their family
          // junctions, then compact to 0..k-1 so there are no empty layers.
          final rawRanks = <GedcomGraphNode, int>{};
          var minRank = 0x7fffffff;
          for (final v in graph.vertices) {
            final gen = generations[v] ?? 0;
            final rank = switch (v) {
              IndividualGraphNode() => gen * 2,
              FamilyGraphNode() => gen * 2 + 1,
            };
            rawRanks[v] = rank;
            if (rank < minRank) minRank = rank;
          }
          final distinct = rawRanks.values.toSet().toList()..sort();
          final rankIndex = <int, int>{
            for (var i = 0; i < distinct.length; i++) distinct[i]: i,
          };
          layerOf = (v) => rankIndex[rawRanks[v] ?? minRank] ?? 0;
        }
        layoutStrategy = LayeredLayout<GedcomGraphNode>(
          layerOf: layerOf,
          orientation: orientation,
          ranking: RankingAlgorithm.tightened,
          vertexDistance: vertexDistance,
          layerDistance: layerDistance,
        );
      case GedcomLayoutStrategy.tree:
        final orderedRoots = _treeRootsByHeight(graph);
        layoutStrategy = TreeLayout<GedcomGraphNode>(
          roots: orderedRoots.isNotEmpty ? orderedRoots : null,
          orientation: orientation,
          vertexDistance: vertexDistance,
          layerDistance: layerDistance,
        );
      case GedcomLayoutStrategy.radial:
        GedcomGraphNode? root;
        if (focus != null) {
          for (final v in graph.vertices) {
            if (v is IndividualGraphNode && v.id == focus.id) {
              root = v;
              break;
            }
          }
        }
        layoutStrategy = RadialLayout<GedcomGraphNode>(
          root: root,
          vertexDistance: vertexDistance,
          layerDistance:
              layerDistance ??
              (math.max(personSize.width, personSize.height) + 40.0),
        );
    }

    final result = graph.layout(
      layoutStrategy,
      vertexSize: sizeOf,
      packComponents: true,
      componentDirection: LayoutOrientation.leftToRight,
      normalize: true,
    );

    return GedcomGraphLayout(
      graph: graph,
      layout: result,
      generations: generations,
      focusId: focusId,
    );
  }

  /// Finds the shortest undirected kinship path between [from] and [to] in
  /// [document] using `package:more/graph.dart`'s [AlgorithmsGraphExtension.shortestPath].
  static List<GedcomGraphNode>? shortestRelationshipPath(
    GedcomDocument document,
    GedcomIndividual from,
    GedcomIndividual to,
  ) {
    final undirected = Graph<GedcomGraphNode, GedcomGraphEdge>(
      isDirected: false,
    );
    final directed = buildFullGraph(document);
    for (final v in directed.vertices) {
      undirected.addVertex(v);
    }
    for (final edge in directed.edges) {
      undirected.addEdge(edge.source, edge.target, value: edge.value);
    }
    final start = IndividualGraphNode(from);
    final goal = IndividualGraphNode(to);
    if (!undirected.vertices.contains(start) ||
        !undirected.vertices.contains(goal)) {
      return null;
    }
    final path = undirected.shortestPath(start, goal);
    return path?.vertices;
  }

  /// Returns zero-in-degree vertices ordered by descending longest-path height
  /// so Buchheim-Walker [TreeLayout] builds the deepest ancestor-to-descendant
  /// spine first.
  static List<GedcomGraphNode> _treeRootsByHeight(
    Graph<GedcomGraphNode, GedcomGraphEdge> graph,
  ) {
    final inDegree = <GedcomGraphNode, int>{
      for (final v in graph.vertices) v: 0,
    };
    for (final edge in graph.edges) {
      if (edge.source != edge.target) {
        inDegree[edge.target] = (inDegree[edge.target] ?? 0) + 1;
      }
    }
    final roots = [
      for (final v in graph.vertices)
        if (inDegree[v] == 0) v,
    ];
    if (roots.length <= 1) return roots;

    final memo = <GedcomGraphNode, int>{};
    final visiting = <GedcomGraphNode>{};
    int heightOf(GedcomGraphNode node) {
      final cached = memo[node];
      if (cached != null) return cached;
      if (!visiting.add(node)) return 0;
      var best = 0;
      for (final next in graph.successorsOf(node)) {
        final h = 1 + heightOf(next);
        if (h > best) best = h;
      }
      visiting.remove(node);
      return memo[node] = best;
    }

    roots.sort((a, b) => heightOf(b).compareTo(heightOf(a)));
    return roots;
  }
}
