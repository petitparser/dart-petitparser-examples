import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'document.dart';
import 'graph.dart';
import 'model.dart';

/// Direct role connecting two adjacent individuals through one [GedcomFamily].
enum GedcomKinshipStepKind {
  /// Both individuals are spouses/partners in the family (`HUSB`/`WIFE`).
  spouse,

  /// [GedcomKinshipStep.from] is a parent (`HUSB`/`WIFE`) of [GedcomKinshipStep.to].
  parent,

  /// [GedcomKinshipStep.from] is a child (`CHIL`) of [GedcomKinshipStep.to].
  child,

  /// Both individuals are children (`CHIL`) of the same family.
  sibling,
}

/// One elementary relationship hop (`from` -> `family` -> `to`) along a
/// genealogy path.
@immutable
final class GedcomKinshipStep {
  /// Creates a [GedcomKinshipStep] describing the link between [from] and [to]
  /// through [family].
  const new({
    required this.from,
    required this.to,
    required this.family,
    required this.kind,
    required this.label,
    required this.inverseLabel,
  });

  /// Starting individual for this step.
  final GedcomIndividual from;

  /// Target individual for this step.
  final GedcomIndividual to;

  /// Family record mediating this direct step.
  final GedcomFamily family;

  /// Structural type of direct relationship within [family].
  final GedcomKinshipStepKind kind;

  /// Role of [from] relative to [to] (e.g., `'wife'`, `'father'`, `'son'`).
  final String label;

  /// Inverse role of [to] relative to [from] (e.g., `'husband'`, `'daughter'`).
  final String inverseLabel;
}

/// Human-readable genealogical relationship derived from a shortest path
/// between two [GedcomIndividual]s.
///
/// ```dart
/// final relation = GedcomRelationship.between(doc, wife, husband);
/// print(relation?.label);              // wife
/// print(relation?.inverseLabel);       // husband
/// print(relation?.description);        // Anne is the wife of Henry
/// print(relation?.inverseDescription); // Henry is the husband of Anne
/// ```
@immutable
final class GedcomRelationship {
  const new _({
    required this.from,
    required this.to,
    required this.path,
    required this.steps,
    required this.label,
    required this.inverseLabel,
  });

  /// Starting individual in the relationship query.
  final GedcomIndividual from;

  /// Target individual in the relationship query.
  final GedcomIndividual to;

  /// Alternating [IndividualGraphNode] and [FamilyGraphNode] path vertices.
  final List<GedcomGraphNode> path;

  /// Direct per-family relationship steps from [from] to [to].
  final List<GedcomKinshipStep> steps;

  /// Relationship label of [from] relative to [to] (for example, `'wife'`,
  /// `'grandfather'`, `'first cousin once removed'`, or `'father-in-law'`).
  final String label;

  /// Reciprocal relationship label of [to] relative to [from].
  final String inverseLabel;

  /// Full sentence describing [from] relative to [to].
  String get description => from.id == to.id
      ? '${from.displayName} is the same individual'
      : '${from.displayName} is the $label of ${to.displayName}';

  /// Full sentence describing [to] relative to [from].
  String get inverseDescription => from.id == to.id
      ? '${to.displayName} is the same individual'
      : '${to.displayName} is the $inverseLabel of ${from.displayName}';

  /// Computes the shortest kinship [GedcomRelationship] between [from] and [to]
  /// in [document], or returns `null` if no path connects them.
  static GedcomRelationship? between(
    GedcomDocument document,
    GedcomIndividual from,
    GedcomIndividual to,
  ) {
    final path = GedcomGraphLayout.shortestRelationshipPath(document, from, to);
    return path == null ? null : fromPath(path);
  }

