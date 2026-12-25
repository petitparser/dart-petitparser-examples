import 'package:collection/collection.dart';
import 'package:more/graph.dart';

import 'line.dart';
import 'model.dart';
import 'record.dart';

/// A parsed, editable GEDCOM document containing lossless [records], typed
/// genealogy views, relationship queries, mutation helpers, and diagnostics.
final class GedcomDocument {
  /// Creates a [GedcomDocument] from top-level [records] and optional
  /// parse-time [diagnostics].
  new({List<GedcomRecord>? records, List<GedcomDiagnostic>? diagnostics})
    : records = records != null ? List<GedcomRecord>.of(records) : [],
      diagnostics = diagnostics != null
          ? List<GedcomDiagnostic>.unmodifiable(diagnostics)
          : const [];

  /// Creates a minimal valid GEDCOM 5.5.1 document containing `HEAD` and
  /// `TRLR` records.
  factory empty({
    String sourceSystem = 'PETITPARSER_GEDCOM',
    String sourceName = 'PetitParser GEDCOM Editor',
    String charset = 'UTF-8',
  }) => GedcomDocument(
    records: [
      GedcomRecord(
        tag: 'HEAD',
        children: [
          GedcomRecord(
            tag: 'SOUR',
            value: sourceSystem,
            children: [GedcomRecord(tag: 'NAME', value: sourceName)],
          ),
          GedcomRecord(
            tag: 'GEDC',
            children: [
              GedcomRecord(tag: 'VERS', value: '5.5.1'),
              GedcomRecord(tag: 'FORM', value: 'LINEAGE-LINKED'),
            ],
          ),
          GedcomRecord(tag: 'CHAR', value: charset),
        ],
      ),
      GedcomRecord(tag: 'TRLR'),
    ],
  );

  /// Assembles a [GedcomDocument] from flat parsed [GedcomLine]s.
  factory fromLines(List<GedcomLine> lines) {
    final parseDiagnostics = <GedcomDiagnostic>[];
    final roots = GedcomRecord.fromLines(lines, diagnostics: parseDiagnostics);
    return GedcomDocument(records: roots, diagnostics: parseDiagnostics);
  }

  /// All top-level (level 0) records in document order.
  final List<GedcomRecord> records;

  /// Non-fatal structural diagnostics collected during parsing.
  final List<GedcomDiagnostic> diagnostics;

  /// The file header (`0 HEAD`), if present.
  GedcomHeader? get header {
    for (final record in records) {
      if (record.tag.toUpperCase() == 'HEAD') return GedcomHeader(record);
    }
    return null;
  }

  /// All individuals (`0 @I...@ INDI`) in document order.
  List<GedcomIndividual> get individuals => [
    for (final record in records)
      if (record.tag.toUpperCase() == 'INDI') GedcomIndividual(record),
  ];

  /// All families (`0 @F...@ FAM`) in document order.
  List<GedcomFamily> get families => [
    for (final record in records)
      if (record.tag.toUpperCase() == 'FAM') GedcomFamily(record),
  ];

  /// All sources (`0 @S...@ SOUR`) in document order.
  List<GedcomSource> get sources => [
    for (final record in records)
      if (record.tag.toUpperCase() == 'SOUR') GedcomSource(record),
  ];

  /// All top-level note records (`0 @N...@ NOTE`) in document order.
  List<GedcomNote> get notes => [
    for (final record in records)
      if (record.tag.toUpperCase() == 'NOTE') GedcomNote(record),
  ];

  /// All repositories (`0 @R...@ REPO`) in document order.
  List<GedcomRepository> get repositories => [
    for (final record in records)
      if (record.tag.toUpperCase() == 'REPO') GedcomRepository(record),
  ];

  /// All top-level media objects (`0 @M...@ OBJE`) in document order.
  List<GedcomMedia> get media => [
    for (final record in records)
      if (record.tag.toUpperCase() == 'OBJE') GedcomMedia(record),
  ];

  /// All submitters (`0 @SUBM...@ SUBM`) in document order.
  List<GedcomSubmitter> get submitters => [
    for (final record in records)
      if (record.tag.toUpperCase() == 'SUBM') GedcomSubmitter(record),
  ];

