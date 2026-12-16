import 'dart:js_interop';
import 'dart:math' as math;

import 'package:more/graph.dart';
import 'package:petitparser/petitparser.dart';
import 'package:petitparser_examples/gedcom.dart';
import 'package:web/web.dart';

import '../shared/shared.dart';

// --- DOM References ---

final input = document.querySelector('#input') as HTMLTextAreaElement;
final editorHighlight =
    document.querySelector('#editor-highlight') as HTMLElement;
final editorBreadcrumb =
    document.querySelector('#editor-breadcrumb') as HTMLElement;
final pointerJump = document.querySelector('#pointer-jump') as HTMLElement;
final stats = document.querySelector('#stats') as HTMLElement;
final parseError = document.querySelector('#parse-error') as HTMLElement;

final btnAda = document.querySelector('#btn-ada') as HTMLButtonElement;
final btnTudor = document.querySelector('#btn-tudor') as HTMLButtonElement;
final btnStarter = document.querySelector('#btn-starter') as HTMLButtonElement;
final btnEmpty = document.querySelector('#btn-empty') as HTMLButtonElement;
final fileImport = document.querySelector('#file-import') as HTMLInputElement;
final btnExport = document.querySelector('#btn-export') as HTMLButtonElement;

final selectScope =
    document.querySelector('#select-scope') as HTMLSelectElement;
final selectLayout =
    document.querySelector('#select-layout') as HTMLSelectElement;
final selectOrientation =
    document.querySelector('#select-orientation') as HTMLSelectElement;
final btnZoomOut = document.querySelector('#btn-zoom-out') as HTMLButtonElement;
final btnFit = document.querySelector('#btn-fit') as HTMLButtonElement;
final btnZoomIn = document.querySelector('#btn-zoom-in') as HTMLButtonElement;
final btnAddParent =
    document.querySelector('#btn-add-parent') as HTMLButtonElement;
final btnAddSpouse =
    document.querySelector('#btn-add-spouse') as HTMLButtonElement;
final btnAddChild =
    document.querySelector('#btn-add-child') as HTMLButtonElement;
final btnNewPerson =
    document.querySelector('#btn-new-person') as HTMLButtonElement;

final treeCanvas = document.querySelector('#tree-canvas') as HTMLElement;
final treeInfo = document.querySelector('#tree-info') as HTMLElement;
final panelInspector =
    document.querySelector('#panel-inspector') as HTMLElement;
final directorySearch =
    document.querySelector('#directory-search') as HTMLInputElement;
final directoryContent =
    document.querySelector('#directory-content') as HTMLElement;
final diagnosticsPanel =
    document.querySelector('#diagnostics-panel') as HTMLElement;
final astPanel = document.querySelector('#ast-panel') as HTMLElement;

// --- Constants & Presets ---

const highlighter = GedcomHighlighter();

const presets = <String, String>{
  'ada': '''0 HEAD
1 SOUR PETITPARSER_GEDCOM
2 NAME PetitParser GEDCOM Showcase
2 VERS 1.0
1 GEDC
2 VERS 5.5.1
2 FORM LINEAGE-LINKED
1 CHAR UTF-8
1 SUBM @SUBM1@
0 @SUBM1@ SUBM
1 NAME Genealogy Demo Archive
0 @I1@ INDI
1 NAME John "Mad Jack" /Byron/
1 SEX M
1 BIRT
2 DATE 7 FEB 1756
2 PLAC Plymouth, Devon, England
1 DEAT
2 DATE 2 AUG 1791
2 PLAC Valenciennes, France
1 FAMS @F1@
0 @I2@ INDI
1 NAME Catherine /Gordon/
1 SEX F
1 BIRT
2 DATE ABT 1765
2 PLAC Aberdeenshire, Scotland
1 DEAT
2 DATE 1 AUG 1811
2 PLAC Newstead Abbey, England
1 FAMS @F1@
0 @I3@ INDI
1 NAME George Gordon /Byron/
2 NPFX Lord
1 SEX M
1 BIRT
2 DATE 22 JAN 1788
2 PLAC London, England
1 DEAT
2 DATE 19 APR 1824
2 PLAC Missolonghi, Greece
1 OCCU Romantic Poet
1 FAMC @F1@
1 FAMS @F2@
1 _UID byron-1788
0 @I4@ INDI
1 NAME Anne Isabella /Milbanke/
1 SEX F
1 BIRT
2 DATE 17 MAY 1792
2 PLAC Elemore Hall, Durham, England
1 DEAT
2 DATE 16 MAY 1860
2 PLAC London, England
1 OCCU Mathematician & Social Reformer
1 FAMS @F2@
0 @I5@ INDI
1 NAME Augusta Ada /Byron/ Countess of Lovelace
2 GIVN Augusta Ada
2 SURN Byron
2 NSFX Countess of Lovelace
1 SEX F
1 BIRT
2 DATE 10 DEC 1815
2 PLAC London, England
1 DEAT
2 DATE 27 NOV 1852
2 PLAC Marylebone, London, England
1 OCCU Mathematician & Writer
1 FAMC @F2@
1 FAMS @F3@
1 SOUR @S1@
1 NOTE Recognized as the first computer programmer for her
2 CONC  extensive notes on Charles Babbage's Analytical Engine.
2 CONT Her Note G published an algorithm to compute Bernoulli numbers.
0 @I6@ INDI
1 NAME William /King-Noel/ 1st Earl of Lovelace
1 SEX M
1 BIRT
2 DATE 21 FEB 1805
2 PLAC London, England
1 DEAT
2 DATE 29 DEC 1893
2 PLAC Ockham Park, Surrey, England
1 OCCU Diplomat & Scientist
1 FAMS @F3@
0 @I7@ INDI
1 NAME Byron /King-Noel/
1 SEX M
1 BIRT
2 DATE 12 MAY 1836
1 DEAT
2 DATE 1 SEP 1862
1 FAMC @F3@
0 @I8@ INDI
1 NAME Anne Isabella /Blunt/
1 SEX F
1 BIRT
2 DATE 22 SEP 1837
2 PLAC London, England
1 DEAT
2 DATE 15 DEC 1917
2 PLAC Cairo, Egypt
1 OCCU Co-founder of Crabbet Arabian Stud
1 FAMC @F3@
0 @I9@ INDI
1 NAME Ralph Gordon /King-Milbanke/
1 SEX M
1 BIRT
2 DATE 2 JUL 1839
1 DEAT
2 DATE 28 AUG 1906
1 FAMC @F3@
0 @F1@ FAM
1 HUSB @I1@
1 WIFE @I2@
1 CHIL @I3@
1 MARR
2 DATE 13 MAY 1785
2 PLAC Bath, Somerset, England
0 @F2@ FAM
1 HUSB @I3@
1 WIFE @I4@
1 CHIL @I5@
1 MARR
2 DATE 2 JAN 1815
2 PLAC Seaham, Durham, England
0 @F3@ FAM
1 HUSB @I6@
1 WIFE @I5@
1 CHIL @I7@
1 CHIL @I8@
1 CHIL @I9@
1 MARR
2 DATE 8 JUL 1835
2 PLAC Fordhook, Ealing, England
0 @S1@ SOUR
1 TITL Sketch of the Analytical Engine Invented by Charles Babbage
1 AUTH L. F. Menabrea (translated & annotated by A. A. Lovelace)
1 PUBL Scientific Memoirs, Vol. 3, 1843
0 TRLR''',
  'tudor': '''0 HEAD
1 SOUR PETITPARSER_GEDCOM
1 GEDC
2 VERS 5.5.1
2 FORM LINEAGE-LINKED
1 CHAR UTF-8
0 @I1@ INDI
1 NAME Henry VII /Tudor/
1 SEX M
1 BIRT
2 DATE 28 JAN 1457
2 PLAC Pembroke Castle, Wales
1 DEAT
2 DATE 21 APR 1509
2 PLAC Richmond Palace, England
1 OCCU King of England
1 FAMS @F1@
0 @I2@ INDI
1 NAME Elizabeth /of York/
1 SEX F
1 BIRT
2 DATE 11 FEB 1466
1 DEAT
2 DATE 11 FEB 1503
1 FAMS @F1@
0 @I3@ INDI
1 NAME Arthur /Tudor/
1 SEX M
1 BIRT
2 DATE 20 SEP 1486
1 DEAT
2 DATE 2 APR 1502
1 FAMC @F1@
0 @I4@ INDI
1 NAME Margaret /Tudor/
1 SEX F
1 BIRT
2 DATE 28 NOV 1489
1 DEAT
2 DATE 18 OCT 1541
1 FAMC @F1@
1 FAMS @F5@
0 @I5@ INDI
1 NAME Henry VIII /Tudor/
1 SEX M
1 BIRT
2 DATE 28 JUN 1491
2 PLAC Greenwich Palace, England
1 DEAT
2 DATE 28 JAN 1547
2 PLAC Whitehall Palace, England
1 OCCU King of England
1 FAMC @F1@
1 FAMS @F2@
1 FAMS @F3@
1 FAMS @F4@
0 @I6@ INDI
1 NAME Catherine /of Aragon/
1 SEX F
1 BIRT
2 DATE 16 DEC 1485
1 DEAT
2 DATE 7 JAN 1536
1 FAMS @F2@
0 @I7@ INDI
1 NAME Anne /Boleyn/
1 SEX F
1 BIRT
2 DATE ABT 1501
1 DEAT
2 DATE 19 MAY 1536
1 FAMS @F3@
0 @I8@ INDI
1 NAME Jane /Seymour/
1 SEX F
1 BIRT
2 DATE ABT 1508
1 DEAT
2 DATE 24 OCT 1537
1 FAMS @F4@
0 @I9@ INDI
1 NAME Mary I /Tudor/
1 SEX F
1 BIRT
2 DATE 18 FEB 1516
1 DEAT
2 DATE 17 NOV 1558
1 OCCU Queen of England
1 FAMC @F2@
0 @I10@ INDI
1 NAME Elizabeth I /Tudor/
1 SEX F
1 BIRT
2 DATE 7 SEP 1533
2 PLAC Greenwich Palace, England
1 DEAT
2 DATE 24 MAR 1603
2 PLAC Richmond Palace, England
1 OCCU Queen of England
1 FAMC @F3@
0 @I11@ INDI
1 NAME Edward VI /Tudor/
1 SEX M
1 BIRT
2 DATE 12 OCT 1537
1 DEAT
2 DATE 6 JUL 1553
1 OCCU King of England
1 FAMC @F4@
0 @I12@ INDI
1 NAME James IV /Stewart/
1 SEX M
1 BIRT
2 DATE 17 MAR 1473
1 DEAT
2 DATE 9 SEP 1513
1 OCCU King of Scots
1 FAMS @F5@
0 @I13@ INDI
1 NAME James V /Stewart/
1 SEX M
1 BIRT
2 DATE 10 APR 1512
1 DEAT
2 DATE 14 DEC 1542
1 FAMC @F5@
0 @F1@ FAM
1 HUSB @I1@
1 WIFE @I2@
1 CHIL @I3@
1 CHIL @I4@
1 CHIL @I5@
1 MARR
2 DATE 18 JAN 1486
0 @F2@ FAM
1 HUSB @I5@
1 WIFE @I6@
1 CHIL @I9@
1 MARR
2 DATE 11 JUN 1509
0 @F3@ FAM
1 HUSB @I5@
1 WIFE @I7@
1 CHIL @I10@
1 MARR
2 DATE 25 JAN 1533
0 @F4@ FAM
1 HUSB @I5@
1 WIFE @I8@
1 CHIL @I11@
1 MARR
2 DATE 30 MAY 1536
0 @F5@ FAM
1 HUSB @I12@
1 WIFE @I4@
1 CHIL @I13@
1 MARR
2 DATE 8 AUG 1503
0 TRLR''',
  'starter': '''0 HEAD
1 SOUR PETITPARSER_GEDCOM
1 GEDC
2 VERS 5.5.1
2 FORM LINEAGE-LINKED
1 CHAR UTF-8
0 @I1@ INDI
1 NAME Alex /Morgan/
1 SEX M
1 BIRT
2 DATE 14 MAR 1952
2 PLAC Zurich, Switzerland
1 FAMS @F1@
0 @I2@ INDI
1 NAME Clara /Keller/
1 SEX F
1 BIRT
2 DATE 8 AUG 1955
2 PLAC Basel, Switzerland
1 FAMS @F1@
0 @I3@ INDI
1 NAME Elena /Morgan/
1 SEX F
1 BIRT
2 DATE 21 JUN 1984
2 PLAC Bern, Switzerland
1 FAMC @F1@
1 FAMS @F2@
0 @I4@ INDI
1 NAME Lukas /Weber/
1 SEX M
1 BIRT
2 DATE 3 NOV 1983
2 PLAC Geneva, Switzerland
1 FAMS @F2@
0 @I5@ INDI
1 NAME Noah /Weber/
1 SEX M
1 BIRT
2 DATE 19 APR 2014
2 PLAC Zurich, Switzerland
1 FAMC @F2@
0 @F1@ FAM
1 HUSB @I1@
1 WIFE @I2@
1 CHIL @I3@
1 MARR
2 DATE 12 SEP 1980
0 @F2@ FAM
1 HUSB @I4@
1 WIFE @I3@
1 CHIL @I5@
1 MARR
2 DATE 4 MAY 2012
0 TRLR''',
  'empty': '''0 HEAD
1 SOUR PETITPARSER_GEDCOM
1 GEDC
2 VERS 5.5.1
2 FORM LINEAGE-LINKED
1 CHAR UTF-8
0 @I1@ INDI
1 NAME First /Person/
1 SEX U
0 TRLR''',
};