  /// Derives a [GedcomRelationship] from an alternating graph [path] of
  /// `[IndividualGraphNode, FamilyGraphNode, ..., IndividualGraphNode]`.
  ///
  /// Throws an [ArgumentError] if [path] does not alternate individuals and
  /// families or if consecutive individuals are not linked in their shared
  /// family record.
  static GedcomRelationship fromPath(List<GedcomGraphNode> path) {
    if (path.isEmpty || path.length.isEven) {
      throw ArgumentError.value(
        path,
        'path',
        'Path must have an odd number of alternating individual and family nodes.',
      );
    }

    final firstNode = path.first;
    final lastNode = path.last;
    if (firstNode is! IndividualGraphNode || lastNode is! IndividualGraphNode) {
      throw ArgumentError.value(
        path,
        'path',
        'Path must start and end with an IndividualGraphNode.',
      );
    }

    final steps = <GedcomKinshipStep>[];
    for (var i = 0; i < path.length - 1; i += 2) {
      final fromNode = path[i];
      final familyNode = path[i + 1];
      final toNode = path[i + 2];
      if (fromNode is! IndividualGraphNode ||
          familyNode is! FamilyGraphNode ||
          toNode is! IndividualGraphNode) {
        throw ArgumentError.value(
          path,
          'path',
          'Path must alternate IndividualGraphNode and FamilyGraphNode vertices.',
        );
      }
      steps.add(
        _classifyStep(
          fromNode.individual,
          familyNode.family,
          toNode.individual,
        ),
      );
    }

    final immutablePath = List<GedcomGraphNode>.unmodifiable(path);
    final immutableSteps = List<GedcomKinshipStep>.unmodifiable(steps);
    final label = _describeSteps(immutableSteps);
    final inverseLabel = _describeSteps(_reverseSteps(immutableSteps));

    return GedcomRelationship._(
      from: firstNode.individual,
      to: lastNode.individual,
      path: immutablePath,
      steps: immutableSteps,
      label: label,
      inverseLabel: inverseLabel,
    );
  }

  static GedcomKinshipStep _classifyStep(
    GedcomIndividual from,
    GedcomFamily family,
    GedcomIndividual to,
  ) {
    final fromSpouse = family.spouseIds.contains(from.id);
    final toSpouse = family.spouseIds.contains(to.id);
    final fromChild = family.childIds.contains(from.id);
    final toChild = family.childIds.contains(to.id);

    final GedcomKinshipStepKind kind;
    final String label;
    final String inverseLabel;

    if (fromSpouse && toSpouse) {
      kind = GedcomKinshipStepKind.spouse;
      label = _spouseRole(from, family);
      inverseLabel = _spouseRole(to, family);
    } else if (fromSpouse && toChild) {
      kind = GedcomKinshipStepKind.parent;
      label = _parentRole(from, family);
      inverseLabel = _childRole(to);
    } else if (fromChild && toSpouse) {
      kind = GedcomKinshipStepKind.child;
      label = _childRole(from);
      inverseLabel = _parentRole(to, family);
    } else if (fromChild && toChild) {
      kind = GedcomKinshipStepKind.sibling;
      label = _siblingRole(from);
      inverseLabel = _siblingRole(to);
    } else {
      throw ArgumentError(
        'Individuals @${from.id}@ and @${to.id}@ are not connected through '
        'family @${family.id}@.',
      );
    }

    return GedcomKinshipStep(
      from: from,
      to: to,
      family: family,
      kind: kind,
      label: label,
      inverseLabel: inverseLabel,
    );
  }

  static List<GedcomKinshipStep> _reverseSteps(List<GedcomKinshipStep> steps) =>
      [
        for (final step in steps.reversed)
          GedcomKinshipStep(
            from: step.to,
            to: step.from,
            family: step.family,
            kind: switch (step.kind) {
              GedcomKinshipStepKind.spouse => GedcomKinshipStepKind.spouse,
              GedcomKinshipStepKind.parent => GedcomKinshipStepKind.child,
              GedcomKinshipStepKind.child => GedcomKinshipStepKind.parent,
              GedcomKinshipStepKind.sibling => GedcomKinshipStepKind.sibling,
            },
            label: step.inverseLabel,
            inverseLabel: step.label,
          ),
      ];

