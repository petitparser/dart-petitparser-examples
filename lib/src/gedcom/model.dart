import 'date.dart';
import 'line.dart';
import 'name.dart';
import 'record.dart';

/// Sex / gender value of an individual (`SEX` tag).
enum GedcomSex {
  /// Male (`M`).
  male('M', 'Male'),

  /// Female (`F`).
  female('F', 'Female'),

  /// Non-binary / intersex / other (`X`, GEDCOM 7.0).
  nonBinary('X', 'Non-binary'),

  /// Unknown or unspecified (`U`).
  unknown('U', 'Unknown');

  new(this.code, this.label);

  /// The single-character GEDCOM code (`M`, `F`, `X`, `U`).
  final String code;

  /// Human-readable label.
  final String label;

  /// Parses a GEDCOM `SEX` value into a [GedcomSex].
  static GedcomSex parse(String? raw) => switch (raw?.trim().toUpperCase()) {
    'M' || 'MALE' => GedcomSex.male,
    'F' || 'FEMALE' => GedcomSex.female,
    'X' || 'N' => GedcomSex.nonBinary,
    _ => GedcomSex.unknown,
  };
}

/// Human-readable labels for common individual and family event/attribute tags.
const Map<String, String> gedcomEventLabels = {
  'BIRT': 'Birth',
  'CHR': 'Christening',
  'DEAT': 'Death',
  'BURI': 'Burial',
  'CREM': 'Cremation',
  'ADOP': 'Adoption',
  'BAPM': 'Baptism',
  'BARM': 'Bar Mitzvah',
  'BASM': 'Bat Mitzvah',
  'BLES': 'Blessing',
  'CHRA': 'Adult Christening',
  'CONF': 'Confirmation',
  'FCOM': 'First Communion',
  'ORDN': 'Ordination',
  'NATU': 'Naturalization',
  'EMIG': 'Emigration',
  'IMMI': 'Immigration',
  'CENS': 'Census',
  'PROB': 'Probate',
  'WILL': 'Will',
  'GRAD': 'Graduation',
  'RETI': 'Retirement',
  'EVEN': 'Event',
  'FACT': 'Fact',
  'OCCU': 'Occupation',
  'EDUC': 'Education',
  'RESI': 'Residence',
  'TITL': 'Title',
  'RELI': 'Religion',
  'NATI': 'Nationality',
  'PROP': 'Property',
  'CAST': 'Caste',
  'DSCR': 'Physical Description',
  'IDNO': 'National ID',
  'NCHI': 'Children Count',
  'NMR': 'Marriage Count',
  'SSN': 'Social Security Number',
  'MARR': 'Marriage',
  'ENGA': 'Engagement',
  'MARB': 'Marriage Bann',
  'MARC': 'Marriage Contract',
  'MARL': 'Marriage License',
  'MARS': 'Marriage Settlement',
  'DIV': 'Divorce',
  'DIVF': 'Divorce Filed',
  'ANUL': 'Annulment',
};

/// Standard GEDCOM event and attribute tags associated with individuals.
const Set<String> gedcomIndividualEventTags = {
  'BIRT',
  'CHR',
  'DEAT',
  'BURI',
  'CREM',
  'ADOP',
  'BAPM',
  'BARM',
  'BASM',
  'BLES',
  'CHRA',
  'CONF',
  'FCOM',
  'ORDN',
  'NATU',
  'EMIG',
  'IMMI',
  'CENS',
  'PROB',
  'WILL',
  'GRAD',
  'RETI',
  'EVEN',
  'FACT',
  'OCCU',
  'EDUC',
  'RESI',
  'TITL',
  'RELI',
  'NATI',
  'PROP',
  'CAST',
  'DSCR',
  'IDNO',
  'NCHI',
  'NMR',
  'SSN',
};

/// Standard GEDCOM event tags associated with families.
const Set<String> gedcomFamilyEventTags = {
  'MARR',
  'ENGA',
  'MARB',
  'MARC',
  'MARL',
  'MARS',
  'DIV',
  'DIVF',
  'ANUL',
  'CENS',
  'RESI',
  'EVEN',
  'FACT',
};