// --- Application State ---

GedcomDocument currentDoc = GedcomDocument.empty();
String? selectedPersonId;
String? activeRecordXref;
int? activeRecordIndex;
GedcomGraphLayout? currentGraphLayout;
bool needsTreeFit = false;

// SVG pan/zoom state
double viewScale = 1.0;
double viewTx = 24.0;
double viewTy = 24.0;
bool isDragging = false;
double dragStartX = 0.0;
double dragStartY = 0.0;
double dragOriginTx = 0.0;
double dragOriginTy = 0.0;
bool didDragMove = false;

// --- Helpers ---

GedcomIndividual? get selectedPerson {
  if (selectedPersonId != null) {
    final match = currentDoc.individualById(selectedPersonId!);
    if (match != null) return match;
  }
  return currentDoc.individuals.firstOrNull;
}

GedcomRecord? get activeRecord {
  if (activeRecordXref != null) {
    final rec = currentDoc.recordByXref(activeRecordXref!);
    if (rec != null) return rec;
  }
  if (activeRecordIndex != null &&
      activeRecordIndex! >= 0 &&
      activeRecordIndex! < currentDoc.records.length) {
    return currentDoc.records[activeRecordIndex!];
  }
  return selectedPerson?.record;
}

String describePersonId(String id) {
  if (id == 'VOID') return 'Unknown';
  return currentDoc.individualById(id)?.displayName ?? '@$id@';
}

String describeRecord(GedcomRecord record) {
  final tag = record.tag.toUpperCase();
  if (tag == 'INDI') {
    return GedcomIndividual(record).displayName;
  }
  if (tag == 'FAM') {
    final fam = GedcomFamily(record);
    final names = [for (final id in fam.spouseIds) describePersonId(id)];
    return names.isEmpty ? 'Family @${fam.id}@' : names.join(' & ');
  }
  if (tag == 'SOUR') {
    return GedcomSource(record).title ?? 'Source @${record.xref}@';
  }
  if (tag == 'NOTE') {
    final text = GedcomNote(record).text.replaceAll('\n', ' ');
    return text.length > 36 ? '${text.substring(0, 36)}…' : text;
  }
  return record.xref != null ? '@${record.xref}@ $tag' : tag;
}

// --- Parsing, Highlighting & Sync ---

void updateEditorHighlight() {
  final source = input.value;
  final active = activeRecord;
  var html = highlighter.highlight(
    currentDoc,
    source,
    activeStart: active?.start,
    activeStop: active?.stop,
  );
  if (source.endsWith('\n')) {
    html += ' ';
  }
  editorHighlight.innerHTML = html.toJS;
}

void parseAndRender({bool fitTree = false}) {
  final source = input.value;
  final watch = Stopwatch()..start();
  final result = gedcomParser.parse(source);
  final parseMicros = watch.elapsedMicroseconds;

  if (result is Failure) {
    editorHighlight.textContent = source;
    stats.innerHTML =
        'Parse failed after <span>$parseMicros &micro;s</span>.'.toJS;
    parseError.style.display = 'block';
    parseError.textContent =
        'Syntax error: ${result.message} at ${result.toPositionString()}';
    return;
  }

  parseError.style.display = 'none';
  currentDoc = result.value;

  // Keep selectedPersonId valid.
  if (selectedPersonId == null ||
      currentDoc.individualById(selectedPersonId!) == null) {
    selectedPersonId = currentDoc.individuals.firstOrNull?.id;
  }
  if (activeRecordXref != null &&
      currentDoc.recordByXref(activeRecordXref!) == null) {
    activeRecordXref = selectedPersonId;
  }
  if (activeRecordXref == null && activeRecordIndex == null) {
    activeRecordXref = selectedPersonId;
  }
  if (activeRecordIndex != null &&
      activeRecordIndex! >= currentDoc.records.length) {
    activeRecordIndex = null;
  }

  final diagnostics = currentDoc.validate();
  final diagBadge = diagnostics.isEmpty
      ? '<span>0</span> issues'
      : '<span style="color:#a61717;">${diagnostics.length}</span> issue${diagnostics.length == 1 ? '' : 's'}';
  stats.innerHTML =
      'Parsed <span>${currentDoc.individuals.length}</span> individuals, '
              '<span>${currentDoc.families.length}</span> families, '
              '<span>${currentDoc.records.length}</span> records in '
              '<span>$parseMicros &micro;s</span> ($diagBadge).'
          .toJS;

  updateEditorHighlight();
  updateEditorNavigation();
  renderFamilyTree(fit: fitTree);
  renderInspector();
  renderDirectory();
  renderRecordsAndDiagnostics(diagnostics);
}