  /// Finds a top-level [GedcomRecord] by cross-reference [xref] (accepting
  /// either `'I1'` or `'@I1@'`).
  GedcomRecord? recordByXref(String xref) {
    final normalized = GedcomLine.normalizeXref(xref);
    for (final record in records) {
      if (record.xref == normalized) return record;
    }
    return null;
  }

  /// Finds an individual by [id] (accepting `'I1'` or `'@I1@'`).
  GedcomIndividual? individualById(String id) {
    final record = recordByXref(id);
    if (record != null && record.tag.toUpperCase() == 'INDI') {
      return GedcomIndividual(record);
    }
    return null;
  }

  /// Finds a family by [id] (accepting `'F1'` or `'@F1@'`).
  GedcomFamily? familyById(String id) {
    final record = recordByXref(id);
    if (record != null && record.tag.toUpperCase() == 'FAM') {
      return GedcomFamily(record);
    }
    return null;
  }

  /// Finds a source by [id] (accepting `'S1'` or `'@S1@'`).
  GedcomSource? sourceById(String id) {
    final record = recordByXref(id);
    if (record != null && record.tag.toUpperCase() == 'SOUR') {
      return GedcomSource(record);
    }
    return null;
  }

  /// Finds a top-level note by [id] (accepting `'N1'` or `'@N1@'`).
  GedcomNote? noteById(String id) {
    final record = recordByXref(id);
    if (record != null && record.tag.toUpperCase() == 'NOTE') {
      return GedcomNote(record);
    }
    return null;
  }

  /// Finds a repository by [id] (accepting `'R1'` or `'@R1@'`).
  GedcomRepository? repositoryById(String id) {
    final record = recordByXref(id);
    if (record != null && record.tag.toUpperCase() == 'REPO') {
      return GedcomRepository(record);
    }
    return null;
  }

  /// Finds a top-level media object by [id] (accepting `'M1'` or `'@M1@'`).
  GedcomMedia? mediaById(String id) {
    final record = recordByXref(id);
    if (record != null && record.tag.toUpperCase() == 'OBJE') {
      return GedcomMedia(record);
    }
    return null;
  }

  /// Finds a submitter by [id] (accepting `'SUBM1'` or `'@SUBM1@'`).
  GedcomSubmitter? submitterById(String id) {
    final record = recordByXref(id);
    if (record != null && record.tag.toUpperCase() == 'SUBM') {
      return GedcomSubmitter(record);
    }
    return null;
  }

  /// Resolves the text of a `NOTE` record, following an `@N...@` pointer if
  /// needed.
  String? resolveNoteText(GedcomRecord noteRecord) {
    if (noteRecord.pointer case final pointer?) {
      return noteById(pointer)?.text;
    }
    return noteRecord.text;
  }

  /// Returns all resolved note strings (both inline and referenced) attached to
  /// [individual].
  List<String> notesOf(GedcomIndividual individual) {
    final result = <String>[];
    for (final child in individual.record.childrenWithTag('NOTE')) {
      final resolved = resolveNoteText(child);
      if (resolved != null && resolved.isNotEmpty) result.add(resolved);
    }
    return result;
  }

  /// Returns all families where [individual] appears as a child, checking both
  /// `FAMC` links on the individual and `CHIL` links on families.
  List<GedcomFamily> familiesAsChildOf(GedcomIndividual individual) {
    final seen = <String>{};
    final result = <GedcomFamily>[];
    for (final famId in individual.familyAsChildIds) {
      final fam = familyById(famId);
      if (fam != null && seen.add(fam.id)) result.add(fam);
    }
    if (individual.id.isNotEmpty) {
      for (final fam in families) {
        if (fam.childIds.contains(individual.id) && seen.add(fam.id)) {
          result.add(fam);
        }
      }
    }
    return result;
  }

