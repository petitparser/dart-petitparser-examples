import 'package:more/graph.dart';
import 'package:petitparser_examples/gedcom.dart';
import 'package:test/scaffolding.dart';

import '../utils/checks.dart';

GedcomDocument _buildThreeGenerationTree() {
  final doc = GedcomDocument.empty();
  final gp1 = doc.addIndividual(
    givenName: 'Grandfather',
    surname: 'Smith',
    sex: GedcomSex.male,
  );
  final gp2 = doc.addIndividual(
    givenName: 'Grandmother',
    surname: 'Jones',
    sex: GedcomSex.female,
  );
  final dad = doc.addIndividual(
    givenName: 'Father',
    surname: 'Smith',
    sex: GedcomSex.male,
  );
  final mom = doc.addIndividual(
    givenName: 'Mother',
    surname: 'Brown',
    sex: GedcomSex.female,
  );
  final focus = doc.addIndividual(
    givenName: 'Alice',
    surname: 'Smith',
    sex: GedcomSex.female,
  );
  final sibling = doc.addIndividual(
    givenName: 'Bob',
    surname: 'Smith',
    sex: GedcomSex.male,
  );
  final spouse = doc.addIndividual(
    givenName: 'Charlie',
    surname: 'Clark',
    sex: GedcomSex.male,
  );
  final child1 = doc.addIndividual(
    givenName: 'Daisy',
    surname: 'Clark',
    sex: GedcomSex.female,
  );
  final child2 = doc.addIndividual(
    givenName: 'Evan',
    surname: 'Clark',
    sex: GedcomSex.male,
  );

  doc.addFamily(husband: gp1, wife: gp2, children: [dad]);
  doc.addFamily(husband: dad, wife: mom, children: [focus, sibling]);
  doc.addFamily(husband: spouse, wife: focus, children: [child1, child2]);
  return doc;
}