void commitDocumentMutation({String? selectPerson, bool fitTree = false}) {
  if (selectPerson != null) {
    selectedPersonId = selectPerson;
    activeRecordXref = selectPerson;
    activeRecordIndex = null;
  }
  final scrollTop = input.scrollTop;
  final scrollLeft = input.scrollLeft;
  input.value = currentDoc.toGedcom();
  parseAndRender(fitTree: fitTree);
  if (selectPerson != null) {
    final rec = currentDoc.recordByXref(selectPerson);
    if (rec != null) {
      scrollEditorToRecord(rec, focusEditor: false);
      return;
    }
  }
  input.scrollTop = scrollTop;
  input.scrollLeft = scrollLeft;
  editorHighlight.scrollTop = scrollTop;
  editorHighlight.scrollLeft = scrollLeft;
}

// --- Editor Click Navigation ---

void scrollEditorToRecord(GedcomRecord record, {bool focusEditor = false}) {
  final start = record.start;
  if (start == null) return;
  final source = input.value;
  final clampedStart = start.clamp(0, source.length);
  final clampedStop = (record.lineStop ?? record.stop ?? clampedStart).clamp(
    clampedStart,
    source.length,
  );

  // Estimate line number to scroll cleanly into view.
  var lineNumber = 0;
  for (var i = 0; i < clampedStart; i++) {
    if (source.codeUnitAt(i) == 0x0A) lineNumber++;
  }
  const lineHeight = 21.0;
  final targetScroll = math.max(0.0, lineNumber * lineHeight - 60.0);

  if (focusEditor) {
    input.focus();
  }
  input.setSelectionRange(clampedStart, clampedStop);
  input.scrollTop = targetScroll;
  input.scrollLeft = 0;
  editorHighlight.scrollTop = input.scrollTop;
  editorHighlight.scrollLeft = input.scrollLeft;
  updateEditorHighlight();
  updateEditorNavigation();
}

void navigateToXref(String xref, {bool scrollEditor = true}) {
  final record = currentDoc.recordByXref(xref);
  if (record == null) return;
  activeRecordXref = record.xref;
  activeRecordIndex = null;
  if (record.tag.toUpperCase() == 'INDI') {
    selectedPersonId = record.xref;
  } else if (record.tag.toUpperCase() == 'FAM') {
    final fam = GedcomFamily(record);
    final firstSpouse = fam.spouseIds.firstOrNull;
    if (firstSpouse != null && currentDoc.individualById(firstSpouse) != null) {
      selectedPersonId = firstSpouse;
    }
  }
  updateEditorHighlight();
  updateEditorNavigation();
  renderFamilyTree(fit: false);
  renderInspector();
  renderDirectory();
  if (scrollEditor) {
    scrollEditorToRecord(record, focusEditor: false);
  }
}

void updateEditorNavigation() {
  final source = input.value;
  final offset = input.selectionStart;

  final topRecord = currentDoc.topLevelRecordAtOffset(offset);
  final deepRecord = currentDoc.recordAtOffset(offset);

  if (topRecord != null) {
    final topLabel = topRecord.xref != null
        ? '@${topRecord.xref}@ ${topRecord.tag} (${describeRecord(topRecord)})'
        : topRecord.tag;
    final subLabel = (deepRecord != null && deepRecord != topRecord)
        ? ' › ${deepRecord.tag}'
        : '';
    editorBreadcrumb.innerHTML =
        '<strong>${escapeHtml(topLabel)}</strong>${escapeHtml(subLabel)}'.toJS;
  } else {
    editorBreadcrumb.textContent =
        'Click any line to inspect or Cmd/Ctrl+Click a @POINTER@ to jump.';
  }

  final pointerSpan = highlighter.pointerAtOffset(currentDoc, source, offset);
  pointerJump.textContent = '';
  if (pointerSpan != null && !pointerSpan.isDefinition) {
    final target = currentDoc.recordByXref(pointerSpan.targetId);
    if (target != null) {
      final btn = document.createElement('button') as HTMLButtonElement;
      btn.type = 'button';
      btn.className = 'jump-pill';
      btn.textContent =
          'Jump to @${pointerSpan.targetId}@ (${describeRecord(target)}) ↗';
      btn.onClick.listen((_) => navigateToXref(pointerSpan.targetId));
      pointerJump.append(btn);
      return;
    }
  }
  final hint = document.createElement('span') as HTMLSpanElement;
  hint.className = 'nav-hint';
  hint.textContent = 'Tip: Cmd/Ctrl+Click any @ID@ pointer to jump';
  pointerJump.append(hint);
}

void syncActiveRecordFromCursor() {
  final offset = input.selectionStart;
  final topRecord = currentDoc.topLevelRecordAtOffset(offset);
  if (topRecord != null) {
    if (topRecord.xref != null) {
      final changed =
          activeRecordXref != topRecord.xref || activeRecordIndex != null;
      activeRecordXref = topRecord.xref;
      activeRecordIndex = null;
      if (topRecord.tag.toUpperCase() == 'INDI' &&
          selectedPersonId != topRecord.xref) {
        selectedPersonId = topRecord.xref;
        renderFamilyTree(fit: false);
        renderInspector();
        renderDirectory();
      } else if (changed) {
        renderDirectory();
      }
      if (changed) updateEditorHighlight();
    } else {
      final idx = currentDoc.records.indexOf(topRecord);
      final changed = activeRecordXref != null || activeRecordIndex != idx;
      activeRecordXref = null;
      activeRecordIndex = idx >= 0 ? idx : null;
      if (changed) {
        updateEditorHighlight();
        renderDirectory();
      }
    }
  }
  updateEditorNavigation();
}

void handleEditorClick(MouseEvent event) {
  final source = input.value;
  final offset = input.selectionStart;

  // Cmd/Ctrl/Alt + Click on a pointer jumps directly to its target record!
  if (event.metaKey || event.ctrlKey || event.altKey) {
    final span = highlighter.pointerAtOffset(currentDoc, source, offset);
    if (span != null && !span.isDefinition) {
      final target = currentDoc.recordByXref(span.targetId);
      if (target != null) {
        event.preventDefault();
        navigateToXref(span.targetId, scrollEditor: true);
        return;
      }
    }
  }

  // Regular click syncs active record & person selection without moving cursor.
  syncActiveRecordFromCursor();
}

// --- Tab 1: Family Tree SVG Rendering (powered by package:more/graph.dart) ---

GedcomLayoutStrategy get currentLayoutStrategy => switch (selectLayout.value) {
  'tree' => GedcomLayoutStrategy.tree,
  'radial' => GedcomLayoutStrategy.radial,
  _ => GedcomLayoutStrategy.layered,
};

LayoutOrientation get currentOrientation => selectOrientation.value == 'ltr'
    ? LayoutOrientation.leftToRight
    : LayoutOrientation.topToBottom;

void applySvgTransform() {
  final viewport = treeCanvas.querySelector('#tree-viewport');
  if (viewport != null) {
    viewport.setAttribute(
      'transform',
      'translate(${viewTx.toStringAsFixed(1)}, ${viewTy.toStringAsFixed(1)}) scale(${viewScale.toStringAsFixed(3)})',
    );
  }
}

void fitTreeToCanvas() {
  final layout = currentGraphLayout?.layout;
  if (layout == null || layout.positions.isEmpty) return;

  final rect = treeCanvas.getBoundingClientRect();
  if (rect.width <= 0 || rect.height <= 0) {
    needsTreeFit = true;
    return;
  }
  needsTreeFit = false;
  final canvasW = rect.width;
  final canvasH = rect.height;
  final bounds = layout.bounds;
  const padding = 36.0;

  final sx = (canvasW - 2 * padding) / math.max(bounds.width, 1.0);
  final sy = (canvasH - 2 * padding) / math.max(bounds.height, 1.0);
  viewScale = math.min(1.15, math.max(0.25, math.min(sx, sy)));
  viewTx = (canvasW - bounds.width * viewScale) / 2.0 - bounds.minX * viewScale;
  viewTy =
      (canvasH - bounds.height * viewScale) / 2.0 - bounds.minY * viewScale;
  applySvgTransform();
}

