import 'dart:collection';

import 'package:meta/meta.dart';
import 'package:more/graph.dart';

import 'document.dart';
import 'model.dart';

final class _GedcomNodeStorageStrategy implements StorageStrategy<GedcomNode> {
  const new();

  static bool _equals(GedcomNode a, GedcomNode b) =>
      a.runtimeType == b.runtimeType && a.id == b.id;

  static int _hashCode(GedcomNode node) =>
      Object.hash(node.runtimeType, node.id);

  @override
  Set<GedcomNode> createSet() =>
      LinkedHashSet<GedcomNode>(equals: _equals, hashCode: _hashCode);

  @override
  Map<GedcomNode, R> createMap<R>() =>
      LinkedHashMap<GedcomNode, R>(equals: _equals, hashCode: _hashCode);
}

const _nodeStorage = _GedcomNodeStorageStrategy();

/// Directed edge types in a genealogy [Graph].
///
/// The family tree is represented as a directed bipartite graph whose vertices
/// are [GedcomIndividual]s (people) and [GedcomFamily]s (marriage / union
/// junctions), connected by [spouse] and [child] edges.
enum GedcomGraphEdge {
  /// Edge from a [GedcomIndividual] (parent/spouse) to a [GedcomFamily].
  spouse,

  /// Edge from a [GedcomFamily] to a [GedcomIndividual] (child).
  child,
}

/// Layout strategies available for rendering a genealogy graph via
/// `package:more/graph.dart`.
enum GedcomLayoutStrategy {
  /// Sugiyama hierarchical layered DAG layout ([LayeredLayout]).
  layered,

  /// Buchheim-Walker tree/forest layout ([TreeLayout]).
  tree,

  /// Stress majorization layout ([StressLayout]).
  stress,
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
  final Graph<GedcomNode, GedcomGraphEdge> graph;

  /// The computed 2D vertex positions, sizes, bounds, and edge routes.
  final LayoutResult<GedcomNode> layout;

  /// Generation offset of each vertex (`0` = focus generation, negative =
  /// ancestors, positive = descendants) when computed in focused mode.
  final Map<GedcomNode, int> generations;

  /// Cross-reference ID of the focused individual, if any.
  final String? focusId;

  /// Default rendered size of an individual person card.
  static const LayoutSize defaultPersonSize = (width: 204.0, height: 76.0);

  /// Default rendered size of a family union junction node.
  static const LayoutSize defaultFamilySize = (width: 26.0, height: 26.0);

  /// Returns the rendered size for [node].
  static LayoutSize defaultSizeOf(
    GedcomNode node, {
    LayoutSize personSize = defaultPersonSize,
    LayoutSize familySize = defaultFamilySize,
  }) => switch (node) {
    GedcomIndividual() => personSize,
    GedcomFamily() => familySize,
  };

  /// Builds a directed bipartite [Graph] containing all individuals and
  /// families in [document].
  static Graph<GedcomNode, GedcomGraphEdge> buildFullGraph(
    GedcomDocument document,
  ) {
    final graph = Graph<GedcomNode, GedcomGraphEdge>(
      isDirected: true,
      vertexStrategy: _nodeStorage,
    );
    final personNodes = <String, GedcomIndividual>{};

    for (final person in document.individuals) {
      if (person.id.isEmpty) continue;
      personNodes[person.id] = person;
      graph.addVertex(person);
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

      graph.addVertex(family);
      for (final spouse in spouses) {
        graph.addEdge(spouse, family, value: GedcomGraphEdge.spouse);
      }
      for (final child in children) {
        graph.addEdge(family, child, value: GedcomGraphEdge.child);
      }
    }

    return graph;
  }