/// A typed view over a GEDCOM event or attribute sub-record (such as `BIRT`,
/// `DEAT`, `MARR`, `OCCU`, `RESI`, `EVEN`, etc.).
///
/// Mutating properties updates the underlying [record] directly, preserving any
/// extra or custom sub-tags.
final class GedcomEvent {
  /// Wraps an event [record].
  const new(this.record);

  /// The underlying lossless [GedcomRecord].
  final GedcomRecord record;

  /// The GEDCOM tag of this event (e.g. `'BIRT'`, `'MARR'`, `'OCCU'`).
  String get tag => record.tag.toUpperCase();

  /// Human-readable label for this event (using [type] for `EVEN`/`FACT` if
  /// present).
  String get label {
    final customType = type;
    if ((tag == 'EVEN' || tag == 'FACT') &&
        customType != null &&
        customType.isNotEmpty) {
      return customType;
    }
    return gedcomEventLabels[tag] ?? tag;
  }

  /// Scalar value on the event line itself (e.g. occupation text on `OCCU` or
  /// `'Y'` on `DEAT Y`).
  String? get value => record.text;

  set value(String? newValue) => record.text = newValue;

  /// Event sub-type (`TYPE` child), if present.
  String? get type => record.childText('TYPE');

  set type(String? newType) => record.setChildText('TYPE', newType);

  /// Parsed `DATE` child, or `null` if absent.
  GedcomDate? get date {
    final dateRecord = record.firstChild('DATE');
    final raw = dateRecord?.text;
    if (raw == null || raw.trim().isEmpty) return null;
    return GedcomDate.parse(
      raw,
      start: dateRecord?.start,
      stop: dateRecord?.stop,
    );
  }

  /// Sets or clears the `DATE` child from a [GedcomDate].
  set date(GedcomDate? newDate) =>
      record.setChildText('DATE', newDate?.toGedcom());

  /// Raw `DATE` string, if present.
  String? get dateRaw => record.childText('DATE');

  /// Sets or clears the raw `DATE` child text.
  set dateRaw(String? raw) => record.setChildText('DATE', raw?.trim());

  /// Event place (`PLAC` child), if present.
  String? get place => record.childText('PLAC');

  set place(String? newPlace) => record.setChildText('PLAC', newPlace?.trim());

  /// Cause of event (`CAUS` child, e.g. cause of death), if present.
  String? get cause => record.childText('CAUS');

  set cause(String? newCause) => record.setChildText('CAUS', newCause?.trim());

  /// Age at event (`AGE` child), if present.
  String? get age => record.childText('AGE');

  set age(String? newAge) => record.setChildText('AGE', newAge?.trim());

  /// Inline note text (`NOTE` child), if present.
  String? get note => record.childText('NOTE');

  set note(String? newNote) => record.setChildText('NOTE', newNote);

  /// Source cross-reference IDs cited on this event (`SOUR` pointers).
  List<String> get sourceIds => record.childPointers('SOUR');

  /// Optional start offset in the source text (excluded from equality).
  int? get start => record.start;

  /// Optional stop offset in the source text (excluded from equality).
  int? get stop => record.stop;

  @override
  String toString() {
    final parts = <String>[label];
    if (value case final text? when text.isNotEmpty && text != 'Y') {
      parts.add(text);
    }
    if (dateRaw case final raw? when raw.isNotEmpty) parts.add(raw);
    if (place case final location? when location.isNotEmpty) {
      parts.add(location);
    }
    return parts.join(' — ');
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is GedcomEvent && other.record == record;

  @override
  int get hashCode => record.hashCode;
}

/// A typed view over a GEDCOM individual (`0 @I...@ INDI`) record.
final class GedcomIndividual {
  /// Wraps an `INDI` [record].
  const new(this.record);

  /// The underlying lossless [GedcomRecord].
  final GedcomRecord record;

  /// Cross-reference identifier without `@` (e.g. `'I1'`).
  String get id => record.xref ?? '';