  /// Returns all families where [individual] appears as a spouse/parent,
  /// checking both `FAMS` links on the individual and `HUSB`/`WIFE` links on
  /// families.
  List<GedcomFamily> familiesAsSpouseOf(GedcomIndividual individual) {
    final seen = <String>{};
    final result = <GedcomFamily>[];
    for (final famId in individual.familyAsSpouseIds) {
      final fam = familyById(famId);
      if (fam != null && seen.add(fam.id)) result.add(fam);
    }
    if (individual.id.isNotEmpty) {
      for (final fam in families) {
        if (fam.spouseIds.contains(individual.id) && seen.add(fam.id)) {
          result.add(fam);
        }
      }
    }
    return result;
  }

  /// Returns the biological/recorded parents of [individual].
  List<GedcomIndividual> parentsOf(GedcomIndividual individual) {
    final seen = <String>{};
    final result = <GedcomIndividual>[];
    for (final fam in familiesAsChildOf(individual)) {
      for (final spouseId in fam.spouseIds) {
        if (seen.add(spouseId)) {
          final parent = individualById(spouseId);
          if (parent != null) result.add(parent);
        }
      }
    }
    return result;
  }

  /// Returns all spouses/partners of [individual].
  List<GedcomIndividual> spousesOf(GedcomIndividual individual) {
    final seen = <String>{};
    final result = <GedcomIndividual>[];
    for (final fam in familiesAsSpouseOf(individual)) {
      for (final spouseId in fam.spouseIds) {
        if (spouseId != individual.id && seen.add(spouseId)) {
          final spouse = individualById(spouseId);
          if (spouse != null) result.add(spouse);
        }
      }
    }
    return result;
  }

  /// Returns all children of [individual] across all spouse families.
  List<GedcomIndividual> childrenOf(GedcomIndividual individual) {
    final seen = <String>{};
    final result = <GedcomIndividual>[];
    for (final fam in familiesAsSpouseOf(individual)) {
      for (final childId in fam.childIds) {
        if (seen.add(childId)) {
          final child = individualById(childId);
          if (child != null) result.add(child);
        }
      }
    }
    return result;
  }

  /// Returns all siblings (full and half) of [individual].
  List<GedcomIndividual> siblingsOf(GedcomIndividual individual) {
    final seen = <String>{individual.id};
    final result = <GedcomIndividual>[];
    for (final fam in familiesAsChildOf(individual)) {
      for (final childId in fam.childIds) {
        if (seen.add(childId)) {
          final sibling = individualById(childId);
          if (sibling != null) result.add(sibling);
        }
      }
    }
    return result;
  }

  /// Returns all ancestors of [individual] in breadth-first generational order,
  /// optionally limited to [maxGenerations].
  List<GedcomIndividual> ancestorsOf(
    GedcomIndividual individual, {
    int? maxGenerations,
  }) => _walkGenerations(individual, parentsOf, maxGenerations: maxGenerations);

  /// Returns all descendants of [individual] in breadth-first generational
  /// order, optionally limited to [maxGenerations].
  List<GedcomIndividual> descendantsOf(
    GedcomIndividual individual, {
    int? maxGenerations,
  }) =>
      _walkGenerations(individual, childrenOf, maxGenerations: maxGenerations);

  List<GedcomIndividual> _walkGenerations(
    GedcomIndividual start,
    List<GedcomIndividual> Function(GedcomIndividual) nextOf, {
    int? maxGenerations,
  }) {
    final visited = <String>{start.id};
    final result = <GedcomIndividual>[];
    var frontier = <GedcomIndividual>[start];
    var generation = 0;

    while (frontier.isNotEmpty &&
        (maxGenerations == null || generation < maxGenerations)) {
      generation++;
      final nextFrontier = <GedcomIndividual>[];
      for (final current in frontier) {
        for (final neighbor in nextOf(current)) {
          if (visited.add(neighbor.id)) {
            result.add(neighbor);
            nextFrontier.add(neighbor);
          }
        }
      }
      frontier = nextFrontier;
    }
    return result;
  }