void main() {
  group('layered layout', () {
    test('builds focused pedigree + descendant layout with ancestors above and descendants below', () {
      final doc = _buildThreeGenerationTree();
      final alice = doc.individuals.firstWhere((p) => p.name?.given == 'Alice');

      final result = GedcomGraphLayout.compute(
        doc,
        focus: alice,
        strategy: GedcomLayoutStrategy.layered,
        orientation: LayoutOrientation.topToBottom,
      );

      check(result.focusId).equals(alice.id);
      check(result.graph.vertices.whereType<IndividualGraphNode>().length)
          .equals(9);
      check(result.graph.vertices.whereType<FamilyGraphNode>().length)
          .equals(3);

      final gpNode = IndividualGraphNode(doc.individuals.first);
      final dadNode = IndividualGraphNode(
        doc.individuals.firstWhere((p) => p.name?.given == 'Father'),
      );
      final aliceNode = IndividualGraphNode(alice);
      final childNode = IndividualGraphNode(
        doc.individuals.firstWhere((p) => p.name?.given == 'Daisy'),
      );

      final gpY = result.layout.positions[gpNode]!.y;
      final dadY = result.layout.positions[dadNode]!.y;
      final aliceY = result.layout.positions[aliceNode]!.y;
      final childY = result.layout.positions[childNode]!.y;

      check(gpY).isLessThan(dadY);
      check(dadY).isLessThan(aliceY);
      check(aliceY).isLessThan(childY);
      check(result.layout.bounds.width).isGreaterThan(0);
      check(result.layout.bounds.height).isGreaterThan(0);
    });

    test('supports full document layout with aligned spouses and disconnected components', () {
      final doc = _buildThreeGenerationTree();
      doc.addIndividual(givenName: 'Isolated', surname: 'Person');
      final alice = doc.individuals.firstWhere((p) => p.name?.given == 'Alice');
      final charlie = doc.individuals.firstWhere(
        (p) => p.name?.given == 'Charlie',
      );
      final dad = doc.individuals.firstWhere((p) => p.name?.given == 'Father');
      final mom = doc.individuals.firstWhere((p) => p.name?.given == 'Mother');

      final result = GedcomGraphLayout.compute(
        doc,
        focus: alice,
        fullDocument: true,
        strategy: GedcomLayoutStrategy.layered,
      );

      check(result.focusId).equals(alice.id);
      check(result.graph.vertices.whereType<IndividualGraphNode>().length)
          .equals(10);
      for (final v in result.graph.vertices) {
        check(result.layout.positions[v]).isNotNull();
      }
      // Spouses without recorded parents align with their partner's generation.
      check(result.layout.positions[IndividualGraphNode(mom)]!.y)
          .equals(result.layout.positions[IndividualGraphNode(dad)]!.y);
      check(result.layout.positions[IndividualGraphNode(charlie)]!.y)
          .equals(result.layout.positions[IndividualGraphNode(alice)]!.y);
    });
  });

  group('tree, radial, and edge-case layouts', () {
    test('supports tree, radial, and left-to-right orientations', () {
      final doc = _buildThreeGenerationTree();
      final gp = doc.individuals.first;
      final dad = doc.individuals.firstWhere((p) => p.name?.given == 'Father');
      final alice = doc.individuals.firstWhere((p) => p.name?.given == 'Alice');
      final daisy = doc.individuals.firstWhere((p) => p.name?.given == 'Daisy');

      final horizontal = GedcomGraphLayout.compute(
        doc,
        focus: alice,
        strategy: GedcomLayoutStrategy.layered,
        orientation: LayoutOrientation.leftToRight,
      );
      final gpX = horizontal.layout.positions[IndividualGraphNode(gp)]!.x;
      final aliceX = horizontal.layout.positions[IndividualGraphNode(alice)]!.x;
      check(gpX).isLessThan(aliceX);

      final tree = GedcomGraphLayout.compute(
        doc,
        focus: alice,
        strategy: GedcomLayoutStrategy.tree,
      );
      check(tree.layout.positions.length).equals(tree.graph.vertices.length);
      // Tree layout flows top-down from ancestors through focus to descendants.
      check(tree.layout.positions[IndividualGraphNode(gp)]!.y)
          .isLessThan(tree.layout.positions[IndividualGraphNode(dad)]!.y);
      check(tree.layout.positions[IndividualGraphNode(dad)]!.y)
          .isLessThan(tree.layout.positions[IndividualGraphNode(alice)]!.y);
      check(tree.layout.positions[IndividualGraphNode(alice)]!.y)
          .isLessThan(tree.layout.positions[IndividualGraphNode(daisy)]!.y);

      final radial = GedcomGraphLayout.compute(
        doc,
        focus: alice,
        strategy: GedcomLayoutStrategy.radial,
      );
      check(radial.layout.positions.length)
          .equals(radial.graph.vertices.length);

      check(IndividualGraphNode(alice).toString()).contains('Alice');
      check(FamilyGraphNode(doc.families.first).toString()).contains('F1');
    });

    test('handles pedigree collapse and cross-generation marriage cleanly', () {
      final doc = GedcomDocument.empty();
      final a = doc.addIndividual(
        givenName: 'A',
        surname: 'Royal',
        sex: GedcomSex.male,
      );
      final b = doc.addIndividual(
        givenName: 'B',
        surname: 'Royal',
        sex: GedcomSex.female,
      );
      final c = doc.addIndividual(
        givenName: 'C',
        surname: 'Royal',
        sex: GedcomSex.male,
      );
      final d = doc.addIndividual(
        givenName: 'D',
        surname: 'Royal',
        sex: GedcomSex.female,
      );
      final e = doc.addIndividual(
        givenName: 'E',
        surname: 'Royal',
        sex: GedcomSex.female,
      );
      final f = doc.addIndividual(
        givenName: 'F',
        surname: 'Royal',
        sex: GedcomSex.male,
      );

      doc.addFamily(husband: a, wife: b, children: [c, d]);
      // Cross-generation marriage: uncle C marries niece E (daughter of D)
      doc.addFamily(wife: d, children: [e]);
      doc.addFamily(husband: c, wife: e, children: [f]);

      final result = GedcomGraphLayout.compute(
        doc,
        focus: f,
        strategy: GedcomLayoutStrategy.layered,
      );
      check(result.layout.positions.length)
          .equals(result.graph.vertices.length);
      for (final pos in result.layout.positions.values) {
        check(pos.x.isFinite).isTrue;
        check(pos.y.isFinite).isTrue;
      }
    });

    test('handles empty document cleanly', () {
      final empty = GedcomDocument.empty();
      final result = GedcomGraphLayout.compute(empty, fullDocument: true);
      check(result.graph.vertices).isEmpty;
      check(result.layout.positions).isEmpty;
    });
  });

  group('kinship path finding', () {
    test('computes shortest relationship path via package:more', () {
      final doc = _buildThreeGenerationTree();
      final gp = doc.individuals.first;
      final daisy = doc.individuals.firstWhere((p) => p.name?.given == 'Daisy');
      final isolated = doc.addIndividual(
        givenName: 'Unrelated',
        surname: 'Person',
      );

      final path = GedcomGraphLayout.shortestRelationshipPath(doc, gp, daisy);
      check(path).isNotNull();
      check(path!.first).equals(IndividualGraphNode(gp));
      check(path.last).equals(IndividualGraphNode(daisy));

      final noPath = GedcomGraphLayout.shortestRelationshipPath(
        doc,
        gp,
        isolated,
      );
      check(noPath).isNull;
    });
  });
}