void zoomCanvasBy(double factor) {
  final rect = treeCanvas.getBoundingClientRect();
  final centerX = (rect.width > 0 ? rect.width : 900.0) / 2.0;
  final centerY = (rect.height > 0 ? rect.height : 520.0) / 2.0;
  final nextScale = (viewScale * factor).clamp(0.2, 3.0);
  final ratio = nextScale / viewScale;
  viewTx = centerX - (centerX - viewTx) * ratio;
  viewTy = centerY - (centerY - viewTy) * ratio;
  viewScale = nextScale;
  applySvgTransform();
}

String _sexColor(GedcomSex sex) => switch (sex) {
  GedcomSex.male => '#0e5f8e',
  GedcomSex.female => '#be185d',
  GedcomSex.nonBinary => '#7c3aed',
  GedcomSex.unknown => '#64748b',
};

String _truncate(String text, int maxChars) =>
    text.length <= maxChars ? text : '${text.substring(0, maxChars - 1)}…';

String _edgePath(
  LayoutPoint start,
  LayoutPoint end,
  List<LayoutPoint>? route,
  LayoutOrientation orientation,
  GedcomLayoutStrategy strategy,
) {
  if (strategy == GedcomLayoutStrategy.radial) {
    return 'M ${start.x.toStringAsFixed(1)} ${start.y.toStringAsFixed(1)} '
        'L ${end.x.toStringAsFixed(1)} ${end.y.toStringAsFixed(1)}';
  }
  if (route != null && route.isNotEmpty) {
    final pts = [start, ...route, end];
    final buf = StringBuffer(
      'M ${pts.first.x.toStringAsFixed(1)} ${pts.first.y.toStringAsFixed(1)}',
    );
    for (var i = 1; i < pts.length; i++) {
      buf.write(
        ' L ${pts[i].x.toStringAsFixed(1)} ${pts[i].y.toStringAsFixed(1)}',
      );
    }
    return buf.toString();
  }
  if (orientation == LayoutOrientation.leftToRight) {
    final midX = (start.x + end.x) / 2.0;
    return 'M ${start.x.toStringAsFixed(1)} ${start.y.toStringAsFixed(1)} '
        'C ${midX.toStringAsFixed(1)} ${start.y.toStringAsFixed(1)}, '
        '${midX.toStringAsFixed(1)} ${end.y.toStringAsFixed(1)}, '
        '${end.x.toStringAsFixed(1)} ${end.y.toStringAsFixed(1)}';
  }
  final midY = (start.y + end.y) / 2.0;
  return 'M ${start.x.toStringAsFixed(1)} ${start.y.toStringAsFixed(1)} '
      'C ${start.x.toStringAsFixed(1)} ${midY.toStringAsFixed(1)}, '
      '${end.x.toStringAsFixed(1)} ${midY.toStringAsFixed(1)}, '
      '${end.x.toStringAsFixed(1)} ${end.y.toStringAsFixed(1)}';
}

void renderFamilyTree({bool fit = false}) {
  final focus = selectedPerson;
  final fullDocument = selectScope.value == 'full' || focus == null;
  final strategy = currentLayoutStrategy;
  final orientation = currentOrientation;

  selectOrientation.disabled = strategy == GedcomLayoutStrategy.radial;

  final watch = Stopwatch()..start();
  final graphLayout = GedcomGraphLayout.compute(
    currentDoc,
    focus: focus,
    fullDocument: fullDocument,
    strategy: strategy,
    orientation: orientation,
  );
  final layoutMicros = watch.elapsedMicroseconds;
  currentGraphLayout = graphLayout;

  if (graphLayout.graph.vertices.isEmpty) {
    treeCanvas.innerHTML = '<div class="tree-empty">No individuals to display. Click "+ New Person" to begin.</div>'
        .toJS;
    treeInfo.textContent = '';
    return;
  }

  final positions = graphLayout.layout.positions;
  final edgeRoutes = graphLayout.layout.edgeRoutes;
  final sizes = graphLayout.layout.vertexSizes ?? const {};

  final svg = StringBuffer()
    ..write('<svg xmlns="http://www.w3.org/2000/svg">')
    ..write('<g id="tree-viewport">');

  // 1. Edges
  for (final edge in graphLayout.graph.edges) {
    final p1 = positions[edge.source];
    final p2 = positions[edge.target];
    if (p1 == null || p2 == null) continue;

    final s1 =
        sizes[edge.source] ?? GedcomGraphLayout.defaultSizeOf(edge.source);
    final s2 =
        sizes[edge.target] ?? GedcomGraphLayout.defaultSizeOf(edge.target);

    final LayoutPoint start;
    final LayoutPoint end;
    if (strategy == GedcomLayoutStrategy.radial) {
      start = p1;
      end = p2;
    } else if (orientation == LayoutOrientation.leftToRight) {
      final forward = p2.x >= p1.x;
      start = LayoutPoint(
        forward ? p1.x + s1.width / 2.0 : p1.x - s1.width / 2.0,
        p1.y,
      );
      end = LayoutPoint(
        forward ? p2.x - s2.width / 2.0 : p2.x + s2.width / 2.0,
        p2.y,
      );
    } else {
      final forward = p2.y >= p1.y;
      start = LayoutPoint(
        p1.x,
        forward ? p1.y + s1.height / 2.0 : p1.y - s1.height / 2.0,
      );
      end = LayoutPoint(
        p2.x,
        forward ? p2.y - s2.height / 2.0 : p2.y + s2.height / 2.0,
      );
    }

    final route = edgeRoutes[(edge.source, edge.target)];
    final pathD = _edgePath(start, end, route, orientation, strategy);
    final isSpouse = edge.value == GedcomGraphEdge.spouse;
    final stroke = isSpouse ? '#d97706' : '#64748b';
    final dash = isSpouse ? ' stroke-dasharray="5,3"' : '';
    svg.write(
      '<path d="$pathD" fill="none" stroke="$stroke" stroke-width="1.8"$dash opacity="0.85"/>',
    );
  }

  // 2. Family union junction nodes
  for (final node in graphLayout.graph.vertices.whereType<FamilyGraphNode>()) {
    final pos = positions[node];
    if (pos == null) continue;
    final fam = node.family;
    final isActive = activeRecordXref == fam.id;
    final marrYear = fam.marriage?.date?.year;
    final fill = isActive ? '#0e5f8e' : '#fef3c7';
    final stroke = isActive ? '#003962' : '#d97706';
    final textColor = isActive ? '#ffffff' : '#92400e';
    final label = marrYear != null ? 'm. $marrYear' : fam.id;
    final tooltip = fam.marriage != null
        ? 'Family @${fam.id}@ — ${fam.marriage}'
        : 'Family @${fam.id}@';

    svg
      ..write(
        '<g class="tree-family" data-family-id="${escapeHtml(fam.id)}" '
        'transform="translate(${pos.x.toStringAsFixed(1)}, ${pos.y.toStringAsFixed(1)})">',
      )
      ..write('<title>${escapeHtml(tooltip)}</title>')
      ..write('<circle r="11" fill="$fill" stroke="$stroke" stroke-width="2"/>')
      ..write(
        '<text y="4" text-anchor="middle" font-size="10" font-weight="700" '
        'fill="$textColor" font-family="var(--font-sans)">♥</text>',
      );
    if (marrYear != null) {
      svg.write(
        '<text y="24" text-anchor="middle" font-size="10.5" font-weight="600" '
        'fill="#92400e" paint-order="stroke" stroke="#fbfcfe" stroke-width="4" '
        'stroke-linejoin="round" font-family="var(--font-sans)">${escapeHtml(label)}</text>',
      );
    }
    svg.write('</g>');
  }

  // 3. Individual person cards
  for (final node
      in graphLayout.graph.vertices.whereType<IndividualGraphNode>()) {
    final pos = positions[node];
    if (pos == null) continue;
    final person = node.individual;
    final size = sizes[node] ?? GedcomGraphLayout.defaultPersonSize;
    final w = size.width;
    final h = size.height;
    final x = pos.x - w / 2.0;
    final y = pos.y - h / 2.0;
    final isSelected = person.id == selectedPersonId;
    final accent = _sexColor(person.sex);
    final border = isSelected ? '#003962' : '#cbd5e1';
    final borderWidth = isSelected ? '2.5' : '1.2';
    final bgFill = isSelected ? '#f0f7fc' : '#ffffff';

    final titleLine = _truncate(person.displayName, 25);
    final lifeLine = person.lifespan.isNotEmpty
        ? person.lifespan
        : person.sex.label;
    final placeText =
        person.birth?.place ?? person.occupation ?? person.death?.place ?? '';
    final subLine = _truncate(placeText, 29);

    svg
      ..write(
        '<g class="tree-person" data-person-id="${escapeHtml(person.id)}" '
        'transform="translate(${x.toStringAsFixed(1)}, ${y.toStringAsFixed(1)})">',
      )
      ..write(
        '<title>${escapeHtml(person.displayName)}'
        '${person.lifespan.isNotEmpty ? ' (${escapeHtml(person.lifespan)})' : ''}'
        ' [@${escapeHtml(person.id)}@]</title>',
      )
      ..write(
        '<rect class="card-bg" width="$w" height="$h" rx="7" fill="$bgFill" '
        'stroke="$border" stroke-width="$borderWidth"/>',
      )
      ..write('<rect x="0" y="0" width="6" height="$h" rx="3" fill="$accent"/>')
      ..write(
        '<text x="14" y="24" font-size="13" font-weight="700" fill="#003962" '
        'font-family="var(--font-sans)">${escapeHtml(titleLine)}</text>',
      )
      ..write(
        '<text x="14" y="44" font-size="11.5" font-weight="600" fill="$accent" '
        'font-family="var(--font-sans)">${escapeHtml(lifeLine)}</text>',
      )
      ..write(
        '<text x="${(w - 10).toStringAsFixed(0)}" y="44" text-anchor="end" '
        'font-size="10" fill="#94a3b8" font-family="var(--font-mono)">@${escapeHtml(person.id)}@</text>',
      );
    if (subLine.isNotEmpty) {
      svg.write(
        '<text x="14" y="63" font-size="11" fill="#64748b" '
        'font-family="var(--font-sans)">${escapeHtml(subLine)}</text>',
      );
    }
    svg.write('</g>');
  }

  svg.write('</g></svg>');
  treeCanvas.innerHTML = svg.toString().toJS;

  final personCount = graphLayout.graph.vertices
      .whereType<IndividualGraphNode>()
      .length;
  final familyCount = graphLayout.graph.vertices
      .whereType<FamilyGraphNode>()
      .length;
  treeInfo.textContent =
      'Showing $personCount people & $familyCount families (laid out via more in $layoutMicros µs).';

  if (fit) {
    fitTreeToCanvas();
  } else {
    applySvgTransform();
  }
}