  static String _describeSteps(List<GedcomKinshipStep> steps) {
    if (steps.isEmpty) return 'self';

    final first = steps.first;
    final last = steps.last;

    // 1. Pure consanguineous (blood) path: child* sibling? parent*.
    final fullBlood = _matchBloodRun(steps, 0);
    if (fullBlood != null && fullBlood.end == steps.length) {
      return _describeBlood(
        first.from,
        fullBlood.up,
        fullBlood.hasSibling,
        fullBlood.down,
        first.family,
      );
    }

    // 2. Direct step-family relations.
    if (steps.length == 2 &&
        first.kind == GedcomKinshipStepKind.spouse &&
        last.kind == GedcomKinshipStepKind.parent) {
      return 'step${_parentRole(first.from, first.family)}';
    }
    if (steps.length == 2 &&
        first.kind == GedcomKinshipStepKind.child &&
        last.kind == GedcomKinshipStepKind.spouse) {
      return 'step${_childRole(first.from)}';
    }
    if (steps.length == 3 &&
        first.kind == GedcomKinshipStepKind.child &&
        steps[1].kind == GedcomKinshipStepKind.spouse &&
        last.kind == GedcomKinshipStepKind.parent) {
      return 'step${_siblingRole(first.from)}';
    }

    // 3. Single-marriage in-law / by-marriage relations ([...blood, spouse]).
    if (last.kind == GedcomKinshipStepKind.spouse && steps.length >= 2) {
      final prefix = _matchBloodRun(steps, 0);
      if (prefix != null && prefix.end == steps.length - 1) {
        final bloodLabel = _describeBlood(
          first.from,
          prefix.up,
          prefix.hasSibling,
          prefix.down,
          first.family,
        );
        final genA = prefix.up + (prefix.hasSibling ? 1 : 0);
        final genB = prefix.down + (prefix.hasSibling ? 1 : 0);
        if ((prefix.up == 0 && !prefix.hasSibling && prefix.down >= 1) ||
            (genA == 1 && genB == 1)) {
          return '$bloodLabel-in-law';
        }
        if ((genA == 1 && genB >= 2) || (genB == 1 && genA >= 2)) {
          return '$bloodLabel by marriage';
        }
      }
    }

    // 4. Single-marriage in-law / by-marriage relations ([spouse, ...blood]).
    if (first.kind == GedcomKinshipStepKind.spouse && steps.length >= 2) {
      final suffix = _matchBloodRun(steps, 1);
      if (suffix != null && suffix.end == steps.length) {
        final bloodLabel = _describeBlood(
          first.from,
          suffix.up,
          suffix.hasSibling,
          suffix.down,
          first.family,
        );
        final genA = suffix.up + (suffix.hasSibling ? 1 : 0);
        final genB = suffix.down + (suffix.hasSibling ? 1 : 0);
        if ((suffix.up >= 1 && !suffix.hasSibling && suffix.down == 0) ||
            (genA == 1 && genB == 1)) {
          return '$bloodLabel-in-law';
        }
        if ((genA == 1 && genB >= 2) || (genB == 1 && genA >= 2)) {
          return '$bloodLabel by marriage';
        }
      }
    }

    // 5. General compound path composed of spouse and maximal blood chunks.
    final parts = <String>[];
    var index = 0;
    while (index < steps.length) {
      final step = steps[index];
      final run = _matchBloodRun(steps, index);
      if (run != null) {
        parts.add(
          _describeBlood(
            step.from,
            run.up,
            run.hasSibling,
            run.down,
            step.family,
          ),
        );
        index = run.end;
      } else {
        parts.add(_spouseRole(step.from, step.family));
        index++;
      }
    }
    return parts.join(' of the ');
  }

  static ({int up, bool hasSibling, int down, int end})? _matchBloodRun(
    List<GedcomKinshipStep> steps,
    int start,
  ) {
    var i = start;
    var up = 0;
    var hasSibling = false;
    var down = 0;

    while (i < steps.length && steps[i].kind == GedcomKinshipStepKind.child) {
      up++;
      i++;
    }
    if (i < steps.length && steps[i].kind == GedcomKinshipStepKind.sibling) {
      hasSibling = true;
      i++;
    }
    while (i < steps.length && steps[i].kind == GedcomKinshipStepKind.parent) {
      down++;
      i++;
    }

    if (i == start) return null;
    return (up: up, hasSibling: hasSibling, down: down, end: i);
  }