  /// All structured personal names (`NAME` children) for this individual.
  List<GedcomName> get names => [
    for (final nameRecord in record.childrenWithTag('NAME'))
      _parseNameRecord(nameRecord),
  ];

  /// Primary personal name, or `null` if none is defined.
  GedcomName? get name {
    final nameRecord = record.firstChild('NAME');
    return nameRecord == null ? null : _parseNameRecord(nameRecord);
  }

  /// Best human-readable display name (falls back to `@id@` when unnamed).
  String get displayName {
    final full = name?.fullName.trim();
    if (full != null && full.isNotEmpty) return full;
    return id.isNotEmpty ? '@$id@' : 'Unknown';
  }

  /// Updates or creates the primary `NAME` child record and keeps any existing
  /// `GIVN`/`SURN`/`NSFX`/`NPFX` sub-tags consistent.
  void setName({
    String? given,
    String? surname,
    String? suffix,
    String? prefix,
  }) {
    final nameRecord = record.ensureChild('NAME');
    final existing = _parseNameRecord(nameRecord);
    final structured = GedcomName(
      given: _clean(given),
      surname: _clean(surname),
      suffix: _clean(suffix),
      prefix: _clean(prefix),
      surnamePrefix: existing.surnamePrefix,
    );
    final formatted = structured.toGedcom();
    nameRecord.value = formatted.isEmpty ? null : formatted;
    nameRecord.pointer = null;
    if (nameRecord.firstChild('GIVN') != null) {
      nameRecord.setChildText('GIVN', structured.given);
    }
    if (nameRecord.firstChild('SURN') != null) {
      nameRecord.setChildText('SURN', structured.surname);
    }
    if (nameRecord.firstChild('NSFX') != null) {
      nameRecord.setChildText('NSFX', structured.suffix);
    }
    if (nameRecord.firstChild('NPFX') != null || structured.prefix != null) {
      nameRecord.setChildText('NPFX', structured.prefix);
    }
  }

  /// Sex of this individual (`SEX` child).
  GedcomSex get sex => GedcomSex.parse(record.childText('SEX'));

  set sex(GedcomSex value) {
    if (value == GedcomSex.unknown && record.firstChild('SEX') == null) return;
    record.setChildText('SEX', value.code);
  }

  /// Primary birth event (`BIRT`), if present.
  GedcomEvent? get birth => _firstEvent('BIRT');

  /// Primary death event (`DEAT`), if present.
  GedcomEvent? get death => _firstEvent('DEAT');

  /// Primary burial event (`BURI`), if present.
  GedcomEvent? get burial => _firstEvent('BURI');

  /// Primary christening event (`CHR`), if present.
  GedcomEvent? get christening => _firstEvent('CHR');

  /// Primary occupation text (`OCCU`), if present.
  String? get occupation => record.childText('OCCU');

  set occupation(String? value) => record.setChildText('OCCU', _clean(value));

  /// All events and attributes on this individual.
  List<GedcomEvent> get events => [
    for (final child in record.children)
      if (gedcomIndividualEventTags.contains(child.tag.toUpperCase()))
        GedcomEvent(child),
  ];

  /// Returns the first event matching [tag], creating one if absent.
  GedcomEvent ensureEvent(String tag) =>
      GedcomEvent(record.ensureChild(tag.toUpperCase()));

  /// Appends a new event with [tag] and optional details.
  GedcomEvent addEvent(
    String tag, {
    String? date,
    String? place,
    String? value,
    String? type,
    String? note,
  }) {
    final child = GedcomRecord(tag: tag.toUpperCase());
    final event = GedcomEvent(child);
    if (value != null && value.isNotEmpty) event.value = value;
    if (type != null && type.isNotEmpty) event.type = type;
    if (date != null && date.isNotEmpty) event.dateRaw = date;
    if (place != null && place.isNotEmpty) event.place = place;
    if (note != null && note.isNotEmpty) event.note = note;
    record.children.add(child);
    return event;
  }

  /// Removes [event] from this individual, returning whether it was found.
  bool removeEvent(GedcomEvent event) => record.children.remove(event.record);

  /// Birth year, if parseable from [birth].
  int? get birthYear => birth?.date?.year;