  /// Builds a focused pedigree + descendant [Graph] centered on [focus]
  /// (ancestors above, [focus] + spouses + optional siblings at generation `0`,
  /// descendants below) and computes its generational map.
  static ({
    Graph<GedcomNode, GedcomGraphEdge> graph,
    Map<GedcomNode, int> generations,
  })
  buildFocusedGraph(
    GedcomDocument document,
    GedcomIndividual focus, {
    int maxAncestorGenerations = 4,
    int maxDescendantGenerations = 4,
    bool includeSiblings = true,
  }) {
    final graph = Graph<GedcomNode, GedcomGraphEdge>(
      isDirected: true,
      vertexStrategy: _nodeStorage,
    );
    final generations = _nodeStorage.createMap<int>();
    final personNodes = <String, GedcomIndividual>{};
    final includedFamilies = <String, GedcomFamily>{};

    void addPerson(GedcomIndividual person, int generation) {
      if (personNodes.containsKey(person.id)) return;
      personNodes[person.id] = person;
      graph.addVertex(person);
      generations[person] = generation;
    }

    GedcomFamily addFamilyNode(GedcomFamily family, int generation) {
      final existing = includedFamilies[family.id];
      if (existing != null) return existing;
      includedFamilies[family.id] = family;
      graph.addVertex(family);
      generations[family] = generation;
      return family;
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
    LayoutOrientation orientation = LayoutOrientation.leftToRight,
    LayoutSize personSize = defaultPersonSize,
    LayoutSize familySize = defaultFamilySize,
    double vertexDistance = 28.0,
    double? layerDistance,
    int maxAncestorGenerations = 4,
    int maxDescendantGenerations = 4,
    bool includeSiblings = true,
  }) {
    final Graph<GedcomNode, GedcomGraphEdge> graph;
    final Map<GedcomNode, int> generations;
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
        layout: LayoutResult.empty<GedcomNode>(),
        generations: generations,
        focusId: focusId,
      );
    }

    LayoutSize sizeOf(GedcomNode node) =>
        defaultSizeOf(node, personSize: personSize, familySize: familySize);

    final GraphLayout<GedcomNode> layoutStrategy;
    switch (strategy) {
      case GedcomLayoutStrategy.layered:
        int Function(GedcomNode)? layerOf;
        if (generations.isNotEmpty) {
          // Assign even ranks to individuals and odd ranks to their family
          // junctions, then compact to 0..k-1 so there are no empty layers.
          final rawRanks = _nodeStorage.createMap<int>();
          var minRank = 0x7fffffff;
          for (final v in graph.vertices) {
            final gen = generations[v] ?? 0;
            final rank = switch (v) {
              GedcomIndividual() => gen * 2,
              GedcomFamily() => gen * 2 + 1,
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
        layoutStrategy = LayeredLayout<GedcomNode>(
          layerOf: layerOf,
          orientation: orientation,
          ranking: RankingAlgorithm.tightened,
          vertexDistance: vertexDistance,
          layerDistance: layerDistance,
        );
      case GedcomLayoutStrategy.tree:
        final orderedRoots = _treeRootsByHeight(graph);
        layoutStrategy = TreeLayout<GedcomNode>(
          roots: orderedRoots.isNotEmpty ? orderedRoots : null,
          orientation: orientation,
          vertexDistance: vertexDistance,
          layerDistance: layerDistance,
        );
      case GedcomLayoutStrategy.stress:
        layoutStrategy = StressLayout<GedcomNode>(
          seed: 42,
          vertexDistance: vertexDistance + 40.0,
        );
    }

    final result = graph.layout(
      layoutStrategy,
      vertexSize: sizeOf,
      packComponents: true,
      componentDirection: LayoutOrientation.leftToRight,
      removeOverlaps: strategy == GedcomLayoutStrategy.stress,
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
  static List<GedcomNode>? shortestRelationshipPath(
    GedcomDocument document,
    GedcomIndividual from,
    GedcomIndividual to,
  ) {
    final undirected = Graph<GedcomNode, GedcomGraphEdge>(
      isDirected: false,
      vertexStrategy: _nodeStorage,
    );
    final directed = buildFullGraph(document);
    for (final v in directed.vertices) {
      undirected.addVertex(v);
    }
    for (final edge in directed.edges) {
      undirected.addEdge(edge.source, edge.target, value: edge.value);
    }
    if (!undirected.vertices.contains(from) ||
        !undirected.vertices.contains(to)) {
      return null;
    }
    final path = undirected.shortestPath(from, to);
    return path?.vertices;
  }

  /// Returns zero-in-degree vertices ordered by descending longest-path height
  /// so Buchheim-Walker [TreeLayout] builds the deepest ancestor-to-descendant
  /// spine first.
  static List<GedcomNode> _treeRootsByHeight(
    Graph<GedcomNode, GedcomGraphEdge> graph,
  ) {
    final inDegree = _nodeStorage.createMap<int>();
    for (final v in graph.vertices) {
      inDegree[v] = 0;
    }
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

    final memo = _nodeStorage.createMap<int>();
    final visiting = _nodeStorage.createSet();
    int heightOf(GedcomNode node) {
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