  static String _describeBlood(
    GedcomIndividual person,
    int up,
    bool hasSibling,
    int down,
    GedcomFamily firstFamily,
  ) {
    if (up == 0 && !hasSibling && down >= 1) {
      if (down == 1) return _parentRole(person, firstFamily);
      if (down == 2) return 'grand${_parentRole(person, firstFamily)}';
      return '${_greatPrefix(down - 2)}grand${_parentRole(person, firstFamily)}';
    }

    if (up >= 1 && !hasSibling && down == 0) {
      if (up == 1) return _childRole(person);
      if (up == 2) return 'grand${_childRole(person)}';
      return '${_greatPrefix(up - 2)}grand${_childRole(person)}';
    }

    final isHalf = !hasSibling;
    final genA = up + (hasSibling ? 1 : 0);
    final genB = down + (hasSibling ? 1 : 0);
    final prefix = isHalf ? 'half-' : '';

    if (genA == 1 && genB == 1) {
      return '$prefix${_siblingRole(person)}';
    }
    if (genA == 1 && genB >= 2) {
      return '$prefix${_greatPrefix(genB - 2)}${_auntUncleRole(person)}';
    }
    if (genB == 1 && genA >= 2) {
      return '$prefix${_greatPrefix(genA - 2)}${_nieceNephewRole(person)}';
    }

    final degree = math.min(genA, genB) - 1;
    final removed = (genA - genB).abs();
    final halfWord = isHalf ? 'half ' : '';
    return '$halfWord${_cousinOrdinal(degree)} cousin${_removedSuffix(removed)}';
  }

  static String _gendered(
    GedcomIndividual person, {
    required String male,
    required String female,
    required String neutral,
    GedcomFamily? family,
  }) {
    switch (person.sex) {
      case GedcomSex.male:
        return male;
      case GedcomSex.female:
        return female;
      case GedcomSex.nonBinary:
        return neutral;
      case GedcomSex.unknown:
        if (family != null) {
          if (family.husbandId == person.id) return male;
          if (family.wifeId == person.id) return female;
        }
        return neutral;
    }
  }

  static String _spouseRole(GedcomIndividual person, GedcomFamily family) =>
      _gendered(
        person,
        male: 'husband',
        female: 'wife',
        neutral: 'spouse',
        family: family,
      );

  static String _parentRole(GedcomIndividual person, GedcomFamily family) =>
      _gendered(
        person,
        male: 'father',
        female: 'mother',
        neutral: 'parent',
        family: family,
      );

  static String _childRole(GedcomIndividual person) =>
      _gendered(person, male: 'son', female: 'daughter', neutral: 'child');

  static String _siblingRole(GedcomIndividual person) =>
      _gendered(person, male: 'brother', female: 'sister', neutral: 'sibling');

  static String _auntUncleRole(GedcomIndividual person) => _gendered(
    person,
    male: 'uncle',
    female: 'aunt',
    neutral: 'aunt or uncle',
  );

  static String _nieceNephewRole(GedcomIndividual person) => _gendered(
    person,
    male: 'nephew',
    female: 'niece',
    neutral: 'niece or nephew',
  );

  static String _greatPrefix(int count) {
    if (count <= 0) return '';
    if (count == 1) return 'great-';
    return '${_ordinal(count)} great-';
  }

  static String _cousinOrdinal(int degree) => switch (degree) {
    1 => 'first',
    2 => 'second',
    3 => 'third',
    _ => _ordinal(degree),
  };

  static String _removedSuffix(int removed) => switch (removed) {
    0 => '',
    1 => ' once removed',
    2 => ' twice removed',
    _ => ' $removed times removed',
  };

  static String _ordinal(int value) {
    if (value % 100 >= 11 && value % 100 <= 13) return '${value}th';
    return switch (value % 10) {
      1 => '${value}st',
      2 => '${value}nd',
      3 => '${value}rd',
      _ => '${value}th',
    };
  }
}