  /// Death year, if parseable from [death].
  int? get deathYear => death?.date?.year;

  /// Compact lifespan string such as `'1815–1852'`, `'100 BC–44 BC'`,
  /// `'b. 1815'`, `'d. 1852'`, or `''`.
  String get lifespan {
    final bDate = birth?.date?.date;
    final dDate = death?.date?.date;
    final b = bDate != null
        ? (bDate.isBc ? '${bDate.year} BC' : '${bDate.year}')
        : null;
    final d = dDate != null
        ? (dDate.isBc ? '${dDate.year} BC' : '${dDate.year}')
        : null;
    if (b != null && d != null) return '$b–$d';
    if (b != null) return 'b. $b';
    if (d != null) return 'd. $d';
    if (death != null) return 'deceased';
    return '';
  }

  /// Family IDs where this individual is a child (`FAMC` pointers).
  List<String> get familyAsChildIds => record.childPointers('FAMC');

  /// Family IDs where this individual is a spouse/parent (`FAMS` pointers).
  List<String> get familyAsSpouseIds => record.childPointers('FAMS');

  /// Inline note text from the first non-pointer `NOTE` child, if present.
  String? get note {
    for (final child in record.childrenWithTag('NOTE')) {
      if (!child.isPointer) return child.text;
    }
    return null;
  }

  /// Sets or clears the primary inline `NOTE` child.
  set note(String? newNote) {
    final existing = record
        .childrenWithTag('NOTE')
        .where((c) => !c.isPointer)
        .firstOrNull;
    if (newNote == null || newNote.trim().isEmpty) {
      if (existing != null) record.children.remove(existing);
      return;
    }
    if (existing != null) {
      existing.text = newNote;
    } else {
      final created = GedcomRecord(tag: 'NOTE')..text = newNote;
      record.children.add(created);
    }
  }

  /// Cross-reference IDs of external note records (`NOTE @N...@`).
  List<String> get noteIds => record.childPointers('NOTE');

  /// Source cross-reference IDs (`SOUR` pointers).
  List<String> get sourceIds => record.childPointers('SOUR');

  /// Media cross-reference IDs (`OBJE` pointers).
  List<String> get mediaIds => record.childPointers('OBJE');

  /// Optional start offset in the source text (excluded from equality).
  int? get start => record.start;

  /// Optional stop offset in the source text (excluded from equality).
  int? get stop => record.stop;

  GedcomEvent? _firstEvent(String tag) {
    final child = record.firstChild(tag);
    return child == null ? null : GedcomEvent(child);
  }

  static GedcomName _parseNameRecord(GedcomRecord nameRecord) {
    final parsed = switch (nameRecord.value) {
      final raw? => GedcomName.parse(
        raw,
        start: nameRecord.start,
        stop: nameRecord.stop,
      ),
      null => GedcomName(start: nameRecord.start, stop: nameRecord.stop),
    };
    final prefix = nameRecord.childText('NPFX') ?? parsed.prefix;
    final surnamePrefix = nameRecord.childText('SPFX');

    var given = nameRecord.childText('GIVN') ?? parsed.given;
    if (nameRecord.childText('GIVN') == null &&
        prefix != null &&
        prefix.isNotEmpty &&
        given != null) {
      if (given == prefix) {
        given = null;
      } else if (given.startsWith('$prefix ')) {
        given = _clean(given.substring(prefix.length));
      }
    }

    var surname = nameRecord.childText('SURN') ?? parsed.surname;
    if (nameRecord.childText('SURN') == null &&
        surnamePrefix != null &&
        surnamePrefix.isNotEmpty &&
        surname != null) {
      if (surname == surnamePrefix) {
        surname = null;
      } else if (surname.startsWith('$surnamePrefix ')) {
        surname = _clean(surname.substring(surnamePrefix.length));
      }
    }

    return GedcomName(
      given: given,
      surname: surname,
      suffix: nameRecord.childText('NSFX') ?? parsed.suffix,
      prefix: prefix,
      nickname: nameRecord.childText('NICK'),
      surnamePrefix: surnamePrefix,
      type: nameRecord.childText('TYPE'),
      start: nameRecord.start,
      stop: nameRecord.stop,
    );
  }