  /// Generates the next unused cross-reference identifier with [prefix] (e.g.
  /// `'I'` -> `'I1'`, `'I2'`, ...).
  String nextId(String prefix) {
    final used = <String>{for (final record in records) ?record.xref};
    var index = 1;
    while (used.contains('$prefix$index')) {
      index++;
    }
    return '$prefix$index';
  }

  /// Adds a new individual record to this document (inserted before `TRLR`) and
  /// returns its [GedcomIndividual] view.
  GedcomIndividual addIndividual({
    String? id,
    String? givenName,
    String? surname,
    GedcomSex sex = GedcomSex.unknown,
    String? birthDate,
    String? birthPlace,
    String? deathDate,
    String? deathPlace,
    String? occupation,
    String? note,
  }) {
    final xref = id != null ? GedcomLine.normalizeXref(id) : nextId('I');
    final record = GedcomRecord(tag: 'INDI', xref: xref);
    final person = GedcomIndividual(record);
    if (_hasText(givenName) || _hasText(surname)) {
      person.setName(given: givenName, surname: surname);
    }
    if (sex != GedcomSex.unknown) {
      person.sex = sex;
    }
    if (_hasText(birthDate) || _hasText(birthPlace)) {
      person.addEvent('BIRT', date: birthDate, place: birthPlace);
    }
    if (_hasText(deathDate) || _hasText(deathPlace)) {
      person.addEvent('DEAT', date: deathDate, place: deathPlace);
    }
    if (_hasText(occupation)) {
      person.occupation = occupation;
    }
    if (_hasText(note)) {
      person.note = note;
    }
    _insertBeforeTrailer(record);
    return person;
  }

  /// Adds a new family record and updates `FAMS`/`FAMC` back-links on any
  /// provided [husband], [wife], and [children].
  GedcomFamily addFamily({
    String? id,
    GedcomIndividual? husband,
    GedcomIndividual? wife,
    List<GedcomIndividual> children = const [],
    String? marriageDate,
    String? marriagePlace,
  }) {
    final xref = id != null ? GedcomLine.normalizeXref(id) : nextId('F');
    final record = GedcomRecord(tag: 'FAM', xref: xref);
    final family = GedcomFamily(record);
    if (husband != null) {
      family.husbandId = husband.id;
      _ensurePointerChild(husband.record, 'FAMS', xref);
    }
    if (wife != null) {
      family.wifeId = wife.id;
      _ensurePointerChild(wife.record, 'FAMS', xref);
    }
    for (final child in children) {
      family.addChildId(child.id);
      _ensurePointerChild(child.record, 'FAMC', xref);
    }
    if (_hasText(marriageDate) || _hasText(marriagePlace)) {
      family.addEvent('MARR', date: marriageDate, place: marriagePlace);
    }
    _insertBeforeTrailer(record);
    return family;
  }

  /// Links [first] and [second] as spouses in a family, reusing an existing
  /// family containing both if present.
  GedcomFamily linkSpouses(
    GedcomIndividual first,
    GedcomIndividual second, {
    String? marriageDate,
    String? marriagePlace,
  }) {
    for (final fam in familiesAsSpouseOf(first)) {
      if (fam.spouseIds.contains(second.id)) {
        if (_hasText(marriageDate) || _hasText(marriagePlace)) {
          final marr = fam.ensureEvent('MARR');
          if (_hasText(marriageDate)) marr.dateRaw = marriageDate;
          if (_hasText(marriagePlace)) marr.place = marriagePlace;
        }
        return fam;
      }
    }
    final firstIsWife =
        first.sex == GedcomSex.female && second.sex != GedcomSex.female;
    return addFamily(
      husband: firstIsWife ? second : first,
      wife: firstIsWife ? first : second,
      marriageDate: marriageDate,
      marriagePlace: marriagePlace,
    );
  }

  /// Links [child] as a child of [family], maintaining bidirectional `CHIL` and
  /// `FAMC` pointers.
  void linkChild(GedcomFamily family, GedcomIndividual child) {
    family.addChildId(child.id);
    _ensurePointerChild(child.record, 'FAMC', family.id);
  }