// --- Tab 2: Person & Family Inspector ---

void renderInspector() {
  final person = selectedPerson;
  if (person == null) {
    panelInspector.innerHTML =
        '<p class="hint">Select or create a person to edit their details.</p>'
            .toJS;
    return;
  }

  final name = person.name;
  final birth = person.birth;
  final death = person.death;
  final parents = currentDoc.parentsOf(person);
  final spouses = currentDoc.spousesOf(person);
  final children = currentDoc.childrenOf(person);
  final siblings = currentDoc.siblingsOf(person);
  final extraEvents = [
    for (final e in person.events)
      if (e.tag != 'BIRT' && e.tag != 'DEAT' && e.tag != 'OCCU') e,
  ];

  String renderChips(List<GedcomIndividual> people, String emptyText) {
    if (people.isEmpty) {
      return '<span class="hint" style="margin:0;">$emptyText</span>';
    }
    return [
      for (final p in people)
        '<button type="button" class="person-chip" data-select-person="${escapeHtml(p.id)}">'
            '${escapeHtml(p.displayName)}'
            '${p.lifespan.isNotEmpty ? ' <span class="chip-meta">(${escapeHtml(p.lifespan)})</span>' : ''}'
            '</button>',
    ].join();
  }

  final spouseFamiliesHtml = StringBuffer();
  for (final fam in currentDoc.familiesAsSpouseOf(person)) {
    final partnerId = fam.spouseIds.where((id) => id != person.id).firstOrNull;
    final partnerName = partnerId != null
        ? describePersonId(partnerId)
        : 'Unknown Partner';
    spouseFamiliesHtml.write('''
      <div class="event-item" style="flex-direction:column;align-items:stretch;">
        <div style="display:flex;justify-content:space-between;align-items:center;">
          <strong>Family @${escapeHtml(fam.id)}@ with ${escapeHtml(partnerName)}</strong>
          <button type="button" class="preset-btn" data-jump-xref="${escapeHtml(fam.id)}" style="margin:0;">View in Editor</button>
        </div>
        <div class="form-grid" style="margin-top:0.6rem;">
          <div class="form-field">
            <label>Marriage Date</label>
            <input type="text" data-fam-marr-date="${escapeHtml(fam.id)}" value="${escapeHtml(fam.marriage?.dateRaw ?? '')}" placeholder="e.g. 8 JUL 1835">
          </div>
          <div class="form-field">
            <label>Marriage Place</label>
            <input type="text" data-fam-marr-place="${escapeHtml(fam.id)}" value="${escapeHtml(fam.marriage?.place ?? '')}" placeholder="City, Country">
          </div>
        </div>
      </div>
    ''');
  }

  final eventsHtml = StringBuffer();
  for (var i = 0; i < extraEvents.length; i++) {
    final ev = extraEvents[i];
    eventsHtml.write('''
      <div class="event-item">
        <div>
          <strong>${escapeHtml(ev.label)}</strong>
          ${ev.value != null && ev.value!.isNotEmpty && ev.value != 'Y' ? ' — ${escapeHtml(ev.value!)}' : ''}
          <div class="event-item-meta">
            ${escapeHtml([if (ev.dateRaw != null) ev.dateRaw!, if (ev.place != null) ev.place!].join(' • '))}
          </div>
        </div>
        <button type="button" class="preset-btn danger-btn" data-remove-event="$i" style="margin:0;">Remove</button>
      </div>
    ''');
  }

  panelInspector.innerHTML =
      '''
    <div class="card-header">
      <h2>${escapeHtml(person.displayName)} <span class="badge badge-primary">@${escapeHtml(person.id)}@</span></h2>
      <div class="button-group">
        <button type="button" class="preset-btn" id="insp-jump-editor">Jump to Record</button>
        <button type="button" class="preset-btn danger-btn" id="insp-delete-person">Delete Person</button>
      </div>
    </div>

    <div class="inspector-grid">
      <div class="inspector-section">
        <h3>Identity &amp; Vital Facts</h3>
        <div class="form-grid">
          <div class="form-field">
            <label for="f-prefix">Prefix / Title (NPFX)</label>
            <input type="text" id="f-prefix" value="${escapeHtml(name?.prefix ?? '')}" placeholder="e.g. Lord, Dr., Sir">
          </div>
          <div class="form-field">
            <label for="f-given">Given Name</label>
            <input type="text" id="f-given" value="${escapeHtml(name?.given ?? '')}" placeholder="e.g. Augusta Ada">
          </div>
          <div class="form-field">
            <label for="f-surname">Surname</label>
            <input type="text" id="f-surname" value="${escapeHtml(name?.surname ?? '')}" placeholder="e.g. Byron">
          </div>
          <div class="form-field">
            <label for="f-suffix">Suffix (NSFX)</label>
            <input type="text" id="f-suffix" value="${escapeHtml(name?.suffix ?? '')}" placeholder="e.g. Jr., Countess">
          </div>
          <div class="form-field full">
            <label for="f-sex">Sex</label>
            <select id="f-sex">
              <option value="M" ${person.sex == GedcomSex.male ? 'selected' : ''}>Male (M)</option>
              <option value="F" ${person.sex == GedcomSex.female ? 'selected' : ''}>Female (F)</option>
              <option value="X" ${person.sex == GedcomSex.nonBinary ? 'selected' : ''}>Non-binary (X)</option>
              <option value="U" ${person.sex == GedcomSex.unknown ? 'selected' : ''}>Unknown (U)</option>
            </select>
          </div>
          <div class="form-field">
            <label for="f-birt-date">Birth Date</label>
            <input type="text" id="f-birt-date" value="${escapeHtml(birth?.dateRaw ?? '')}" placeholder="e.g. 10 DEC 1815 or ABT 1820">
          </div>
          <div class="form-field">
            <label for="f-birt-place">Birth Place</label>
            <input type="text" id="f-birt-place" value="${escapeHtml(birth?.place ?? '')}" placeholder="City, Region, Country">
          </div>
          <div class="form-field">
            <label for="f-deat-date">Death Date</label>
            <input type="text" id="f-deat-date" value="${escapeHtml(death?.dateRaw ?? '')}" placeholder="e.g. 27 NOV 1852">
          </div>
          <div class="form-field">
            <label for="f-deat-place">Death Place</label>
            <input type="text" id="f-deat-place" value="${escapeHtml(death?.place ?? '')}" placeholder="City, Region, Country">
          </div>
          <div class="form-field full">
            <label for="f-occu">Occupation</label>
            <input type="text" id="f-occu" value="${escapeHtml(person.occupation ?? '')}" placeholder="e.g. Mathematician">
          </div>
          <div class="form-field full">
            <label for="f-note">Notes (multiline CONT/CONC supported)</label>
            <textarea id="f-note" placeholder="Biographical notes...">${escapeHtml(person.note ?? '')}</textarea>
          </div>
        </div>
        <div class="button-group" style="margin-top:1.2rem;margin-bottom:0;">
          <button type="button" class="button-sm" id="insp-save">Save Changes</button>
        </div>

        <h3 style="margin-top:2rem;">Additional Events</h3>
        ${extraEvents.isEmpty ? '<p class="hint">No additional events recorded.</p>' : eventsHtml.toString()}
        <div class="form-grid" style="margin-top:0.8rem;">
          <div class="form-field">
            <label for="ev-tag">Event Type</label>
            <select id="ev-tag">
              <option value="RESI">Residence (RESI)</option>
              <option value="EDUC">Education (EDUC)</option>
              <option value="CENS">Census (CENS)</option>
              <option value="BURI">Burial (BURI)</option>
              <option value="EMIG">Emigration (EMIG)</option>
              <option value="IMMI">Immigration (IMMI)</option>
              <option value="EVEN">Custom Event (EVEN)</option>
            </select>
          </div>
          <div class="form-field">
            <label for="ev-date">Date</label>
            <input type="text" id="ev-date" placeholder="e.g. 1843">
          </div>
          <div class="form-field full">
            <label for="ev-place">Place / Description</label>
            <input type="text" id="ev-place" placeholder="Place or event detail">
          </div>
        </div>
        <button type="button" class="preset-btn" id="insp-add-event" style="margin-top:0.8rem;">+ Add Event</button>
      </div>

      <div class="inspector-section">
        <h3>Family Relationships</h3>
        <div class="relative-group">
          <div class="relative-group-title">Parents (${parents.length})</div>
          <div class="chip-list">${renderChips(parents, 'No parents linked')}</div>
        </div>
        <div class="relative-group">
          <div class="relative-group-title">Spouses (${spouses.length})</div>
          <div class="chip-list">${renderChips(spouses, 'No spouses linked')}</div>
        </div>
        <div class="relative-group">
          <div class="relative-group-title">Children (${children.length})</div>
          <div class="chip-list">${renderChips(children, 'No children linked')}</div>
        </div>
        <div class="relative-group">
          <div class="relative-group-title">Siblings (${siblings.length})</div>
          <div class="chip-list">${renderChips(siblings, 'No siblings linked')}</div>
        </div>

        <div class="button-group" style="margin-top:1rem;">
          <button type="button" class="preset-btn" id="insp-add-parent">+ Add Parent</button>
          <button type="button" class="preset-btn" id="insp-add-spouse">+ Add Spouse</button>
          <button type="button" class="preset-btn" id="insp-add-child">+ Add Child</button>
        </div>

        ${spouseFamiliesHtml.isNotEmpty ? '<h3 style="margin-top:1.6rem;">Marriages</h3>$spouseFamiliesHtml' : ''}
      </div>
    </div>
  '''
          .toJS;

  // Bind inspector actions
  (panelInspector.querySelector('#insp-jump-editor') as HTMLButtonElement?)
      ?.onClick
      .listen((_) => navigateToXref(person.id, scrollEditor: true));

  (panelInspector.querySelector('#insp-delete-person') as HTMLButtonElement?)
      ?.onClick
      .listen((_) {
        currentDoc.removeIndividual(person.id);
        selectedPersonId = currentDoc.individuals.firstOrNull?.id;
        activeRecordXref = selectedPersonId;
        commitDocumentMutation(fitTree: true);
      });

  (panelInspector.querySelector(
    '#insp-save',
  ) as HTMLButtonElement?)?.onClick.listen((_) {
    final prefix =
        (panelInspector.querySelector('#f-prefix') as HTMLInputElement).value;
    final given =
        (panelInspector.querySelector('#f-given') as HTMLInputElement).value;
    final surname =
        (panelInspector.querySelector('#f-surname') as HTMLInputElement).value;
    final suffix =
        (panelInspector.querySelector('#f-suffix') as HTMLInputElement).value;
    final sexCode =
        (panelInspector.querySelector('#f-sex') as HTMLSelectElement).value;
    final bDate = (panelInspector.querySelector(
      '#f-birt-date',
    ) as HTMLInputElement).value.trim();
    final bPlace = (panelInspector.querySelector(
      '#f-birt-place',
    ) as HTMLInputElement).value.trim();
    final dDate = (panelInspector.querySelector(
      '#f-deat-date',
    ) as HTMLInputElement).value.trim();
    final dPlace = (panelInspector.querySelector(
      '#f-deat-place',
    ) as HTMLInputElement).value.trim();
    final occu =
        (panelInspector.querySelector('#f-occu') as HTMLInputElement).value;
    final note =
        (panelInspector.querySelector('#f-note') as HTMLTextAreaElement).value;

    person.setName(
      prefix: prefix,
      given: given,
      surname: surname,
      suffix: suffix,
    );
    person.sex = GedcomSex.parse(sexCode);
    person.occupation = occu;
    person.note = note;

    void updateEventFields(String tag, String dateVal, String placeVal) {
      final existingRecord = person.record.firstChild(tag);
      if (dateVal.isEmpty && placeVal.isEmpty) {
        if (existingRecord != null) {
          existingRecord
            ..removeChildren('DATE')
            ..removeChildren('PLAC');
          if ((existingRecord.value == null || existingRecord.value!.isEmpty) &&
              existingRecord.children.isEmpty) {
            person.record.children.remove(existingRecord);
          }
        }
      } else {
        final ev = person.ensureEvent(tag);
        ev.dateRaw = dateVal;
        ev.place = placeVal;
      }
    }

    updateEventFields('BIRT', bDate, bPlace);
    updateEventFields('DEAT', dDate, dPlace);

    // Save any edited marriage fields without CSS selector interpolation.
    final marrDates = <String, String>{};
    final dateInputs = panelInspector.querySelectorAll('[data-fam-marr-date]');
    for (var i = 0; i < dateInputs.length; i++) {
      final el = dateInputs.item(i) as HTMLInputElement;
      final famId = el.getAttribute('data-fam-marr-date');
      if (famId != null) marrDates[famId] = el.value.trim();
    }
    final marrPlaces = <String, String>{};
    final placeInputs = panelInspector.querySelectorAll(
      '[data-fam-marr-place]',
    );
    for (var i = 0; i < placeInputs.length; i++) {
      final el = placeInputs.item(i) as HTMLInputElement;
      final famId = el.getAttribute('data-fam-marr-place');
      if (famId != null) marrPlaces[famId] = el.value.trim();
    }

    for (final fam in currentDoc.familiesAsSpouseOf(person)) {
      if (marrDates.containsKey(fam.id) && marrPlaces.containsKey(fam.id)) {
        final md = marrDates[fam.id]!;
        final mp = marrPlaces[fam.id]!;
        if (md.isEmpty && mp.isEmpty) {
          final marrRec = fam.record.firstChild('MARR');
          if (marrRec != null) {
            marrRec
              ..removeChildren('DATE')
              ..removeChildren('PLAC');
            if ((marrRec.value == null || marrRec.value!.isEmpty) &&
                marrRec.children.isEmpty) {
              fam.record.children.remove(marrRec);
            }
          }
        } else {
          final marr = fam.ensureEvent('MARR');
          marr.dateRaw = md;
          marr.place = mp;
        }
      }
    }

    commitDocumentMutation(selectPerson: person.id, fitTree: false);
  });

  (panelInspector.querySelector(
    '#insp-add-event',
  ) as HTMLButtonElement?)?.onClick.listen((_) {
    final tag =
        (panelInspector.querySelector('#ev-tag') as HTMLSelectElement).value;
    final date = (panelInspector.querySelector('#ev-date') as HTMLInputElement)
        .value
        .trim();
    final place = (panelInspector.querySelector(
      '#ev-place',
    ) as HTMLInputElement).value.trim();
    if (date.isEmpty && place.isEmpty) return;
    person.addEvent(tag, date: date, place: place);
    commitDocumentMutation(selectPerson: person.id, fitTree: false);
  });

  (panelInspector.querySelector('#insp-add-parent') as HTMLButtonElement?)
      ?.onClick
      .listen((_) => addParentAction());
  (panelInspector.querySelector('#insp-add-spouse') as HTMLButtonElement?)
      ?.onClick
      .listen((_) => addSpouseAction());
  (panelInspector.querySelector('#insp-add-child') as HTMLButtonElement?)
      ?.onClick
      .listen((_) => addChildAction());

  // Event remove buttons
  final removeBtns = panelInspector.querySelectorAll('[data-remove-event]');
  for (var i = 0; i < removeBtns.length; i++) {
    final btn = removeBtns.item(i) as HTMLButtonElement;
    final idx = int.tryParse(btn.getAttribute('data-remove-event') ?? '');
    if (idx != null && idx >= 0 && idx < extraEvents.length) {
      btn.onClick.listen((_) {
        person.removeEvent(extraEvents[idx]);
        commitDocumentMutation(selectPerson: person.id, fitTree: false);
      });
    }
  }

  // Relative chips & family jump buttons
  final personChips = panelInspector.querySelectorAll('[data-select-person]');
  for (var i = 0; i < personChips.length; i++) {
    final chip = personChips.item(i) as HTMLElement;
    final targetId = chip.getAttribute('data-select-person');
    if (targetId != null) {
      chip.onClick.listen((_) => navigateToXref(targetId, scrollEditor: true));
    }
  }
  final jumpBtns = panelInspector.querySelectorAll('[data-jump-xref]');
  for (var i = 0; i < jumpBtns.length; i++) {
    final btn = jumpBtns.item(i) as HTMLElement;
    final targetId = btn.getAttribute('data-jump-xref');
    if (targetId != null) {
      btn.onClick.listen((_) => navigateToXref(targetId, scrollEditor: true));
    }
  }
}