  @override
  String toString() =>
      lifespan.isNotEmpty ? '$displayName ($lifespan)' : displayName;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GedcomIndividual && other.record == record;

  @override
  int get hashCode => record.hashCode;
}

/// A typed view over a GEDCOM family (`0 @F...@ FAM`) record.
final class GedcomFamily {
  /// Wraps a `FAM` [record].
  const new(this.record);

  /// The underlying lossless [GedcomRecord].
  final GedcomRecord record;

  /// Cross-reference identifier without `@` (e.g. `'F1'`).
  String get id => record.xref ?? '';

  /// Cross-reference ID of the husband/partner 1 (`HUSB` pointer), if present.
  String? get husbandId => record.childPointer('HUSB');

  set husbandId(String? id) => record.setChildPointer('HUSB', id);

  /// Cross-reference ID of the wife/partner 2 (`WIFE` pointer), if present.
  String? get wifeId => record.childPointer('WIFE');

  set wifeId(String? id) => record.setChildPointer('WIFE', id);

  /// Cross-reference IDs of all spouses (`HUSB` and `WIFE`) in this family.
  List<String> get spouseIds => [?husbandId, ?wifeId];

  /// Cross-reference IDs of all children (`CHIL` pointers) in this family.
  List<String> get childIds => record.childPointers('CHIL');

  /// Adds a `CHIL` pointer to [childId] if not already present.
  void addChildId(String childId) {
    final normalized = GedcomLine.normalizeXref(childId);
    if (!childIds.contains(normalized)) {
      record.children.add(GedcomRecord(tag: 'CHIL', pointer: normalized));
    }
  }

  /// Removes any `CHIL` pointer matching [childId].
  void removeChildId(String childId) {
    final normalized = GedcomLine.normalizeXref(childId);
    record.children.removeWhere(
      (c) => c.tag.toUpperCase() == 'CHIL' && c.pointer == normalized,
    );
  }

  /// Primary marriage event (`MARR`), if present.
  GedcomEvent? get marriage => _firstEvent('MARR');

  /// Primary divorce event (`DIV`), if present.
  GedcomEvent? get divorce => _firstEvent('DIV');

  /// Primary engagement event (`ENGA`), if present.
  GedcomEvent? get engagement => _firstEvent('ENGA');

  /// All family events (`MARR`, `DIV`, `ENGA`, `EVEN`, etc.).
  List<GedcomEvent> get events => [
    for (final child in record.children)
      if (gedcomFamilyEventTags.contains(child.tag.toUpperCase()))
        GedcomEvent(child),
  ];

  /// Returns the first family event matching [tag], creating one if absent.
  GedcomEvent ensureEvent(String tag) =>
      GedcomEvent(record.ensureChild(tag.toUpperCase()));

  /// Appends a new family event with [tag] and optional details.
  GedcomEvent addEvent(
    String tag, {
    String? date,
    String? place,
    String? type,
    String? note,
  }) {
    final child = GedcomRecord(tag: tag.toUpperCase());
    final event = GedcomEvent(child);
    if (type != null && type.isNotEmpty) event.type = type;
    if (date != null && date.isNotEmpty) event.dateRaw = date;
    if (place != null && place.isNotEmpty) event.place = place;
    if (note != null && note.isNotEmpty) event.note = note;
    record.children.add(child);
    return event;
  }

  /// Inline note text on this family, if present.
  String? get note {
    for (final child in record.childrenWithTag('NOTE')) {
      if (!child.isPointer) return child.text;
    }
    return null;
  }

  set note(String? newNote) {
    final existing = record
        .childrenWithTag('NOTE')
        .where((c) => !c.isPointer)
        .firstOrNull;
    if (newNote == null || newNote.trim().isEmpty) {
      if (existing != null) record.children.remove(existing);
      return;
    }
    if (existing != null) {
      existing.text = newNote;
    } else {
      record.children.add(GedcomRecord(tag: 'NOTE')..text = newNote);
    }
  }

