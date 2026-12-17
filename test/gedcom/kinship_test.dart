import 'package:petitparser_examples/gedcom.dart';
import 'package:test/scaffolding.dart';

import '../utils/checks.dart';

void _expectRelation(
  GedcomDocument doc,
  GedcomIndividual from,
  GedcomIndividual to,
  String expectedLabel,
  String expectedInverseLabel,
) {
  final relation = GedcomRelationship.between(doc, from, to);
  check(relation).isNotNull();
  final rel = relation!;
  check(rel.from).equals(from);
  check(rel.to).equals(to);
  check(rel.label).equals(expectedLabel);
  check(rel.inverseLabel).equals(expectedInverseLabel);
  if (from.id != to.id) {
    check(
      rel.description,
    ).equals('${from.displayName} is the $expectedLabel of ${to.displayName}');
    check(rel.inverseDescription).equals(
      '${to.displayName} is the $expectedInverseLabel of ${from.displayName}',
    );
  }
}

void main() {
  group('basic and direct relationships', () {
    test('handles self and unrelated individuals', () {
      final doc = GedcomDocument.empty();
      final alice = doc.addIndividual(
        givenName: 'Alice',
        surname: 'Smith',
        sex: GedcomSex.female,
      );
      final bob = doc.addIndividual(
        givenName: 'Bob',
        surname: 'Jones',
        sex: GedcomSex.male,
      );

      final selfRel = GedcomRelationship.between(doc, alice, alice)!;
      check(selfRel.steps).isEmpty;
      check(selfRel.label).equals('self');
      check(selfRel.inverseLabel).equals('self');
      check(selfRel.description)
          .equals('${alice.displayName} is the same individual');
      check(selfRel.inverseDescription)
          .equals('${alice.displayName} is the same individual');

      check(GedcomRelationship.between(doc, alice, bob)).isNull;
    });

    test('names spouses using sex and GEDCOM HUSB/WIFE roles', () {
      final doc = GedcomDocument.empty();
      final husb = doc.addIndividual(
        givenName: 'John',
        surname: 'Doe',
        sex: GedcomSex.male,
      );
      final wife = doc.addIndividual(
        givenName: 'Jane',
        surname: 'Doe',
        sex: GedcomSex.female,
      );
      doc.addFamily(husband: husb, wife: wife);
      _expectRelation(doc, husb, wife, 'husband', 'wife');

      final unknownHusb = doc.addIndividual(givenName: 'Alex', surname: 'Role');
      final unknownWife = doc.addIndividual(givenName: 'Pat', surname: 'Role');
      doc.addFamily(husband: unknownHusb, wife: unknownWife);
      _expectRelation(doc, unknownHusb, unknownWife, 'husband', 'wife');

      final nb1 = doc.addIndividual(
        givenName: 'Sam',
        surname: 'Neutral',
        sex: GedcomSex.nonBinary,
      );
      final nb2 = doc.addIndividual(givenName: 'Taylor', surname: 'Neutral');
      doc.addFamily(husband: nb1, wife: nb2);
      _expectRelation(doc, nb1, nb2, 'spouse', 'wife');

      final fam = GedcomDocument.empty();
      final p1 = fam.addIndividual(givenName: 'A', surname: 'B');
      final p2 = fam.addIndividual(
        givenName: 'C',
        surname: 'D',
        sex: GedcomSex.nonBinary,
      );
      fam.addFamily(husband: p2, wife: p1);
      final rel = GedcomRelationship.between(fam, p2, p1)!;
      check(rel.label).equals('spouse');
      check(rel.inverseLabel).equals('wife');
    });

    test('names ancestors and descendants across many generations', () {
      final doc = GedcomDocument.empty();
      final line = <GedcomIndividual>[
        for (var i = 0; i <= 23; i++)
          doc.addIndividual(
            givenName: 'Gen$i',
            surname: 'Line',
            sex: switch (i % 3) {
              0 => GedcomSex.male,
              1 => GedcomSex.female,
              _ => GedcomSex.nonBinary,
            },
          ),
      ];
      for (var i = 0; i < line.length - 1; i++) {
        if (line[i].sex == GedcomSex.female) {
          doc.addFamily(wife: line[i], children: [line[i + 1]]);
        } else {
          doc.addFamily(husband: line[i], children: [line[i + 1]]);
        }
      }

      // 1..5 generations (male/female/nonBinary)
      _expectRelation(doc, line[0], line[1], 'father', 'daughter');
      _expectRelation(doc, line[1], line[2], 'mother', 'child');
      _expectRelation(doc, line[0], line[2], 'grandfather', 'grandchild');
      _expectRelation(doc, line[1], line[3], 'grandmother', 'grandson');
      _expectRelation(doc, line[2], line[4], 'grandparent', 'granddaughter');
      _expectRelation(
        doc,
        line[0],
        line[3],
        'great-grandfather',
        'great-grandson',
      );
      _expectRelation(
        doc,
        line[0],
        line[4],
        '2nd great-grandfather',
        '2nd great-granddaughter',
      );
      _expectRelation(
        doc,
        line[1],
        line[6],
        '3rd great-mother'.replaceAll('mother', 'grandmother'),
        '3rd great-grandson',
      );
      _expectRelation(
        doc,
        line[2],
        line[8],
        '4th great-grandparent',
        '4th great-grandchild',
      );
      // 13 generations => (13 - 2) = 11 => 11th great-*
      _expectRelation(
        doc,
        line[0],
        line[13],
        '11th great-grandfather',
        '11th great-granddaughter',
      );
      // 23 generations => (23 - 2) = 21 => 21st great-*
      _expectRelation(
        doc,
        line[0],
        line[23],
        '21st great-grandfather',
        '21st great-grandchild',
      );
    });
  });

  group('siblings, aunts/uncles, and cousins', () {
    test(
      'names full siblings, half siblings, aunts/uncles, and nieces/nephews',
      () {
        final doc = GedcomDocument.empty();
        final gpF = doc.addIndividual(
          givenName: 'Grandpa',
          surname: 'Root',
          sex: GedcomSex.male,
        );
        final gpM1 = doc.addIndividual(
          givenName: 'Grandma1',
          surname: 'Root',
          sex: GedcomSex.female,
        );
        final gpM2 = doc.addIndividual(
          givenName: 'Grandma2',
          surname: 'Other',
          sex: GedcomSex.female,
        );

        final bro = doc.addIndividual(
          givenName: 'Bro',
          surname: 'Root',
          sex: GedcomSex.male,
        );
        final sis = doc.addIndividual(
          givenName: 'Sis',
          surname: 'Root',
          sex: GedcomSex.female,
        );
        final sibNb = doc.addIndividual(
          givenName: 'Alex',
          surname: 'Root',
          sex: GedcomSex.nonBinary,
        );
        final halfSis = doc.addIndividual(
          givenName: 'HalfSis',
          surname: 'Root',
          sex: GedcomSex.female,
        );

        doc.addFamily(husband: gpF, wife: gpM1, children: [bro, sis, sibNb]);
        doc.addFamily(husband: gpF, wife: gpM2, children: [halfSis]);

        final nephew = doc.addIndividual(
          givenName: 'Nephew',
          surname: 'Root',
          sex: GedcomSex.male,
        );
        final niece = doc.addIndividual(
          givenName: 'Niece',
          surname: 'Root',
          sex: GedcomSex.female,
        );
        final nibling = doc.addIndividual(
          givenName: 'Nibling',
          surname: 'Root',
          sex: GedcomSex.nonBinary,
        );
        final halfChild = doc.addIndividual(
          givenName: 'HalfChild',
          surname: 'Root',
          sex: GedcomSex.female,
        );

        doc.addFamily(husband: bro, children: [nephew]);
        doc.addFamily(wife: sis, children: [niece, nibling]);
        doc.addFamily(wife: halfSis, children: [halfChild]);

        final sisGrandNiece = doc.addIndividual(
          givenName: 'SisGrandNiece',
          surname: 'Root',
          sex: GedcomSex.female,
        );
        doc.addFamily(wife: niece, children: [sisGrandNiece]);

        final grandNiece = doc.addIndividual(
          givenName: 'GrandNiece',
          surname: 'Root',
          sex: GedcomSex.female,
        );
        doc.addFamily(husband: nephew, children: [grandNiece]);

        final greatGrandNephew = doc.addIndividual(
          givenName: 'GreatGrandNephew',
          surname: 'Root',
          sex: GedcomSex.male,
        );
        doc.addFamily(wife: sisGrandNiece, children: [greatGrandNephew]);

        _expectRelation(doc, bro, sis, 'brother', 'sister');
        _expectRelation(doc, sibNb, bro, 'sibling', 'brother');
        _expectRelation(doc, bro, halfSis, 'half-brother', 'half-sister');

        _expectRelation(doc, sis, nephew, 'aunt', 'nephew');
        _expectRelation(doc, bro, niece, 'uncle', 'niece');
        _expectRelation(doc, sibNb, niece, 'aunt or uncle', 'niece');
        _expectRelation(doc, bro, nibling, 'uncle', 'niece or nephew');
        _expectRelation(doc, halfSis, nephew, 'half-aunt', 'half-nephew');
        _expectRelation(doc, bro, halfChild, 'half-uncle', 'half-niece');

        _expectRelation(doc, sis, grandNiece, 'great-aunt', 'great-niece');
        _expectRelation(
          doc,
          bro,
          greatGrandNephew,
          '2nd great-uncle',
          '2nd great-nephew',
        );
      },
    );

    test('names cousins, removed degrees, and half-cousins', () {
      final doc = GedcomDocument.empty();
      final rootM = doc.addIndividual(
        givenName: 'RootM',
        surname: 'Tree',
        sex: GedcomSex.male,
      );
      final rootF = doc.addIndividual(
        givenName: 'RootF',
        surname: 'Tree',
        sex: GedcomSex.female,
      );
      final rootOther = doc.addIndividual(
        givenName: 'RootOther',
        surname: 'Tree',
        sex: GedcomSex.female,
      );

      final a1 = doc.addIndividual(givenName: 'A1', surname: 'Tree');
      final b1 = doc.addIndividual(givenName: 'B1', surname: 'Tree');
      final h1 = doc.addIndividual(givenName: 'H1', surname: 'Tree');
      doc.addFamily(husband: rootM, wife: rootF, children: [a1, b1]);
      doc.addFamily(husband: rootM, wife: rootOther, children: [h1]);

      List<GedcomIndividual> makeBranch(
        GedcomIndividual head,
        String tag,
        int n,
      ) {
        final out = [head];
        for (var i = 2; i <= n; i++) {
          final child = doc.addIndividual(givenName: '$tag$i', surname: 'Tree');
          doc.addFamily(husband: out.last, children: [child]);
          out.add(child);
        }
        return out;
      }

      final left = makeBranch(a1, 'L', 5); // L1=gen1 .. L5=gen5
      final right = makeBranch(b1, 'R', 5); // R1=gen1 .. R5=gen5
      final halfRight = makeBranch(h1, 'H', 2); // H1=gen1, H2=gen2

      // First, second, third, fourth cousins
      _expectRelation(doc, left[1], right[1], 'first cousin', 'first cousin');
      _expectRelation(doc, left[2], right[2], 'second cousin', 'second cousin');
      _expectRelation(doc, left[3], right[3], 'third cousin', 'third cousin');
      _expectRelation(doc, left[4], right[4], '4th cousin', '4th cousin');

      // Removed degrees (once, twice, 3 times)
      _expectRelation(
        doc,
        left[1],
        right[2],
        'first cousin once removed',
        'first cousin once removed',
      );
      _expectRelation(
        doc,
        left[1],
        right[3],
        'first cousin twice removed',
        'first cousin twice removed',
      );
      _expectRelation(
        doc,
        left[1],
        right[4],
        'first cousin 3 times removed',
        'first cousin 3 times removed',
      );

      // Half cousin
      _expectRelation(
        doc,
        left[1],
        halfRight[1],
        'half first cousin',
        'half first cousin',
      );
    });
  });

  group('step-family, in-laws, and compound relationships', () {
    test('names stepparents, stepchildren, and stepsiblings', () {
      final doc = GedcomDocument.empty();
      final father = doc.addIndividual(
        givenName: 'Dad',
        surname: 'Blend',
        sex: GedcomSex.male,
      );
      final bioMom = doc.addIndividual(
        givenName: 'BioMom',
        surname: 'Blend',
        sex: GedcomSex.female,
      );
      final stepMom = doc.addIndividual(
        givenName: 'StepMom',
        surname: 'New',
        sex: GedcomSex.female,
      );
      final stepDadNb = doc.addIndividual(
        givenName: 'StepPartner',
        surname: 'New',
        sex: GedcomSex.nonBinary,
      );

      final child1 = doc.addIndividual(
        givenName: 'Son1',
        surname: 'Blend',
        sex: GedcomSex.male,
      );
      final child2 = doc.addIndividual(
        givenName: 'Dau2',
        surname: 'New',
        sex: GedcomSex.female,
      );

      doc.addFamily(husband: father, wife: bioMom, children: [child1]);
      doc.addFamily(husband: father, wife: stepMom);
      doc.addFamily(husband: stepDadNb, wife: stepMom, children: [child2]);

      _expectRelation(doc, stepMom, child1, 'stepmother', 'stepson');
      _expectRelation(doc, child2, child1, 'stepsister', 'stepbrother');
      _expectRelation(
        doc,
        stepDadNb,
        child1,
        'spouse of the wife of the father',
        'son of the husband of the wife',
      );
    });

    test('names in-laws and by-marriage relatives', () {
      final doc = GedcomDocument.empty();
      final fil = doc.addIndividual(
        givenName: 'FatherInLaw',
        surname: 'Law',
        sex: GedcomSex.male,
      );
      final mil = doc.addIndividual(
        givenName: 'MotherInLaw',
        surname: 'Law',
        sex: GedcomSex.female,
      );
      final gfil = doc.addIndividual(
        givenName: 'GrandfatherInLaw',
        surname: 'Law',
        sex: GedcomSex.male,
      );
      final sil = doc.addIndividual(
        givenName: 'Spouse',
        surname: 'Law',
        sex: GedcomSex.female,
      );
      final bil = doc.addIndividual(
        givenName: 'BrotherInLaw',
        surname: 'Law',
        sex: GedcomSex.male,
      );
      final uncle = doc.addIndividual(
        givenName: 'Uncle',
        surname: 'Law',
        sex: GedcomSex.male,
      );
      final uncleWife = doc.addIndividual(
        givenName: 'AuntByMarr',
        surname: 'Marr',
        sex: GedcomSex.female,
      );
      final partner = doc.addIndividual(
        givenName: 'Partner',
        surname: 'Self',
        sex: GedcomSex.male,
      );
      final partnerNiece = doc.addIndividual(
        givenName: 'PartnerNiece',
        surname: 'Self',
        sex: GedcomSex.female,
      );
      final partnerSib = doc.addIndividual(
        givenName: 'PartnerSib',
        surname: 'Self',
        sex: GedcomSex.nonBinary,
      );

      doc.addFamily(husband: gfil, children: [fil, uncle]);
      doc.addFamily(husband: uncle, wife: uncleWife);
      doc.addFamily(husband: fil, wife: mil, children: [sil, bil]);
      doc.addFamily(husband: partner, wife: sil);

      final pParent = doc.addIndividual(givenName: 'PParent', surname: 'Self');
      doc.addFamily(husband: pParent, children: [partner, partnerSib]);
      doc.addFamily(wife: partnerSib, children: [partnerNiece]);

      _expectRelation(doc, fil, partner, 'father-in-law', 'son-in-law');
      _expectRelation(doc, mil, partner, 'mother-in-law', 'son-in-law');
      _expectRelation(
        doc,
        gfil,
        partner,
        'grandfather-in-law',
        'grandson-in-law',
      );
      _expectRelation(doc, bil, partner, 'brother-in-law', 'brother-in-law');
      _expectRelation(
        doc,
        uncle,
        partner,
        'uncle by marriage',
        'nephew by marriage',
      );
      _expectRelation(
        doc,
        uncleWife,
        sil,
        'aunt by marriage',
        'niece by marriage',
      );
      _expectRelation(
        doc,
        partnerNiece,
        sil,
        'niece by marriage',
        'aunt by marriage',
      );
    });

    test('falls back cleanly for co-spouses and cousin-in-law paths', () {
      final doc = GedcomDocument.empty();
      final h = doc.addIndividual(
        givenName: 'Henry',
        surname: 'Tudor',
        sex: GedcomSex.male,
      );
      final w1 = doc.addIndividual(
        givenName: 'Anne',
        surname: 'Boleyn',
        sex: GedcomSex.female,
      );
      final w2 = doc.addIndividual(
        givenName: 'Jane',
        surname: 'Seymour',
        sex: GedcomSex.female,
      );
      doc.addFamily(husband: h, wife: w1);
      doc.addFamily(husband: h, wife: w2);
      _expectRelation(
        doc,
        w2,
        w1,
        'wife of the husband',
        'wife of the husband',
      );

      // Cousin's spouse: [child, sibling, parent, spouse]
      final gp = doc.addIndividual(
        givenName: 'GP',
        surname: 'C',
        sex: GedcomSex.male,
      );
      final p1 = doc.addIndividual(
        givenName: 'P1',
        surname: 'C',
        sex: GedcomSex.male,
      );
      final p2 = doc.addIndividual(
        givenName: 'P2',
        surname: 'C',
        sex: GedcomSex.female,
      );
      final c1 = doc.addIndividual(
        givenName: 'C1',
        surname: 'C',
        sex: GedcomSex.male,
      );
      final c2 = doc.addIndividual(
        givenName: 'C2',
        surname: 'C',
        sex: GedcomSex.female,
      );
      final c2H = doc.addIndividual(
        givenName: 'C2H',
        surname: 'C',
        sex: GedcomSex.male,
      );
      doc.addFamily(husband: gp, children: [p1, p2]);
      doc.addFamily(husband: p1, children: [c1]);
      doc.addFamily(wife: p2, children: [c2]);
      doc.addFamily(husband: c2H, wife: c2);
      _expectRelation(
        doc,
        c1,
        c2H,
        'first cousin of the wife',
        'husband of the first cousin',
      );
    });
  });

  group('path validation', () {
    test('throws ArgumentError on malformed or disconnected paths', () {
      final doc = GedcomDocument.empty();
      final p1 = doc.addIndividual(givenName: 'P1', surname: 'V');
      final p2 = doc.addIndividual(givenName: 'P2', surname: 'V');
      final fam = doc.addFamily(husband: p1);

      check(() => GedcomRelationship.fromPath(const []))
          .throws<ArgumentError>();
      check(
        () => GedcomRelationship.fromPath([
          IndividualGraphNode(p1),
          FamilyGraphNode(fam),
        ]),
      ).throws<ArgumentError>();
      check(() => GedcomRelationship.fromPath([FamilyGraphNode(fam)]))
          .throws<ArgumentError>();
      check(
        () => GedcomRelationship.fromPath([
          IndividualGraphNode(p1),
          IndividualGraphNode(p2),
          IndividualGraphNode(p1),
        ]),
      ).throws<ArgumentError>();
      check(
        () => GedcomRelationship.fromPath([
          IndividualGraphNode(p1),
          FamilyGraphNode(fam),
          IndividualGraphNode(p2),
        ]),
      ).throws<ArgumentError>();
    });
  });
}