// --- Tab 3: Directory ---

void renderDirectory() {
  final query = directorySearch.value.trim().toLowerCase();

  final filteredPeople = currentDoc.individuals.where((p) {
    if (query.isEmpty) return true;
    final hay = [
      p.id,
      p.displayName,
      p.birth?.dateRaw ?? '',
      p.birth?.place ?? '',
      p.death?.dateRaw ?? '',
      p.death?.place ?? '',
      p.occupation ?? '',
    ].join(' ').toLowerCase();
    return hay.contains(query);
  }).toList();

  final filteredFamilies = currentDoc.families.where((f) {
    if (query.isEmpty) return true;
    final hay = [
      f.id,
      for (final id in f.spouseIds)
        currentDoc.individualById(id)?.displayName ?? id,
      f.marriage?.dateRaw ?? '',
      f.marriage?.place ?? '',
    ].join(' ').toLowerCase();
    return hay.contains(query);
  }).toList();

  final buf = StringBuffer()
    ..write('<h3>Individuals (${filteredPeople.length})</h3>')
    ..write('<table class="dir-table"><thead><tr>')
    ..write(
      '<th>ID</th><th>Name</th><th>Sex</th><th>Birth</th><th>Death</th><th>Occupation</th>',
    )
    ..write('</tr></thead><tbody>');

  for (final p in filteredPeople) {
    final selectedClass = p.id == selectedPersonId
        ? ' class="selected-row"'
        : '';
    final birthSummary = [
      if (p.birth?.dateRaw != null) p.birth!.dateRaw!,
      if (p.birth?.place != null) p.birth!.place!,
    ].join(', ');
    final deathSummary = [
      if (p.death?.dateRaw != null) p.death!.dateRaw!,
      if (p.death?.place != null) p.death!.place!,
    ].join(', ');
    buf.write(
      '<tr$selectedClass data-dir-xref="${escapeHtml(p.id)}">'
      '<td><code>@${escapeHtml(p.id)}@</code></td>'
      '<td><strong>${escapeHtml(p.displayName)}</strong></td>'
      '<td>${escapeHtml(p.sex.label)}</td>'
      '<td>${escapeHtml(birthSummary)}</td>'
      '<td>${escapeHtml(deathSummary)}</td>'
      '<td>${escapeHtml(p.occupation ?? '')}</td>'
      '</tr>',
    );
  }
  buf.write('</tbody></table>');

  buf
    ..write('<h3>Families (${filteredFamilies.length})</h3>')
    ..write('<table class="dir-table"><thead><tr>')
    ..write('<th>ID</th><th>Partners</th><th>Marriage</th><th>Children</th>')
    ..write('</tr></thead><tbody>');

  for (final f in filteredFamilies) {
    final partners = [for (final id in f.spouseIds) describePersonId(id)]
        .join(' & ');
    final marr = [
      if (f.marriage?.dateRaw != null) f.marriage!.dateRaw!,
      if (f.marriage?.place != null) f.marriage!.place!,
    ].join(', ');
    final kids = [for (final id in f.childIds) describePersonId(id)].join(', ');
    final selectedClass = f.id == activeRecordXref
        ? ' class="selected-row"'
        : '';
    buf.write(
      '<tr$selectedClass data-dir-xref="${escapeHtml(f.id)}">'
      '<td><code>@${escapeHtml(f.id)}@</code></td>'
      '<td><strong>${escapeHtml(partners)}</strong></td>'
      '<td>${escapeHtml(marr)}</td>'
      '<td>${escapeHtml(kids)}</td>'
      '</tr>',
    );
  }
  buf.write('</tbody></table>');

  final filteredSources = currentDoc.sources.where((s) {
    if (query.isEmpty) return true;
    final hay = [
      s.id,
      s.title ?? '',
      s.author ?? '',
      s.publication ?? '',
    ].join(' ').toLowerCase();
    return hay.contains(query);
  }).toList();

  if (currentDoc.sources.isNotEmpty) {
    buf
      ..write('<h3>Sources (${filteredSources.length})</h3>')
      ..write('<table class="dir-table"><thead><tr>')
      ..write('<th>ID</th><th>Title</th><th>Author</th><th>Publication</th>')
      ..write('</tr></thead><tbody>');
    for (final s in filteredSources) {
      final selectedClass = s.id == activeRecordXref
          ? ' class="selected-row"'
          : '';
      buf.write(
        '<tr$selectedClass data-dir-xref="${escapeHtml(s.id)}">'
        '<td><code>@${escapeHtml(s.id)}@</code></td>'
        '<td><strong>${escapeHtml(s.title ?? '')}</strong></td>'
        '<td>${escapeHtml(s.author ?? '')}</td>'
        '<td>${escapeHtml(s.publication ?? '')}</td>'
        '</tr>',
      );
    }
    buf.write('</tbody></table>');
  }

  directoryContent.innerHTML = buf.toString().toJS;

  final rows = directoryContent.querySelectorAll('[data-dir-xref]');
  for (var i = 0; i < rows.length; i++) {
    final row = rows.item(i) as HTMLElement;
    final xref = row.getAttribute('data-dir-xref');
    if (xref != null) {
      row.onClick.listen((_) => navigateToXref(xref, scrollEditor: true));
    }
  }
}