  /// Source cross-reference IDs (`SOUR` pointers).
  List<String> get sourceIds => record.childPointers('SOUR');

  /// Optional start offset in the source text (excluded from equality).
  int? get start => record.start;

  /// Optional stop offset in the source text (excluded from equality).
  int? get stop => record.stop;

  GedcomEvent? _firstEvent(String tag) {
    final child = record.firstChild(tag);
    return child == null ? null : GedcomEvent(child);
  }

  @override
  String toString() => 'Family @$id@';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is GedcomFamily && other.record == record;

  @override
  int get hashCode => record.hashCode;
}

/// A typed view over a GEDCOM source (`0 @S...@ SOUR`) record.
final class GedcomSource {
  /// Wraps a `SOUR` [record].
  const new(this.record);

  /// The underlying lossless [GedcomRecord].
  final GedcomRecord record;

  /// Cross-reference identifier without `@`.
  String get id => record.xref ?? '';

  /// Title (`TITL`) of the source.
  String? get title => record.childText('TITL');

  set title(String? value) => record.setChildText('TITL', _clean(value));

  /// Author (`AUTH`) of the source.
  String? get author => record.childText('AUTH');

  set author(String? value) => record.setChildText('AUTH', _clean(value));

  /// Publication facts (`PUBL`).
  String? get publication => record.childText('PUBL');

  set publication(String? value) => record.setChildText('PUBL', _clean(value));

  /// Short abbreviation (`ABBR`).
  String? get abbreviation => record.childText('ABBR');

  set abbreviation(String? value) => record.setChildText('ABBR', _clean(value));

  /// Repository pointer (`REPO`).
  String? get repositoryId => record.childPointer('REPO');

  set repositoryId(String? value) => record.setChildPointer('REPO', value);

  /// Transcribed source text (`TEXT`).
  String? get text => record.childText('TEXT');

  set text(String? value) => record.setChildText('TEXT', value);

  /// Optional start offset in the source text (excluded from equality).
  int? get start => record.start;

  /// Optional stop offset in the source text (excluded from equality).
  int? get stop => record.stop;

  @override
  String toString() => title ?? abbreviation ?? '@$id@';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is GedcomSource && other.record == record;

  @override
  int get hashCode => record.hashCode;
}

/// A typed view over a top-level GEDCOM note (`0 @N...@ NOTE`) record.
final class GedcomNote {
  /// Wraps a `NOTE` [record].
  const new(this.record);

  /// The underlying lossless [GedcomRecord].
  final GedcomRecord record;

  /// Cross-reference identifier without `@`.
  String get id => record.xref ?? '';

  /// Full resolved text (combining `CONT` and `CONC` children).
  String get text => record.text ?? '';

  set text(String value) => record.text = value;

  /// Optional start offset in the source text (excluded from equality).
  int? get start => record.start;

  /// Optional stop offset in the source text (excluded from equality).
  int? get stop => record.stop;

  @override
  String toString() => text;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is GedcomNote && other.record == record;

  @override
  int get hashCode => record.hashCode;
}

/// A typed view over a GEDCOM repository (`0 @R...@ REPO`) record.
final class GedcomRepository {
  /// Wraps a `REPO` [record].
  const new(this.record);

  /// The underlying lossless [GedcomRecord].
  final GedcomRecord record;

  /// Cross-reference identifier without `@`.
  String get id => record.xref ?? '';

  /// Repository name (`NAME`).
  String? get name => record.childText('NAME');

  set name(String? value) => record.setChildText('NAME', _clean(value));

  /// Repository address (`ADDR`).
  String? get address => record.childText('ADDR');

  set address(String? value) => record.setChildText('ADDR', _clean(value));

  /// Optional start offset in the source text (excluded from equality).
  int? get start => record.start;

  /// Optional stop offset in the source text (excluded from equality).
  int? get stop => record.stop;

  @override
  String toString() => name ?? '@$id@';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GedcomRepository && other.record == record;

  @override
  int get hashCode => record.hashCode;
}

/// A typed view over a GEDCOM multimedia object (`0 @M...@ OBJE`) record.
final class GedcomMedia {
  /// Wraps an `OBJE` [record].
  const new(this.record);