  /// Creates and attaches a new parent to [child].
  ///
  /// Reuses an existing `FAMC` family of [child] if it has an open parent slot;
  /// otherwise creates a new family. When [givenName] or [surname] is omitted,
  /// defaults to `'New'` and [child]'s surname (or `'Parent'`).
  GedcomIndividual addParentTo(
    GedcomIndividual child, {
    String? givenName,
    String? surname,
    GedcomSex sex = GedcomSex.unknown,
  }) {
    final parent = addIndividual(
      givenName: givenName ?? 'New',
      surname: surname ?? child.name?.surname ?? 'Parent',
      sex: sex,
    );

    final existingFamily = familiesAsChildOf(child)
        .where((f) => f.husbandId == null || f.wifeId == null)
        .firstOrNull;

    if (existingFamily != null) {
      if (sex == GedcomSex.female && existingFamily.wifeId == null) {
        existingFamily.wifeId = parent.id;
      } else if (existingFamily.husbandId == null) {
        existingFamily.husbandId = parent.id;
      } else {
        existingFamily.wifeId = parent.id;
      }
      _ensurePointerChild(parent.record, 'FAMS', existingFamily.id);
    } else {
      addFamily(
        husband: sex == GedcomSex.female ? null : parent,
        wife: sex == GedcomSex.female ? parent : null,
        children: [child],
      );
    }
    return parent;
  }

  /// Creates a new spouse and links them with [person] in a new family.
  ///
  /// When [givenName] or [surname] is omitted, defaults to `'New'` and
  /// `'Spouse'`.
  GedcomIndividual addSpouseTo(
    GedcomIndividual person, {
    String? givenName,
    String? surname,
    GedcomSex? sex,
    String? marriageDate,
    String? marriagePlace,
  }) {
    final inferredSex =
        sex ??
        switch (person.sex) {
          GedcomSex.male => GedcomSex.female,
          GedcomSex.female => GedcomSex.male,
          _ => GedcomSex.unknown,
        };
    final spouse = addIndividual(
      givenName: givenName ?? 'New',
      surname: surname ?? 'Spouse',
      sex: inferredSex,
    );
    linkSpouses(
      person,
      spouse,
      marriageDate: marriageDate,
      marriagePlace: marriagePlace,
    );
    return spouse;
  }

  /// Creates a new child and links them to [parent] (using [family], or
  /// [parent]'s first spouse family, or a newly created family).
  ///
  /// When [givenName] or [surname] is omitted, defaults to `'New'` and
  /// [parent]'s surname (or `'Child'`).
  GedcomIndividual addChildTo(
    GedcomIndividual parent, {
    GedcomFamily? family,
    String? givenName,
    String? surname,
    GedcomSex sex = GedcomSex.unknown,
  }) {
    final child = addIndividual(
      givenName: givenName ?? 'New',
      surname: surname ?? parent.name?.surname ?? 'Child',
      sex: sex,
    );
    final targetFamily =
        family ??
        familiesAsSpouseOf(parent).firstOrNull ??
        addFamily(
          husband: parent.sex == GedcomSex.female ? null : parent,
          wife: parent.sex == GedcomSex.female ? parent : null,
        );
    linkChild(targetFamily, child);
    return child;
  }

  /// Removes the individual with [id] and cleans up all `HUSB`, `WIFE`, and
  /// `CHIL` pointers referencing them in families.
  bool removeIndividual(String id) {
    final normalized = GedcomLine.normalizeXref(id);
    final target = individualById(normalized);
    if (target == null) return false;
    records.remove(target.record);
    for (final family in families) {
      if (family.husbandId == normalized) family.husbandId = null;
      if (family.wifeId == normalized) family.wifeId = null;
      family.removeChildId(normalized);
    }
    return true;
  }

  /// Removes the family with [id] and cleans up all `FAMC` and `FAMS` pointers
  /// referencing it on individuals.
  bool removeFamily(String id) {
    final normalized = GedcomLine.normalizeXref(id);
    final target = familyById(normalized);
    if (target == null) return false;
    records.remove(target.record);
    for (final person in individuals) {
      person.record.children.removeWhere(
        (c) =>
            (c.tag.toUpperCase() == 'FAMC' || c.tag.toUpperCase() == 'FAMS') &&
            c.pointer == normalized,
      );
    }
    return true;
  }