// --- Tab 4: Record Tree (AST) & Diagnostics ---

void renderRecordsAndDiagnostics(List<GedcomDiagnostic> diagnostics) {
  if (diagnostics.isEmpty) {
    diagnosticsPanel.innerHTML = '<div class="diag-ok">Validation passed: no broken pointers, duplicate IDs, skipped levels, or ancestry cycles detected.</div>'
        .toJS;
  } else {
    final dBuf = StringBuffer('<div class="diag-list">');
    for (var i = 0; i < diagnostics.length; i++) {
      final d = diagnostics[i];
      final cls = d.severity == GedcomDiagnosticSeverity.error
          ? 'error'
          : 'warning';
      dBuf.write(
        '<div class="diag-item $cls" data-diag-index="$i">'
        '<span class="badge">${escapeHtml(d.severity.name.toUpperCase())}</span>'
        '<span>${escapeHtml(d.message)}</span>'
        '</div>',
      );
    }
    dBuf.write('</div>');
    diagnosticsPanel.innerHTML = dBuf.toString().toJS;

    final items = diagnosticsPanel.querySelectorAll('[data-diag-index]');
    for (var i = 0; i < items.length; i++) {
      final item = items.item(i) as HTMLElement;
      final idx = int.tryParse(item.getAttribute('data-diag-index') ?? '');
      if (idx != null && idx < diagnostics.length) {
        item.onClick.listen((_) {
          final rec = diagnostics[idx].record;
          if (rec != null) scrollEditorToRecord(rec, focusEditor: true);
        });
      }
    }
  }

  // Clickable lossless record tree
  final indexedRecords = <GedcomRecord>[];
  final astBuf = StringBuffer();

  void writeRecord(GedcomRecord record, int level) {
    final idx = indexedRecords.length;
    indexedRecords.add(record);
    final indent = '  ' * level;
    astBuf
      ..write('<div class="ast-line" data-ast-idx="$idx">$indent')
      ..write('<span class="node-prop">$level</span> ');
    if (record.xref != null) {
      astBuf.write(
        '<span class="node-val">@${escapeHtml(record.xref!)}@</span> ',
      );
    }
    astBuf.write('<span class="node-type">${escapeHtml(record.tag)}</span>');
    if (record.pointer != null) {
      astBuf.write(
        ' <span class="node-val">@${escapeHtml(record.pointer!)}@</span>',
      );
    } else if (record.value != null) {
      astBuf.write(
        ' <span class="node-str">"${escapeHtml(record.value!)}"</span>',
      );
    }
    if (record.start != null && record.stop != null) {
      astBuf.write(
        '<span class="ast-offset">[${record.start}..${record.stop}]</span>',
      );
    }
    astBuf.write('</div>');
    for (final child in record.children) {
      writeRecord(child, level + 1);
    }
  }

  for (final record in currentDoc.records) {
    writeRecord(record, 0);
  }
  astPanel.innerHTML = astBuf.toString().toJS;

  final lines = astPanel.querySelectorAll('[data-ast-idx]');
  for (var i = 0; i < lines.length; i++) {
    final el = lines.item(i) as HTMLElement;
    final idx = int.tryParse(el.getAttribute('data-ast-idx') ?? '');
    if (idx != null && idx < indexedRecords.length) {
      el.onClick.listen((_) {
        final rec = indexedRecords[idx];
        final top = rec.start != null
            ? currentDoc.topLevelRecordAtOffset(rec.start!)
            : null;
        if (top != null) {
          if (top.xref != null) {
            activeRecordXref = top.xref;
            activeRecordIndex = null;
          } else {
            activeRecordXref = null;
            activeRecordIndex = currentDoc.records.indexOf(top);
          }
        }
        scrollEditorToRecord(rec, focusEditor: true);
      });
    }
  }
}

