import 'package:petitparser_examples/gedcom.dart';
import 'package:test/scaffolding.dart';

import '../utils/checks.dart';

const _sampleGedcom = '''
0 HEAD
1 SOUR TEST_APP
2 NAME Test Genealogy App
2 VERS 1.0
1 GEDC
2 VERS 5.5.1
2 FORM LINEAGE-LINKED
1 CHAR UTF-8
1 SUBM @SUBM1@
0 @SUBM1@ SUBM
1 NAME Jane Researcher
0 @I1@ INDI
1 NAME George Gordon /Byron/
2 NPFX Lord
2 GIVN George Gordon
2 SURN Byron
1 SEX M
1 BIRT
2 DATE 22 JAN 1788
2 PLAC London, England
1 DEAT
2 DATE 19 APR 1824
2 PLAC Missolonghi, Greece
1 OCCU Poet
1 FAMS @F1@
1 _UID custom-uid-1234
0 @I2@ INDI
1 NAME Anne Isabella /Milbanke/
1 SEX F
1 BIRT
2 DATE 17 MAY 1792
1 DEAT
2 DATE 16 MAY 1860
1 FAMS @F1@
0 @I3@ INDI
1 NAME Augusta Ada /Byron/
1 SEX F
1 BIRT
2 DATE 10 DEC 1815
2 PLAC London, England
1 DEAT
2 DATE 27 NOV 1852
2 PLAC Marylebone, London
1 FAMC @F1@
1 FAMS @F2@
1 NOTE First line of bio
2 CONC  continues seamlessly.
2 CONT Second paragraph.
1 SOUR @S1@
0 @I4@ INDI
1 NAME William /King/
1 SEX M
1 FAMS @F2@
0 @I5@ INDI
1 NAME Byron /King-Noel/
1 SEX M
1 BIRT
2 DATE 12 MAY 1836
1 FAMC @F2@
0 @I6@ INDI
1 NAME Anne /Blunt/
1 SEX F
1 BIRT
2 DATE 22 SEP 1837
1 FAMC @F2@
0 @F1@ FAM
1 HUSB @I1@
1 WIFE @I2@
1 CHIL @I3@
1 MARR
2 DATE 2 JAN 1815
2 PLAC Seaham, Durham, England
0 @F2@ FAM
1 HUSB @I4@
1 WIFE @I3@
1 CHIL @I5@
1 CHIL @I6@
1 MARR
2 DATE 8 JUL 1835
0 @S1@ SOUR
1 TITL Sketch of the Analytical Engine
1 AUTH Augusta Ada Lovelace
1 PUBL Scientific Memoirs, 1843
1 REPO @R1@
0 @R1@ REPO
1 NAME British Library
0 @N1@ NOTE Shared research note
1 CONT with second line.
0 @M1@ OBJE
1 FILE portrait.jpg
2 FORM jpg
2 TITL Ada Lovelace Portrait
0 TRLR
''';