  /// Adds a new source record (`0 @S...@ SOUR`) to this document.
  GedcomSource addSource({
    String? id,
    required String title,
    String? author,
    String? publication,
  }) {
    final xref = id != null ? GedcomLine.normalizeXref(id) : nextId('S');
    final record = GedcomRecord(tag: 'SOUR', xref: xref);
    final source = GedcomSource(record)
      ..title = title
      ..author = author
      ..publication = publication;
    _insertBeforeTrailer(record);
    return source;
  }

  /// Adds a new top-level note record (`0 @N...@ NOTE`) to this document.
  GedcomNote addNote({String? id, required String text}) {
    final xref = id != null ? GedcomLine.normalizeXref(id) : nextId('N');
    final record = GedcomRecord(tag: 'NOTE', xref: xref)..text = text;
    _insertBeforeTrailer(record);
    return GedcomNote(record);
  }

  /// Returns the top-level (level 0) [GedcomRecord] whose tracked source span
  /// contains [offset], or `null` if none matches.
  GedcomRecord? topLevelRecordAtOffset(int offset) {
    for (final record in records) {
      if (record.containsOffset(offset)) return record;
    }
    return null;
  }

  /// Returns the deepest [GedcomRecord] whose tracked source span contains
  /// [offset], or `null` if none matches.
  GedcomRecord? recordAtOffset(int offset) {
    for (final record in records) {
      final match = record.recordAtOffset(offset);
      if (match != null) return match;
    }
    return null;
  }