  /// The underlying lossless [GedcomRecord].
  final GedcomRecord record;

  /// Cross-reference identifier without `@`.
  String get id => record.xref ?? '';

  /// File path or URL (`FILE`).
  String? get file => record.childText('FILE');

  set file(String? value) => record.setChildText('FILE', _clean(value));

  /// Media format (`FORM`, nested under `FILE` or directly under `OBJE`).
  String? get format =>
      record.firstChild('FILE')?.childText('FORM') ?? record.childText('FORM');

  /// Title (`TITL`, nested under `FILE` or directly under `OBJE`).
  String? get title =>
      record.firstChild('FILE')?.childText('TITL') ?? record.childText('TITL');

  /// Optional start offset in the source text (excluded from equality).
  int? get start => record.start;

  /// Optional stop offset in the source text (excluded from equality).
  int? get stop => record.stop;

  @override
  String toString() => title ?? file ?? '@$id@';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is GedcomMedia && other.record == record;

  @override
  int get hashCode => record.hashCode;
}

/// A typed view over a GEDCOM submitter (`0 @SUBM...@ SUBM`) record.
final class GedcomSubmitter {
  /// Wraps a `SUBM` [record].
  const new(this.record);

  /// The underlying lossless [GedcomRecord].
  final GedcomRecord record;

  /// Cross-reference identifier without `@`.
  String get id => record.xref ?? '';

  /// Submitter name (`NAME`).
  String? get name => record.childText('NAME');

  set name(String? value) => record.setChildText('NAME', _clean(value));

  /// Submitter address (`ADDR`).
  String? get address => record.childText('ADDR');

  /// Language preference (`LANG`).
  String? get language => record.childText('LANG');

  /// Optional start offset in the source text (excluded from equality).
  int? get start => record.start;

  /// Optional stop offset in the source text (excluded from equality).
  int? get stop => record.stop;

  @override
  String toString() => name ?? '@$id@';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GedcomSubmitter && other.record == record;

  @override
  int get hashCode => record.hashCode;
}

/// A typed view over the GEDCOM file header (`0 HEAD`) record.
final class GedcomHeader {
  /// Wraps a `HEAD` [record].
  const new(this.record);

  /// The underlying lossless [GedcomRecord].
  final GedcomRecord record;

  /// GEDCOM specification version (`GEDC/VERS`, e.g. `'5.5.1'` or `'7.0'`).
  String? get gedcomVersion => record.firstChild('GEDC')?.childText('VERS');

  /// GEDCOM form (`GEDC/FORM`, e.g. `'LINEAGE-LINKED'`).
  String? get gedcomForm => record.firstChild('GEDC')?.childText('FORM');

  /// Character encoding (`CHAR`, e.g. `'UTF-8'`, `'ANSEL'`, `'ASCII'`).
  String? get charset => record.childText('CHAR');

  /// Producing software identifier (`SOUR`).
  String? get sourceSystem => record.childText('SOUR');

  /// Producing software display name (`SOUR/NAME`).
  String? get sourceName => record.firstChild('SOUR')?.childText('NAME');

  /// Producing software version (`SOUR/VERS`).
  String? get sourceVersion => record.firstChild('SOUR')?.childText('VERS');

  /// Transmission date (`DATE`).
  String? get date => record.childText('DATE');

  /// Submitter pointer (`SUBM`).
  String? get submitterId => record.childPointer('SUBM');

  /// Primary language (`LANG`).
  String? get language => record.childText('LANG');

  /// File name (`FILE`).
  String? get fileName => record.childText('FILE');

  /// Optional start offset in the source text (excluded from equality).
  int? get start => record.start;

  /// Optional stop offset in the source text (excluded from equality).
  int? get stop => record.stop;

  @override
  String toString() =>
      'HEAD (GEDCOM ${gedcomVersion ?? 'unknown'}, ${charset ?? 'unknown'})';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is GedcomHeader && other.record == record;

  @override
  int get hashCode => record.hashCode;
}

String? _clean(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}