// --- Quick Tree Actions ---

void addParentAction() {
  final target = selectedPerson;
  if (target == null) {
    newPersonAction();
    return;
  }
  final parent = currentDoc.addParentTo(target);
  commitDocumentMutation(selectPerson: parent.id, fitTree: true);
}

void addSpouseAction() {
  final target = selectedPerson;
  if (target == null) {
    newPersonAction();
    return;
  }
  final spouse = currentDoc.addSpouseTo(target);
  commitDocumentMutation(selectPerson: spouse.id, fitTree: true);
}

void addChildAction() {
  final target = selectedPerson;
  if (target == null) {
    newPersonAction();
    return;
  }
  final child = currentDoc.addChildTo(target);
  commitDocumentMutation(selectPerson: child.id, fitTree: true);
}

void newPersonAction() {
  final person = currentDoc.addIndividual(givenName: 'New', surname: 'Person');
  commitDocumentMutation(selectPerson: person.id, fitTree: true);
}

// --- Presets & Import/Export ---

void setActivePresetButton(HTMLButtonElement? activeBtn) {
  for (final btn in [btnAda, btnTudor, btnStarter, btnEmpty]) {
    btn.classList.toggle('active', btn == activeBtn);
  }
}

void loadPreset(String key, HTMLButtonElement button, {String? initialFocus}) {
  setActivePresetButton(button);
  input.value = presets[key] ?? '';
  input.scrollTop = 0;
  input.scrollLeft = 0;
  editorHighlight.scrollTop = 0;
  editorHighlight.scrollLeft = 0;
  selectedPersonId = initialFocus;
  activeRecordXref = initialFocus;
  activeRecordIndex = null;
  parseAndRender(fitTree: true);
  final focusRecord = initialFocus != null
      ? currentDoc.recordByXref(initialFocus)
      : currentDoc.records.firstOrNull;
  if (focusRecord != null) {
    scrollEditorToRecord(focusRecord, focusEditor: false);
  } else {
    input.setSelectionRange(0, 0);
    updateEditorNavigation();
  }
}

void exportGedcomFile() {
  final content = input.value;
  final blob = Blob(
    [content.toJS].toJS,
    BlobPropertyBag(type: 'text/plain;charset=utf-8'),
  );
  final url = URL.createObjectURL(blob);
  final link = document.createElement('a') as HTMLAnchorElement
    ..href = url
    ..download = 'family_tree.ged';
  document.body?.append(link);
  link.click();
  link.remove();
  URL.revokeObjectURL(url);
}

void setupTreeInteractions() {
  // Click delegation on person cards & family union junctions
  treeCanvas.onClick.listen((event) {
    if (didDragMove) {
      didDragMove = false;
      return;
    }
    final target = event.target as Element?;
    if (target == null) return;
    final personEl = target.closest('[data-person-id]');
    if (personEl != null) {
      final id = personEl.getAttribute('data-person-id');
      if (id != null) {
        navigateToXref(id, scrollEditor: true);
        return;
      }
    }
    final familyEl = target.closest('[data-family-id]');
    if (familyEl != null) {
      final id = familyEl.getAttribute('data-family-id');
      if (id != null) {
        navigateToXref(id, scrollEditor: true);
      }
    }
  });

  // Pan with mouse drag
  treeCanvas.onMouseDown.listen((event) {
    if (event.button != 0) return;
    isDragging = true;
    didDragMove = false;
    dragStartX = event.clientX.toDouble();
    dragStartY = event.clientY.toDouble();
    dragOriginTx = viewTx;
    dragOriginTy = viewTy;
    treeCanvas.classList.add('dragging');
  });

  window.addEventListener(
    'mousemove',
    ((MouseEvent event) {
      if (!isDragging) return;
      final dx = event.clientX.toDouble() - dragStartX;
      final dy = event.clientY.toDouble() - dragStartY;
      if (dx.abs() > 3 || dy.abs() > 3) {
        didDragMove = true;
      }
      viewTx = dragOriginTx + dx;
      viewTy = dragOriginTy + dy;
      applySvgTransform();
    }).toJS,
  );

  window.addEventListener(
    'mouseup',
    ((MouseEvent _) {
      if (!isDragging) return;
      isDragging = false;
      treeCanvas.classList.remove('dragging');
    }).toJS,
  );

  // Mouse wheel zoom centered on cursor
  treeCanvas.onWheel.listen((event) {
    event.preventDefault();
    final rect = treeCanvas.getBoundingClientRect();
    final mouseX = event.clientX.toDouble() - rect.left;
    final mouseY = event.clientY.toDouble() - rect.top;
    final factor = event.deltaY < 0 ? 1.12 : 0.89;
    final nextScale = (viewScale * factor).clamp(0.2, 3.0);
    final ratio = nextScale / viewScale;
    viewTx = mouseX - (mouseX - viewTx) * ratio;
    viewTy = mouseY - (mouseY - viewTy) * ratio;
    viewScale = nextScale;
    applySvgTransform();
  });
}

void main() {
  initShared();

  // Keep transparent textarea and syntax highlight overlay synchronized
  input.onScroll.listen((_) {
    editorHighlight.scrollTop = input.scrollTop;
    editorHighlight.scrollLeft = input.scrollLeft;
  });

  input.onInput.listen((_) => parseAndRender(fitTree: false));
  input.onClick.listen(handleEditorClick);
  input.onKeyUp.listen((_) => syncActiveRecordFromCursor());

  // Re-fit tree if it was updated while the Family Tree tab was hidden.
  final firstTabButton =
      document.querySelector('.tab-buttons > button') as HTMLButtonElement?;
  firstTabButton?.onClick.listen((_) {
    if (needsTreeFit) fitTreeToCanvas();
  });

  // Presets
  btnAda.onClick.listen((_) => loadPreset('ada', btnAda, initialFocus: 'I5'));
  btnTudor.onClick.listen(
    (_) => loadPreset('tudor', btnTudor, initialFocus: 'I5'),
  );
  btnStarter.onClick.listen(
    (_) => loadPreset('starter', btnStarter, initialFocus: 'I3'),
  );
  btnEmpty.onClick.listen(
    (_) => loadPreset('empty', btnEmpty, initialFocus: 'I1'),
  );

  // File import / export
  fileImport.onChange.listen((_) {
    final file = fileImport.files?.item(0);
    if (file == null) return;
    final reader = FileReader();
    reader.onLoadEnd.listen((_) {
      final text = (reader.result as JSString?)?.toDart;
      if (text != null) {
        setActivePresetButton(null);
        selectedPersonId = null;
        activeRecordXref = null;
        activeRecordIndex = null;
        input.value = text;
        parseAndRender(fitTree: true);
        final first = selectedPerson?.record ?? currentDoc.records.firstOrNull;
        if (first != null) {
          scrollEditorToRecord(first, focusEditor: false);
        }
      }
    });
    reader.readAsText(file);
    fileImport.value = '';
  });
  btnExport.onClick.listen((_) => exportGedcomFile());

  // Tree controls
  selectScope.onChange.listen((_) => renderFamilyTree(fit: true));
  selectLayout.onChange.listen((_) => renderFamilyTree(fit: true));
  selectOrientation.onChange.listen((_) => renderFamilyTree(fit: true));
  btnFit.onClick.listen((_) => fitTreeToCanvas());
  btnZoomIn.onClick.listen((_) => zoomCanvasBy(1.2));
  btnZoomOut.onClick.listen((_) => zoomCanvasBy(1 / 1.2));

  // Quick add actions
  btnAddParent.onClick.listen((_) => addParentAction());
  btnAddSpouse.onClick.listen((_) => addSpouseAction());
  btnAddChild.onClick.listen((_) => addChildAction());
  btnNewPerson.onClick.listen((_) => newPersonAction());

  // Directory search
  directorySearch.onInput.listen((_) => renderDirectory());

  setupTreeInteractions();

  // Default preset centered on Ada Lovelace
  loadPreset('ada', btnAda, initialFocus: 'I5');
}