void main() {
  group('GedcomRecord lossless tree and CONT/CONC', () {
    test('reassembles CONT and CONC text and preserves custom tags', () {
      final doc = parseGedcom(_sampleGedcom);
      final ada = doc.individualById('I3')!;
      check(ada.note)
          .equals('First line of bio continues seamlessly.\nSecond paragraph.');

      final byron = doc.individualById('@I1@')!;
      check(byron.record.childText('_UID')).equals('custom-uid-1234');
      check(doc.toGedcom()).contains('1 _UID custom-uid-1234');
    });

    test('splits multiline and long text into CONT and CONC records', () {
      final rec = GedcomRecord(tag: 'NOTE');
      final longParagraph = List.filled(30, 'genealogy').join(' ');
      rec.text = '$longParagraph\nSecond line\n\nFourth line';

      check(rec.childrenWithTag('CONC').isNotEmpty).isTrue;
      check(rec.childrenWithTag('CONT').length).equals(3);
      check(rec.text).equals('$longParagraph\nSecond line\n\nFourth line');

      // Round-trip through parser matches exact text.
      final reparsed = parseGedcom('0 @N1@ NOTE\n${rec.toGedcom(level: 1)}');
      check(reparsed.records.single.firstChild('NOTE')?.text).equals(rec.text);
    });

    test(
      'tracks source offsets on records and excludes them from equality',
      () {
        final doc = parseGedcom(_sampleGedcom);
        final ada = doc.individualById('I3')!;
        check(ada.start).isNotNull();
        check(ada.stop).isNotNull();
        check(ada.stop!).isGreaterThan(ada.start!);

        final cloned = ada.record.clone();
        check(cloned.start).isNull;
        check(cloned).equals(ada.record);
        check(cloned.hashCode).equals(ada.record.hashCode);

        // Offset lookup finds both top-level and deepest nested record.
        final birthDate = ada.birth!.record.firstChild('DATE')!;
        final offset = birthDate.start! + 3;
        check(doc.topLevelRecordAtOffset(offset)?.xref).equals('I3');
        check(doc.recordAtOffset(offset)?.tag).equals('DATE');
      },
    );
  });

  group('typed domain model and queries', () {
    test(
      'reads header, individuals, families, sources, notes, repos, media',
      () {
        final doc = parseGedcom(_sampleGedcom);
        check(doc.header?.gedcomVersion).equals('5.5.1');
        check(doc.header?.charset).equals('UTF-8');
        check(doc.header?.sourceName).equals('Test Genealogy App');
        check(doc.submitters.single.name).equals('Jane Researcher');

        check(doc.individuals).length.equals(6);
        check(doc.families).length.equals(2);
        check(doc.sources).length.equals(1);
        check(doc.repositories).length.equals(1);
        check(doc.notes).length.equals(1);
        check(doc.media).length.equals(1);

        final ada = doc.individualById('I3')!;
        check(ada.displayName).equals('Augusta Ada Byron');
        check(ada.sex).equals(GedcomSex.female);
        check(ada.birthYear).equals(1815);
        check(ada.deathYear).equals(1852);
        check(ada.lifespan).equals('1815–1852');
        check(ada.birth?.place).equals('London, England');
        check(ada.sourceIds).deepEquals(['S1']);

        final source = doc.sourceById('S1')!;
        check(source.title).equals('Sketch of the Analytical Engine');
        check(source.repositoryId).equals('R1');

        final note = doc.noteById('N1')!;
        check(note.text).equals('Shared research note\nwith second line.');

        final media = doc.media.single;
        check(media.file).equals('portrait.jpg');
        check(media.format).equals('jpg');
        check(media.title).equals('Ada Lovelace Portrait');
      },
    );

    test(
      'computes parents, spouses, children, siblings, ancestors, descendants',
      () {
        final doc = parseGedcom(_sampleGedcom);
        final ada = doc.individualById('I3')!;
        final byron = doc.individualById('I1')!;
        final anne = doc.individualById('I6')!;

        check(doc.parentsOf(ada).map((p) => p.id).toList())
            .deepEquals(['I1', 'I2']);
        check(doc.spousesOf(ada).map((p) => p.id).toList()).deepEquals(['I4']);
        check(doc.childrenOf(ada).map((p) => p.id).toList())
            .deepEquals(['I5', 'I6']);
        check(doc.siblingsOf(anne).map((p) => p.id).toList())
            .deepEquals(['I5']);
        check(doc.ancestorsOf(anne).map((p) => p.id).toList())
            .deepEquals(['I4', 'I3', 'I1', 'I2']);
        check(doc.descendantsOf(byron).map((p) => p.id).toList())
            .deepEquals(['I3', 'I5', 'I6']);
      },
    );
  });

  group('editing and round-trip serialization', () {
    test('builds, mutates, and round-trips a family tree cleanly', () {
      final doc = GedcomDocument.empty();
      final ada = doc.addIndividual(
        givenName: 'Ada',
        surname: 'Lovelace',
        sex: GedcomSex.female,
        birthDate: '10 DEC 1815',
        birthPlace: 'London',
      );
      final parent1 = doc.addParentTo(
        ada,
        givenName: 'George',
        surname: 'Byron',
        sex: GedcomSex.male,
      );
      final parent2 = doc.addParentTo(
        ada,
        givenName: 'Anne',
        surname: 'Milbanke',
        sex: GedcomSex.female,
      );
      final spouse = doc.addSpouseTo(
        ada,
        givenName: 'William',
        surname: 'King',
        marriageDate: '8 JUL 1835',
      );
      final child = doc.addChildTo(
        ada,
        givenName: 'Byron',
        surname: 'King-Noel',
      );

      // Both parents share the same FAMC family.
      check(doc.familiesAsChildOf(ada)).length.equals(1);
      check(doc.parentsOf(ada).map((p) => p.id).toList())
          .deepEquals([parent1.id, parent2.id]);
      check(doc.spousesOf(ada).single.id).equals(spouse.id);
      check(doc.childrenOf(ada).single.id).equals(child.id);

      // TRLR stays last.
      check(doc.records.last.tag).equals('TRLR');

      // Round-trip serialize -> parse produces equal document.
      final serialized = doc.toGedcom();
      final reparsed = parseGedcom(serialized);
      check(reparsed).equals(doc);
      check(reparsed.validate()).isEmpty;
    });

    test('removes individuals and families while cleaning up pointers', () {
      final doc = parseGedcom(_sampleGedcom);
      check(doc.removeIndividual('I6')).isTrue;
      check(doc.individualById('I6')).isNull;
      check(doc.familyById('F2')!.childIds).deepEquals(['I5']);

      check(doc.removeFamily('F2')).isTrue;
      check(doc.familyById('F2')).isNull;
      check(doc.individualById('I3')!.familyAsSpouseIds).isEmpty;
      check(doc.individualById('I5')!.familyAsChildIds).isEmpty;
    });
  });

  group('validation and diagnostics', () {
    test(
      'resolves relationships even when FAMC/FAMS back-links are omitted',
      () {
        const noBacklinks = '''
0 HEAD
0 @I1@ INDI
1 NAME Parent /One/
0 @I2@ INDI
1 NAME Parent /Two/
0 @I3@ INDI
1 NAME Child /One/
0 @I4@ INDI
1 NAME Child /Two/
0 @F1@ FAM
1 HUSB @I1@
1 WIFE @I2@
1 CHIL @I3@
1 CHIL @I4@
0 TRLR
''';
        final doc = parseGedcom(noBacklinks);
        final p1 = doc.individualById('I1')!;
        final c1 = doc.individualById('I3')!;
        check(doc.parentsOf(c1).map((p) => p.id).toList())
            .deepEquals(['I1', 'I2']);
        check(doc.spousesOf(p1).map((p) => p.id).toList()).deepEquals(['I2']);
        check(doc.childrenOf(p1).map((p) => p.id).toList())
            .deepEquals(['I3', 'I4']);
        check(doc.siblingsOf(c1).map((p) => p.id).toList()).deepEquals(['I4']);
      },
    );

    test('accepts GEDCOM 7.0 @VOID@ pointer without dangling warning', () {
      const ged7 = '''
0 HEAD
1 GEDC
2 VERS 7.0
0 @I1@ INDI
1 NAME Jane /Doe/
0 @F1@ FAM
1 HUSB @VOID@
1 WIFE @I1@
0 TRLR
''';
      final doc = parseGedcom(ged7);
      check(doc.validate()).isEmpty;
    });

    test('handles orphan non-zero level line gracefully with warning', () {
      final doc = parseGedcom('1 NAME Orphan Line');
      check(doc.records).length.equals(1);
      check(doc.diagnostics).length.equals(1);
    });

    test('supports resolving external @N1@ note references and adding sources/notes', () {
      final doc = parseGedcom(_sampleGedcom);
      final ada = doc.individualById('I3')!;
      ada.record.children.add(GedcomRecord(tag: 'NOTE', pointer: 'N1'));
      final allNotes = doc.notesOf(ada);
      check(allNotes).length.equals(2);
      check(allNotes.last).equals('Shared research note\nwith second line.');

      final src = doc.addSource(title: 'Census 1841', author: 'UK Gov');
      check(doc.sourceById(src.id)?.title).equals('Census 1841');
      final note = doc.addNote(text: 'Line 1\nLine 2');
      check(doc.noteById(note.id)?.text).equals('Line 1\nLine 2');
    });

    test('validates clean document with zero diagnostics', () {
      final doc = parseGedcom(_sampleGedcom);
      check(doc.validate()).isEmpty;
    });

    test(
      'reports level jumps, dangling pointers, duplicate xrefs, and cycles',
      () {
        const broken = '''
0 @I1@ INDI
2 NAME Skipped Level
1 FAMS @F99@
0 @I1@ INDI
1 NAME Duplicate ID
0 @I2@ INDI
1 NAME Child/Parent Cycle
0 @F1@ FAM
1 HUSB @I1@
1 CHIL @I2@
0 @F2@ FAM
1 HUSB @I2@
1 CHIL @I1@
''';
        final doc = parseGedcom(broken);
        final messages = doc.validate().map((d) => d.message).toList();
        check(messages.any((m) => m.contains('level jump'))).isTrue;
        check(messages.any((m) => m.contains('HEAD'))).isTrue;
        check(messages.any((m) => m.contains('TRLR'))).isTrue;
        check(messages.any((m) => m.contains('Duplicate'))).isTrue;
        check(messages.any((m) => m.contains('@F99@'))).isTrue;
        check(messages.any((m) => m.contains('cycle'))).isTrue;
      },
    );

    test('nests level jumps and orphan roots by actual line level', () {
      const jumped = '''
0 @I1@ INDI
3 WEIRD Foo
2 SUB Bar
1 SEX M
''';
      final doc = parseGedcom(jumped);
      final indi = doc.records.single;
      check(indi.children.map((c) => c.tag).toList())
          .deepEquals(['WEIRD', 'SUB', 'SEX']);
      check(doc.diagnostics).length.equals(2);

      const orphans = '''
1 NAME Orphan
2 GIVN Foo
1 SEX M
''';
      final orphanDoc = parseGedcom(orphans);
      check(orphanDoc.records.map((r) => r.tag).toList())
          .deepEquals(['NAME', 'SEX']);
      check(orphanDoc.records.first.children.single.tag).equals('GIVN');
      check(orphanDoc.diagnostics).length.equals(2);
    });

    test('validates empty document, wrong pointer target types, inconsistent FAMC/FAMS, and self-loop cycles', () {
      final emptyDoc = GedcomDocument();
      check(emptyDoc.validate().single.message).contains('empty');

      const mismatched = '''
0 HEAD
0 @I1@ INDI
1 NAME Self /Loop/
1 FAMC @F2@
1 FAMS @I1@
0 @F1@ FAM
1 HUSB @I1@
1 WIFE @F2@
1 CHIL @I1@
0 @F2@ FAM
0 TRLR
''';
      final doc = parseGedcom(mismatched);
      final messages = doc.validate().map((d) => d.message).toList();
      check(messages.any((m) => m.contains('targets INDI instead of FAM')))
          .isTrue;
      check(messages.any((m) => m.contains('targets FAM instead of INDI')))
          .isTrue;
      check(messages.any((m) => m.contains('does not list @I1@ as CHIL')))
          .isTrue;
      check(messages.any((m) => m.contains('cycle'))).isTrue;

      const asymmetricSpouse = '''
0 HEAD
0 @I1@ INDI
1 FAMS @F1@
0 @F1@ FAM
0 TRLR
''';
      final asymMsgs = parseGedcom(asymmetricSpouse)
          .validate()
          .map((d) => d.message);
      check(asymMsgs.any((m) => m.contains('does not list @I1@ as HUSB/WIFE')))
          .isTrue;
    });
  });

  group('comprehensive record, model, and document API coverage', () {
    test('handles case-insensitive CONT/CONC, CR newlines, null text, and surrogate-safe wrapping', () {
      final doc = parseGedcom('0 @N1@ NOTE Start\n1 conc  more\n1 cont Next');
      check(doc.noteById('N1')!.text).equals('Start more\nNext');

      final rec = GedcomRecord(tag: 'NOTE');
      rec.text = '\rSecond\r\nThird';
      check(rec.value).isNull;
      check(rec.text).equals('\nSecond\nThird');

      // Surrogate pair right at index 199..200 should not be split.
      final emojiLine = '${'a' * 199}🎉${'b' * 30}';
      rec.text = emojiLine;
      check(rec.text).equals(emojiLine);
      for (final chunk in [rec.value!, ...rec.children.map((c) => c.value!)]) {
        // Every chunk must be well-formed UTF-16 (no unpaired surrogates).
        for (var i = 0; i < chunk.length; i++) {
          final cu = chunk.codeUnitAt(i);
          if (cu >= 0xD800 && cu <= 0xDBFF) {
            check(i + 1 < chunk.length).isTrue;
          }
        }
      }

      rec.text = null;
      check(rec.value).isNull;
      rec.setChildPointer('FAMC', null);
      check(rec.toString()).equals('0 NOTE');

      const d1 = GedcomDiagnostic(
        severity: GedcomDiagnosticSeverity.warning,
        message: 'msg',
      );
      const d2 = GedcomDiagnostic(
        severity: GedcomDiagnosticSeverity.warning,
        message: 'msg',
      );
      const d3 = GedcomDiagnostic(
        severity: GedcomDiagnosticSeverity.error,
        message: 'msg',
      );
      const d4 = GedcomDiagnostic(
        severity: GedcomDiagnosticSeverity.warning,
        message: 'other',
      );
      check(d1).equals(d2);
      check(d1 == d3).isFalse;
      check(d1 == d4).isFalse;
      check(d1.hashCode).equals(d2.hashCode);
      check(d1.toString()).equals('warning: msg');
    });

    test('covers remaining pointer lists, sub-tag updates, and document helper branches', () {
      final doc = GedcomDocument(
        records: [
          GedcomRecord(tag: 'HEAD'),
          GedcomRecord(tag: 'SOUR', xref: 'S1'),
          GedcomRecord(tag: 'OBJE', xref: 'M1'),
        ],
      );
      final docWithoutTrailer = doc;
      final person = docWithoutTrailer.addIndividual(
        surname: 'Lovelace',
        birthPlace: 'London',
        deathPlace: 'Marylebone',
      );
      check(person.name?.surname).equals('Lovelace');
      check(person.birth?.place).equals('London');
      check(person.death?.place).equals('Marylebone');
      check(docWithoutTrailer.records.last.tag).equals('INDI');

      // Existing GIVN/SURN/NSFX sub-tags are kept in sync by setName.
      final nameRec = person.record.ensureChild('NAME');
      nameRec.setChildText('GIVN', 'Old');
      nameRec.setChildText('SURN', 'Lovelace');
      nameRec.setChildText('NSFX', 'Jr.');
      person.setName(given: 'Ada', surname: 'King', suffix: 'Countess');
      check(nameRec.childText('GIVN')).equals('Ada');
      check(nameRec.childText('SURN')).equals('King');
      check(nameRec.childText('NSFX')).equals('Countess');

      person.record.children.add(GedcomRecord(tag: 'OBJE', pointer: 'M1'));
      check(person.mediaIds).deepEquals(['M1']);

      person.birth!.record.children.add(
        GedcomRecord(tag: 'SOUR', pointer: 'S1'),
      );
      check(person.birth!.sourceIds).deepEquals(['S1']);

      final fam = docWithoutTrailer.addFamily(
        husband: person,
        marriagePlace: 'Seaham',
      );
      fam.record.children.add(GedcomRecord(tag: 'SOUR', pointer: 'S1'));
      check(fam.marriage?.place).equals('Seaham');
      check(fam.sourceIds).deepEquals(['S1']);

      // linkSpouses on existing family updating marriagePlace only.
      final spouse = docWithoutTrailer.addIndividual(givenName: 'William');
      final linked = docWithoutTrailer.addFamily(husband: spouse, wife: person);
      docWithoutTrailer.linkSpouses(
        person,
        spouse,
        marriagePlace: 'Ockham Park',
      );
      check(linked.marriage?.place).equals('Ockham Park');

      // addParentTo branches: unnamed child defaulting to 'Parent',
      // filling open husband slot (wifeId set), and filling open wife slot (husbandId set).
      final orphan = docWithoutTrailer.addIndividual();
      final mother = docWithoutTrailer.addParentTo(
        orphan,
        sex: GedcomSex.female,
      );
      check(mother.name?.surname).equals('Parent');
      final father = docWithoutTrailer.addParentTo(
        orphan,
        givenName: 'Dad',
        sex: GedcomSex.male,
      );
      final orphanFam = docWithoutTrailer.familiesAsChildOf(orphan).single;
      check(orphanFam.husbandId).equals(father.id);
      check(orphanFam.wifeId).equals(mother.id);

      final childWithFather = docWithoutTrailer.addIndividual(
        givenName: 'Son',
        surname: 'Doe',
      );
      docWithoutTrailer.addParentTo(childWithFather, sex: GedcomSex.male);
      final secondParent = docWithoutTrailer.addParentTo(
        childWithFather,
        givenName: 'Second',
        sex: GedcomSex.unknown,
      );
      final sonFam = docWithoutTrailer
          .familiesAsChildOf(childWithFather)
          .single;
      check(sonFam.wifeId).equals(secondParent.id);
    });

    test('preserves NPFX/SPFX without duplicating prefix on repeated setName', () {
      final doc = parseGedcom('''
0 HEAD
0 @I1@ INDI
1 NAME George Gordon /Byron/
2 NPFX Lord
0 @I2@ INDI
1 NAME Johannes /van der Waals/
2 SPFX van der
0 TRLR
''');
      final byron = doc.individualById('I1')!;
      check(byron.name?.prefix).equals('Lord');
      check(byron.name?.given).equals('George Gordon');
      check(byron.displayName).equals('Lord George Gordon Byron');

      // Repeated setName with prefix stays idempotent (never "Lord Lord").
      byron.setName(
        prefix: byron.name?.prefix,
        given: byron.name?.given,
        surname: byron.name?.surname,
      );
      check(byron.name?.prefix).equals('Lord');
      check(byron.name?.given).equals('George Gordon');
      check(byron.displayName).equals('Lord George Gordon Byron');

      // Calling setName on simple record does not inject unsolicited GIVN/SURN.
      final simple = doc.addIndividual(givenName: 'Ada', surname: 'Lovelace');
      check(simple.record.firstChild('NAME')?.firstChild('GIVN')).isNull;
      check(simple.record.firstChild('NAME')?.firstChild('SURN')).isNull;

      final waals = doc.individualById('I2')!;
      check(waals.name?.surnamePrefix).equals('van der');
      check(waals.name?.surname).equals('Waals');
      check(waals.displayName).equals('Johannes van der Waals');
    });

    test('covers GedcomEvent, GedcomIndividual, GedcomFamily, Source, Note, Repo, Media, Submitter, Header', () {
      final doc = parseGedcom(_sampleGedcom);
      final header = doc.header!;
      check(header.gedcomForm).equals('LINEAGE-LINKED');
      check(header.sourceSystem).equals('TEST_APP');
      check(header.sourceVersion).equals('1.0');
      check(header.submitterId).equals('SUBM1');
      check(header.date).isNull;
      check(header.language).isNull;
      check(header.fileName).isNull;
      check(header.start).isNotNull();
      check(header.stop).isNotNull();
      check(header.toString()).contains('5.5.1');
      check(header).equals(GedcomHeader(header.record));
      check(header.hashCode).equals(header.record.hashCode);

      final subm = doc.submitters.single;
      check(subm.id).equals('SUBM1');
      subm.name = 'Updated Researcher';
      check(subm.name).equals('Updated Researcher');
      check(subm.address).isNull;
      check(subm.language).isNull;
      check(subm.start).isNotNull();
      check(subm.stop).isNotNull();
      check(subm.toString()).equals('Updated Researcher');
      check(subm).equals(GedcomSubmitter(subm.record));
      check(subm.hashCode).equals(subm.record.hashCode);

      final ada = doc.individualById('I3')!;
      check(ada.names).length.equals(1);
      check(ada.burial).isNull;
      check(ada.christening).isNull;
      check(ada.occupation).isNull;
      ada.occupation = 'Mathematician';
      check(ada.occupation).equals('Mathematician');
      check(ada.events.map((e) => e.tag).toList())
          .deepEquals(['BIRT', 'DEAT', 'OCCU']);
      check(ada.noteIds).isEmpty;
      check(ada.mediaIds).isEmpty;
      check(ada.toString()).equals('Augusta Ada Byron (1815–1852)');
      check(ada).equals(GedcomIndividual(ada.record));
      check(ada.hashCode).equals(ada.record.hashCode);

      // Update & clear note on individual.
      ada.note = 'Updated bio';
      check(ada.note).equals('Updated bio');
      ada.note = '';
      check(ada.note).isNull;

      // Custom event properties & removal.
      final customEv = ada.addEvent(
        'EVEN',
        type: 'Publication',
        value: 'Note G',
        date: '1843',
        place: 'London',
        note: 'Bernoulli numbers',
      );
      customEv
        ..cause = 'Commission'
        ..age = '27y'
        ..date = GedcomDate.parse('OCT 1843');
      check(customEv.label).equals('Publication');
      check(customEv.value).equals('Note G');
      check(customEv.cause).equals('Commission');
      check(customEv.age).equals('27y');
      check(customEv.note).equals('Bernoulli numbers');
      check(customEv.sourceIds).isEmpty;
      check(customEv.start).isNull;
      check(customEv.stop).isNull;
      check(customEv.toString()).contains('Publication');
      check(customEv).equals(GedcomEvent(customEv.record));
      check(customEv.hashCode).equals(customEv.record.hashCode);
      check(ada.removeEvent(customEv)).isTrue;

      // Extended GEDCOM event & attribute tags (NATU, CAST, DSCR, IDNO, NCHI, NMR, SSN).
      check(gedcomIndividualEventTags).contains('NATU');
      check(gedcomIndividualEventTags).contains('SSN');
      check(gedcomFamilyEventTags).contains('MARR');
      final natu = ada.addEvent('NATU', date: '1845', place: 'London, England');
      check(natu.label).equals('Naturalization');
      check(ada.events.any((e) => e.tag == 'NATU')).isTrue;
      check(ada.removeEvent(natu)).isTrue;

      // Sex parsing & lifespan variants (BC, birth-only, death-only, deceased, unnamed).
      check(GedcomSex.parse('X')).equals(GedcomSex.nonBinary);
      final caesar = doc.addIndividual(
        givenName: 'Julius',
        surname: 'Caesar',
        sex: GedcomSex.male,
        birthDate: '12 JUL 100 BC',
        deathDate: '15 MAR 44 BC',
        occupation: 'Statesman',
        note: 'Rome',
      );
      check(caesar.lifespan).equals('100 BC–44 BC');
      final birthOnly = doc.addIndividual(birthDate: '1990');
      check(birthOnly.displayName).equals('@${birthOnly.id}@');
      check(birthOnly.lifespan).equals('b. 1990');
      final deathOnly = doc.addIndividual(deathDate: '1950');
      check(deathOnly.lifespan).equals('d. 1950');
      final deceased = doc.addIndividual();
      deceased.ensureEvent('DEAT').value = 'Y';
      check(deceased.lifespan).equals('deceased');
      check(GedcomIndividual(GedcomRecord(tag: 'INDI')).displayName)
          .equals('Unknown');

      // Family properties & events.
      final f1 = doc.familyById('F1')!;
      check(f1.marriage?.dateRaw).equals('2 JAN 1815');
      check(f1.divorce).isNull;
      check(f1.engagement).isNull;
      check(f1.events).length.equals(1);
      final div = f1.addEvent(
        'DIV',
        type: 'Separation',
        date: '1816',
        place: 'London',
        note: 'Formal separation',
      );
      check(div.label).equals('Divorce');
      f1.note = 'Family note';
      check(f1.note).equals('Family note');
      f1.note = 'Updated family note';
      check(f1.note).equals('Updated family note');
      f1.note = null;
      check(f1.note).isNull;
      check(f1.sourceIds).isEmpty;
      check(f1.start).isNotNull();
      check(f1.stop).isNotNull();
      check(f1.toString()).equals('Family @F1@');
      check(f1).equals(GedcomFamily(f1.record));
      check(f1.hashCode).equals(f1.record.hashCode);

      // Source, Note, Repository, Media views.
      final src = doc.sourceById('S1')!;
      src
        ..abbreviation = 'Sketch'
        ..text = 'Full transcription'
        ..repositoryId = 'R1';
      check(src.author).equals('Augusta Ada Lovelace');
      check(src.publication).equals('Scientific Memoirs, 1843');
      check(src.abbreviation).equals('Sketch');
      check(src.text).equals('Full transcription');
      check(src.start).isNotNull();
      check(src.stop).isNotNull();
      check(src.toString()).equals('Sketch of the Analytical Engine');
      check(src).equals(GedcomSource(src.record));
      check(src.hashCode).equals(src.record.hashCode);

      final note = doc.noteById('N1')!;
      note.text = 'Revised note';
      check(note.start).isNotNull();
      check(note.stop).isNotNull();
      check(note.toString()).equals('Revised note');
      check(note).equals(GedcomNote(note.record));
      check(note.hashCode).equals(note.record.hashCode);

      final repo = doc.repositories.single;
      check(doc.repositoryById('R1')).equals(repo);
      check(doc.repositoryById('@R1@')).equals(repo);
      check(doc.repositoryById('MISSING')).isNull;
      check(repo.id).equals('R1');
      repo
        ..name = 'British Library, London'
        ..address = '96 Euston Rd';
      check(repo.name).equals('British Library, London');
      check(repo.address).equals('96 Euston Rd');
      check(repo.start).isNotNull();
      check(repo.stop).isNotNull();
      check(repo.toString()).equals('British Library, London');
      check(repo).equals(GedcomRepository(repo.record));
      check(repo.hashCode).equals(repo.record.hashCode);

      final media = doc.media.single;
      check(doc.mediaById('M1')).equals(media);
      check(doc.mediaById('@M1@')).equals(media);
      check(doc.mediaById('MISSING')).isNull;
      check(media.id).equals('M1');
      media.file = 'ada.png';
      check(media.file).equals('ada.png');
      check(media.start).isNotNull();
      check(media.stop).isNotNull();
      check(media.toString()).equals('Ada Lovelace Portrait');
      check(media).equals(GedcomMedia(media.record));
      check(media.hashCode).equals(media.record.hashCode);

      final submitter = doc.submitters.single;
      check(doc.submitterById(submitter.id)).equals(submitter);
      check(doc.submitterById('MISSING')).isNull;

      // Diagnostics list is unmodifiable.
      check(
        () => doc.diagnostics.add(
          const GedcomDiagnostic(
            severity: GedcomDiagnosticSeverity.warning,
            message: 'test',
          ),
        ),
      ).throws<UnsupportedError>();

      // Document linkSpouses reuse, family removeEvent, addChildTo creating family, maxGenerations, toString/hashCode.
      final existingFam = doc.linkSpouses(
        doc.individualById('I1')!,
        doc.individualById('I2')!,
        marriageDate: '2 JAN 1815',
        marriagePlace: 'Seaham',
      );
      check(existingFam.id).equals('F1');
      final famEvent = existingFam.marriage!;
      check(existingFam.removeEvent(famEvent)).isTrue;
      check(existingFam.removeEvent(famEvent)).isFalse;
      check(doc.ancestorsOf(doc.individualById('I6')!, maxGenerations: 1))
          .length
          .equals(2);
      final singleParent = doc.addIndividual(
        givenName: 'Solo',
        surname: 'Parent',
        sex: GedcomSex.female,
      );
      doc.addChildTo(singleParent);
      check(doc.childrenOf(singleParent)).length.equals(1);
      check(doc.toString()).contains('GedcomDocument(');
      check(doc.hashCode).equals(parseGedcom(doc.toGedcom()).hashCode);
    });
  });
}