  /// Validates the document structure, cross-references, bidirectional family
  /// links, and acyclicity of ancestry (using `package:more/graph.dart`).
  List<GedcomDiagnostic> validate() {
    final issues = <GedcomDiagnostic>[...diagnostics];

    if (records.isEmpty) {
      issues.add(
        const GedcomDiagnostic(
          severity: GedcomDiagnosticSeverity.warning,
          message: 'GEDCOM document is empty.',
        ),
      );
      return issues;
    }

    if (header == null) {
      issues.add(
        const GedcomDiagnostic(
          severity: GedcomDiagnosticSeverity.warning,
          message: 'Missing HEAD header record.',
        ),
      );
    }
    if (!records.any((r) => r.tag.toUpperCase() == 'TRLR')) {
      issues.add(
        const GedcomDiagnostic(
          severity: GedcomDiagnosticSeverity.warning,
          message: 'Missing TRLR trailer record.',
        ),
      );
    }

    // Collect xrefs and check duplicates.
    final knownXrefs = <String, GedcomRecord>{};
    for (final record in records) {
      final xref = record.xref;
      if (xref != null) {
        if (knownXrefs.containsKey(xref)) {
          issues.add(
            GedcomDiagnostic(
              severity: GedcomDiagnosticSeverity.error,
              message: 'Duplicate cross-reference identifier @$xref@.',
              start: record.start,
              stop: record.lineStop ?? record.stop,
              record: record,
            ),
          );
        } else {
          knownXrefs[xref] = record;
        }
      }
    }

    // Check dangling pointers and expected target record types recursively.
    const expectedTargetTags = <String, String>{
      'HUSB': 'INDI',
      'WIFE': 'INDI',
      'CHIL': 'INDI',
      'FAMC': 'FAM',
      'FAMS': 'FAM',
    };

    void checkPointers(GedcomRecord record) {
      final ptr = record.pointer;
      if (ptr != null && ptr != 'VOID') {
        final target = knownXrefs[ptr];
        if (target == null) {
          issues.add(
            GedcomDiagnostic(
              severity: GedcomDiagnosticSeverity.warning,
              message: 'Unresolved pointer @$ptr@ on ${record.tag}.',
              start: record.start,
              stop: record.lineStop ?? record.stop,
              record: record,
            ),
          );
        } else {
          final expectedTag = expectedTargetTags[record.tag.toUpperCase()];
          if (expectedTag != null && target.tag.toUpperCase() != expectedTag) {
            issues.add(
              GedcomDiagnostic(
                severity: GedcomDiagnosticSeverity.warning,
                message:
                    '${record.tag} pointer @$ptr@ targets ${target.tag} instead of $expectedTag.',
                start: record.start,
                stop: record.lineStop ?? record.stop,
                record: record,
              ),
            );
          }
        }
      }
      for (final child in record.children) {
        checkPointers(child);
      }
    }

    for (final record in records) {
      checkPointers(record);
    }

    // Check consistency of explicit FAMC/FAMS links against target FAM records.
    for (final person in individuals) {
      if (person.id.isEmpty) continue;
      for (final child in person.record.childrenWithTag('FAMC')) {
        final famId = child.pointer;
        if (famId == null || famId == 'VOID') continue;
        final fam = familyById(famId);
        if (fam != null && !fam.childIds.contains(person.id)) {
          issues.add(
            GedcomDiagnostic(
              severity: GedcomDiagnosticSeverity.warning,
              message:
                  'Individual @${person.id}@ links FAMC @$famId@, but @$famId@ does not list @${person.id}@ as CHIL.',
              start: child.start,
              stop: child.lineStop ?? child.stop,
              record: child,
            ),
          );
        }
      }
      for (final child in person.record.childrenWithTag('FAMS')) {
        final famId = child.pointer;
        if (famId == null || famId == 'VOID') continue;
        final fam = familyById(famId);
        if (fam != null && !fam.spouseIds.contains(person.id)) {
          issues.add(
            GedcomDiagnostic(
              severity: GedcomDiagnosticSeverity.warning,
              message:
                  'Individual @${person.id}@ links FAMS @$famId@, but @$famId@ does not list @${person.id}@ as HUSB/WIFE.',
              start: child.start,
              stop: child.lineStop ?? child.stop,
              record: child,
            ),
          );
        }
      }
    }

    // Check ancestry cycles using package:more's graph cycle detection.
    final ancestryGraph = Graph<String, void>(isDirected: true);
    final individualIds = <String>{};
    for (final person in individuals) {
      if (person.id.isNotEmpty) {
        individualIds.add(person.id);
        ancestryGraph.addVertex(person.id);
      }
    }
    for (final family in families) {
      for (final parentId in family.spouseIds) {
        for (final childId in family.childIds) {
          if (individualIds.contains(parentId) &&
              individualIds.contains(childId)) {
            ancestryGraph.addEdge(parentId, childId);
          }
        }
      }
    }
    if (ancestryGraph.hasCycle()) {
      issues.add(
        const GedcomDiagnostic(
          severity: GedcomDiagnosticSeverity.error,
          message: 'Ancestry graph contains a parent-child cycle.',
        ),
      );
    }

    return issues;
  }

  /// Serializes the entire document to GEDCOM text.
  String toGedcom({String lineEnding = '\n'}) =>
      [for (final record in records) record.toGedcom(lineEnding: lineEnding)]
          .join(lineEnding);

  void _insertBeforeTrailer(GedcomRecord record) {
    final trlrIndex = records.lastIndexWhere(
      (r) => r.tag.toUpperCase() == 'TRLR',
    );
    if (trlrIndex >= 0) {
      records.insert(trlrIndex, record);
    } else {
      records.add(record);
    }
  }

  static bool _hasText(String? value) =>
      value != null && value.trim().isNotEmpty;

  static void _ensurePointerChild(
    GedcomRecord parent,
    String tag,
    String targetId,
  ) {
    final normalized = GedcomLine.normalizeXref(targetId);
    final exists = parent
        .childrenWithTag(tag)
        .any((c) => c.pointer == normalized);
    if (!exists) {
      parent.children.add(GedcomRecord(tag: tag, pointer: normalized));
    }
  }

  @override
  String toString() =>
      'GedcomDocument(${individuals.length} individuals, ${families.length} families, ${records.length} records)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GedcomDocument &&
          const ListEquality<GedcomRecord>().equals(other.records, records);

  @override
  int get hashCode => const ListEquality<GedcomRecord>().hash(records);
}
