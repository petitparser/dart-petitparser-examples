import 'dart:async';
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

final btnVizGraph =
    document.querySelector('#btn-viz-graph') as HTMLButtonElement;
final btnVizFan = document.querySelector('#btn-viz-fan') as HTMLButtonElement;
final btnVizTimeline =
    document.querySelector('#btn-viz-timeline') as HTMLButtonElement;
final btnVizKinship =
    document.querySelector('#btn-viz-kinship') as HTMLButtonElement;
final graphControls = document.querySelector('#graph-controls') as HTMLElement;
final fanControls = document.querySelector('#fan-controls') as HTMLElement;
final timelineControls =
    document.querySelector('#timeline-controls') as HTMLElement;
final kinshipControls =
    document.querySelector('#kinship-controls') as HTMLElement;

final treeCanvas = document.querySelector('#tree-canvas') as HTMLElement;
final fanCanvas = document.querySelector('#fan-canvas') as HTMLElement;
final timelineCanvas =
    document.querySelector('#timeline-canvas') as HTMLElement;
final kinshipCanvas = document.querySelector('#kinship-canvas') as HTMLElement;
final selectFanGens =
    document.querySelector('#select-fan-gens') as HTMLSelectElement;
final fanFocusLabel = document.querySelector('#fan-focus-label') as HTMLElement;
final selectTimelineSort =
    document.querySelector('#select-timeline-sort') as HTMLSelectElement;
final checkTimelineUndated =
    document.querySelector('#check-timeline-undated') as HTMLInputElement;
final kinshipFrom =
    document.querySelector('#kinship-from') as HTMLSelectElement;
final kinshipTo = document.querySelector('#kinship-to') as HTMLSelectElement;
final btnKinshipSwap =
    document.querySelector('#btn-kinship-swap') as HTMLButtonElement;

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

const presetFiles = <String, String>{
  'ada': 'samples/ada_lovelace.ged',
  'tudor': 'samples/house_of_tudor.ged',
  'starter': 'samples/starter_family.ged',
  'empty': 'samples/empty_template.ged',
};

final presetCache = <String, String>{};
int _presetLoadToken = 0;

// --- Application State ---

GedcomDocument currentDoc = GedcomDocument.empty();
String? selectedPersonId;
String? activeRecordXref;
int? activeRecordIndex;
GedcomGraphLayout? currentGraphLayout;
bool needsTreeFit = false;
String activeVizMode = 'graph';
Timer? _inspectorSaveTimer;
void Function()? _flushPendingInspectorSave;
bool _isFlushingInspector = false;
String? _lastPersonClickId;
int _lastPersonClickMs = 0;
int _lastInspectorOpenMs = 0;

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

void flushInspectorChanges() {
  if (_isFlushingInspector) return;
  final flush = _flushPendingInspectorSave;
  if (flush == null) return;
  _isFlushingInspector = true;
  try {
    flush();
  } finally {
    _isFlushingInspector = false;
  }
}

void activateTab(int index) {
  final buttons = document.querySelectorAll('.tab-buttons > button');
  if (index >= 0 && index < buttons.length) {
    (buttons.item(index) as HTMLButtonElement).click();
  }
}

void openPersonInspector(String personId) {
  _lastInspectorOpenMs = DateTime.now().millisecondsSinceEpoch;
  navigateToXref(personId, scrollEditor: true);
  activateTab(1);
  (panelInspector.querySelector('#f-given') as HTMLInputElement?)?.focus();
}

void parseAndRender({bool fitTree = false, bool skipInspector = false}) {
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
  renderActiveVisualization(fitTree: fitTree);
  if (!skipInspector) renderInspector();
  renderDirectory();
  renderRecordsAndDiagnostics(diagnostics);
}

void commitDocumentMutation({
  String? selectPerson,
  bool fitTree = false,
  bool skipInspector = false,
}) {
  if (selectPerson != null) {
    selectedPersonId = selectPerson;
    activeRecordXref = selectPerson;
    activeRecordIndex = null;
  }
  final scrollTop = input.scrollTop;
  final scrollLeft = input.scrollLeft;
  input.value = currentDoc.toGedcom();
  parseAndRender(fitTree: fitTree, skipInspector: skipInspector);
  if (selectPerson != null && !skipInspector) {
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
  final prevSelectedPersonId = selectedPersonId;
  final prevActiveRecordXref = activeRecordXref;
  if (record.tag.toUpperCase() == 'INDI' && record.xref != selectedPersonId) {
    flushInspectorChanges();
  }
  activeRecordXref = record.xref;
  activeRecordIndex = null;
  if (record.tag.toUpperCase() == 'INDI') {
    selectedPersonId = record.xref;
  } else if (record.tag.toUpperCase() == 'FAM') {
    final fam = GedcomFamily(record);
    final firstSpouse = fam.spouseIds.firstOrNull;
    if (firstSpouse != null && currentDoc.individualById(firstSpouse) != null) {
      if (firstSpouse != selectedPersonId) flushInspectorChanges();
      selectedPersonId = firstSpouse;
    }
  }
  final selectionChanged =
      selectedPersonId != prevSelectedPersonId ||
      activeRecordXref != prevActiveRecordXref;
  if (selectionChanged) {
    updateEditorHighlight();
  }
  updateEditorNavigation();
  if (selectionChanged) {
    renderActiveVisualization(fitTree: false, anchorNodeId: xref);
    renderInspector();
    renderDirectory();
  }
  if (scrollEditor) {
    final latest = currentDoc.recordByXref(xref) ?? record;
    scrollEditorToRecord(latest, focusEditor: false);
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
        flushInspectorChanges();
        selectedPersonId = topRecord.xref;
        renderActiveVisualization(fitTree: false);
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

// --- Tab 1: Interactive Visualizations ---

GedcomLayoutStrategy get currentLayoutStrategy => switch (selectLayout.value) {
  'tree' => GedcomLayoutStrategy.tree,
  'stress' => GedcomLayoutStrategy.stress,
  _ => GedcomLayoutStrategy.layered,
};

LayoutOrientation get currentOrientation => selectOrientation.value == 'ltr'
    ? LayoutOrientation.leftToRight
    : LayoutOrientation.topToBottom;

void setVizMode(String mode) {
  activeVizMode = mode;
  btnVizGraph.classList.toggle('active', mode == 'graph');
  btnVizFan.classList.toggle('active', mode == 'fan');
  btnVizTimeline.classList.toggle('active', mode == 'timeline');
  btnVizKinship.classList.toggle('active', mode == 'kinship');

  graphControls.style.display = mode == 'graph' ? 'flex' : 'none';
  fanControls.style.display = mode == 'fan' ? 'flex' : 'none';
  timelineControls.style.display = mode == 'timeline' ? 'flex' : 'none';
  kinshipControls.style.display = mode == 'kinship' ? 'flex' : 'none';

  treeCanvas.style.display = mode == 'graph' ? 'block' : 'none';
  fanCanvas.style.display = mode == 'fan' ? 'block' : 'none';
  timelineCanvas.style.display = mode == 'timeline' ? 'block' : 'none';
  kinshipCanvas.style.display = mode == 'kinship' ? 'block' : 'none';

  renderActiveVisualization(fitTree: mode == 'graph' && needsTreeFit);
}

void renderActiveVisualization({bool fitTree = false, String? anchorNodeId}) {
  switch (activeVizMode) {
    case 'fan':
      if (fitTree) needsTreeFit = true;
      renderFanChart();
    case 'timeline':
      if (fitTree) needsTreeFit = true;
      renderTimeline();
    case 'kinship':
      if (fitTree) needsTreeFit = true;
      renderKinshipPath();
    default:
      renderFamilyTree(fit: fitTree, anchorNodeId: anchorNodeId);
  }
}

LayoutPoint? _findNodePosition(GedcomGraphLayout? graphLayout, String? id) {
  if (graphLayout == null || id == null) return null;
  for (final entry in graphLayout.layout.positions.entries) {
    if (entry.key.id == id) return entry.value;
  }
  return null;
}

void _handlePersonClick(String id, MouseEvent event) {
  final now = DateTime.now().millisecondsSinceEpoch;
  if ((id == _lastPersonClickId && now - _lastPersonClickMs <= 450) ||
      (event.detail >= 2 && id == selectedPersonId)) {
    _lastPersonClickId = null;
    _lastPersonClickMs = 0;
    openPersonInspector(id);
    return;
  }
  _lastPersonClickId = id;
  _lastPersonClickMs = now;
  navigateToXref(id, scrollEditor: true);
}

void _setupContainerDelegation(
  HTMLElement container, {
  bool checkDrag = false,
}) {
  container.addEventListener(
    'click',
    ((MouseEvent event) {
      if (checkDrag && didDragMove) {
        didDragMove = false;
        return;
      }
      final target = event.target as Element?;
      if (target == null) return;
      final personEl = target.closest('[data-person-id]');
      if (personEl != null) {
        final id = personEl.getAttribute('data-person-id');
        if (id != null) {
          _handlePersonClick(id, event);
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
    }).toJS,
  );

  container.addEventListener(
    'dblclick',
    ((MouseEvent event) {
      final target = event.target as Element?;
      final personEl = target?.closest('[data-person-id]');
      final id = personEl?.getAttribute('data-person-id');
      if (id != null) {
        event.preventDefault();
        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - _lastInspectorOpenMs > 500) {
          openPersonInspector(id);
        }
      }
    }).toJS,
  );
}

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
  viewScale = math.min(1.15, math.max(0.1, math.min(sx, sy)));
  viewTx = (canvasW - bounds.width * viewScale) / 2.0 - bounds.minX * viewScale;
  viewTy =
      (canvasH - bounds.height * viewScale) / 2.0 - bounds.minY * viewScale;
  applySvgTransform();
}

void zoomCanvasBy(double factor) {
  final rect = treeCanvas.getBoundingClientRect();
  final centerX = (rect.width > 0 ? rect.width : 900.0) / 2.0;
  final centerY = (rect.height > 0 ? rect.height : 520.0) / 2.0;
  final nextScale = (viewScale * factor).clamp(0.08, 3.0);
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

LayoutPoint _anchorPoint(
  LayoutPoint center,
  LayoutSize size,
  bool isCircle,
  LayoutPoint toward,
) {
  final dx = toward.x - center.x;
  final dy = toward.y - center.y;
  if (dx == 0 && dy == 0) return center;
  if (isCircle) {
    final len = math.sqrt(dx * dx + dy * dy);
    const radius = 11.0;
    return LayoutPoint(
      center.x + (dx / len) * radius,
      center.y + (dy / len) * radius,
    );
  }
  final halfW = size.width / 2.0;
  final halfH = size.height / 2.0;
  final tx = dx.abs() > 1e-6 ? halfW / dx.abs() : double.infinity;
  final ty = dy.abs() > 1e-6 ? halfH / dy.abs() : double.infinity;
  final t = math.min(tx, ty);
  return LayoutPoint(center.x + dx * t, center.y + dy * t);
}

String _edgePath(
  LayoutPoint start,
  LayoutPoint end,
  List<LayoutPoint>? route,
  LayoutOrientation orientation,
  GedcomLayoutStrategy strategy,
) {
  if (strategy == GedcomLayoutStrategy.stress) {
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

void renderFamilyTree({bool fit = false, String? anchorNodeId}) {
  final focus = selectedPerson;
  final fullDocument = selectScope.value == 'full' || focus == null;
  final strategy = currentLayoutStrategy;
  final orientation = currentOrientation;
  final isDirectional =
      strategy == GedcomLayoutStrategy.layered ||
      strategy == GedcomLayoutStrategy.tree;
  final effectiveAnchor = anchorNodeId ?? activeRecordXref ?? selectedPersonId;
  final oldPos = _findNodePosition(currentGraphLayout, effectiveAnchor);

  selectOrientation.disabled = !isDirectional;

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
    if (!isDirectional) {
      start = _anchorPoint(p1, s1, edge.source is FamilyGraphNode, p2);
      end = _anchorPoint(p2, s2, edge.target is FamilyGraphNode, p1);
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
      'Showing $personCount people & $familyCount families (laid out in $layoutMicros µs). Double-click a person to edit.';

  if (fit) {
    fitTreeToCanvas();
  } else {
    final newPos = _findNodePosition(graphLayout, effectiveAnchor);
    if (oldPos != null && newPos != null) {
      viewTx += (oldPos.x - newPos.x) * viewScale;
      viewTy += (oldPos.y - newPos.y) * viewScale;
      final rect = treeCanvas.getBoundingClientRect();
      if (rect.width > 0 && rect.height > 0) {
        final screenX = viewTx + newPos.x * viewScale;
        final screenY = viewTy + newPos.y * viewScale;
        if (screenX < 0 ||
            screenX > rect.width ||
            screenY < 0 ||
            screenY > rect.height) {
          viewTx = rect.width / 2.0 - newPos.x * viewScale;
          viewTy = rect.height / 2.0 - newPos.y * viewScale;
        }
      }
      applySvgTransform();
    } else if (newPos != null) {
      fitTreeToCanvas();
    } else {
      applySvgTransform();
    }
  }
}

// --- Additional Visualizations (Fan Chart, Lifespan Timeline, Kinship Path) ---

String _fanWedgePath(
  double cx,
  double cy,
  double rIn,
  double rOut,
  double startDeg,
  double endDeg,
) {
  final startRad = startDeg * math.pi / 180.0;
  final endRad = endDeg * math.pi / 180.0;
  final x1 = cx + rOut * math.cos(startRad);
  final y1 = cy + rOut * math.sin(startRad);
  final x2 = cx + rOut * math.cos(endRad);
  final y2 = cy + rOut * math.sin(endRad);
  final x3 = cx + rIn * math.cos(endRad);
  final y3 = cy + rIn * math.sin(endRad);
  final x4 = cx + rIn * math.cos(startRad);
  final y4 = cy + rIn * math.sin(startRad);
  final largeArc = (endDeg - startDeg).abs() > 180.0 ? 1 : 0;
  return 'M ${x1.toStringAsFixed(1)} ${y1.toStringAsFixed(1)} '
      'A ${rOut.toStringAsFixed(1)} ${rOut.toStringAsFixed(1)} 0 $largeArc 1 ${x2.toStringAsFixed(1)} ${y2.toStringAsFixed(1)} '
      'L ${x3.toStringAsFixed(1)} ${y3.toStringAsFixed(1)} '
      'A ${rIn.toStringAsFixed(1)} ${rIn.toStringAsFixed(1)} 0 $largeArc 0 ${x4.toStringAsFixed(1)} ${y4.toStringAsFixed(1)} Z';
}

void renderFanChart() {
  final focus = selectedPerson;
  if (focus == null) {
    fanCanvas.innerHTML = '<div class="tree-empty">Select or create an individual to view their pedigree fan chart.</div>'
        .toJS;
    fanFocusLabel.textContent = '';
    treeInfo.textContent = '';
    return;
  }

  final gens = (int.tryParse(selectFanGens.value) ?? 4).clamp(2, 5);
  fanFocusLabel.textContent = 'Centered on ${focus.displayName}';

  // Build Ahnentafel map: 1 = focus, 2*k = father, 2*k+1 = mother.
  final slots = <int, GedcomIndividual>{1: focus};
  final maxParentSlot = (1 << (gens - 1)) - 1;
  for (var k = 1; k <= maxParentSlot; k++) {
    final person = slots[k];
    if (person == null) continue;
    final fam = currentDoc.familiesAsChildOf(person).firstOrNull;
    if (fam != null) {
      final father = fam.husbandId != null
          ? currentDoc.individualById(fam.husbandId!)
          : null;
      final mother = fam.wifeId != null
          ? currentDoc.individualById(fam.wifeId!)
          : null;
      if (father != null) slots[2 * k] = father;
      if (mother != null) slots[2 * k + 1] = mother;
      if (father == null && mother == null) {
        final parents = currentDoc.parentsOf(person);
        if (parents.isNotEmpty) slots[2 * k] = parents[0];
        if (parents.length > 1) slots[2 * k + 1] = parents[1];
      }
    } else {
      final parents = currentDoc.parentsOf(person);
      if (parents.isNotEmpty) slots[2 * k] = parents[0];
      if (parents.length > 1) slots[2 * k + 1] = parents[1];
    }
  }

  const width = 960.0;
  const height = 560.0;
  const cx = width / 2.0;
  const cy = 415.0;
  const startAngle = -205.0;
  const totalSpan = 230.0;
  const innerRadius = 66.0;
  const maxRadius = 385.0;
  final ringStep = (maxRadius - innerRadius) / (gens - 1);

  final svg = StringBuffer()
    ..write(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $width $height" width="100%" style="max-width:${width.toInt()}px;">',
    );

  // Outer ancestor rings (1 .. gens-1)
  var filledAncestors = 0;
  for (var g = 1; g < gens; g++) {
    final count = 1 << g;
    final rIn = innerRadius + (g - 1) * ringStep + 3.0;
    final rOut = innerRadius + g * ringStep - 2.0;
    final rMid = (rIn + rOut) / 2.0;
    final slotSpan = totalSpan / count;
    final firstSlot = count;

    for (var i = 0; i < count; i++) {
      final slot = firstSlot + i;
      final a0 = startAngle + i * slotSpan + 0.5;
      final a1 = startAngle + (i + 1) * slotSpan - 0.5;
      final aMid = (a0 + a1) / 2.0;
      final person = slots[slot];
      final pathD = _fanWedgePath(cx, cy, rIn, rOut, a0, a1);

      if (person == null) {
        svg.write(
          '<path d="$pathD" fill="#f8fafc" stroke="#cbd5e1" stroke-width="1" stroke-dasharray="4,3"/>',
        );
        continue;
      }

      filledAncestors++;
      final accent = _sexColor(person.sex);
      final fill = switch (person.sex) {
        GedcomSex.male => '#e8f3fa',
        GedcomSex.female => '#fdf0f6',
        GedcomSex.nonBinary => '#f3e8ff',
        GedcomSex.unknown => '#f1f5f9',
      };
      final rad = aMid * math.pi / 180.0;
      final tx = cx + rMid * math.cos(rad);
      final ty = cy + rMid * math.sin(rad);

      // Tangential orientation for rings 1..2, radial orientation for outer rings
      var rot = g <= 2 ? aMid + 90.0 : aMid;
      while (rot > 90.0) {
        rot -= 180.0;
      }
      while (rot < -90.0) {
        rot += 180.0;
      }

      final nameMax = g == 1 ? 22 : (g == 2 ? 18 : (g == 3 ? 14 : 11));
      final fontSize = g <= 2 ? 12.0 : (g == 3 ? 10.5 : 9.0);
      final label = _truncate(person.displayName, nameMax);
      final life = g <= 3 && person.lifespan.isNotEmpty ? person.lifespan : '';
      final tooltip =
          '${person.displayName}${person.lifespan.isNotEmpty ? ' (${person.lifespan})' : ''} [@${person.id}@]';

      svg
        ..write(
          '<g class="fan-wedge" data-person-id="${escapeHtml(person.id)}">',
        )
        ..write('<title>${escapeHtml(tooltip)}</title>')
        ..write(
          '<path d="$pathD" fill="$fill" stroke="$accent" stroke-width="1.5"/>',
        );

      if (life.isNotEmpty) {
        svg
          ..write(
            '<text x="${tx.toStringAsFixed(1)}" y="${(ty - 4).toStringAsFixed(1)}" '
            'text-anchor="middle" dominant-baseline="middle" '
            'transform="rotate(${rot.toStringAsFixed(1)}, ${tx.toStringAsFixed(1)}, ${ty.toStringAsFixed(1)})" '
            'font-size="${fontSize.toStringAsFixed(1)}" font-weight="700" fill="#003962" '
            'font-family="var(--font-sans)">${escapeHtml(label)}</text>',
          )
          ..write(
            '<text x="${tx.toStringAsFixed(1)}" y="${(ty + 10).toStringAsFixed(1)}" '
            'text-anchor="middle" dominant-baseline="middle" '
            'transform="rotate(${rot.toStringAsFixed(1)}, ${tx.toStringAsFixed(1)}, ${ty.toStringAsFixed(1)})" '
            'font-size="${(fontSize - 1.5).toStringAsFixed(1)}" font-weight="600" fill="$accent" '
            'font-family="var(--font-sans)">${escapeHtml(_truncate(life, nameMax + 2))}</text>',
          );
      } else {
        svg.write(
          '<text x="${tx.toStringAsFixed(1)}" y="${ty.toStringAsFixed(1)}" '
          'text-anchor="middle" dominant-baseline="middle" '
          'transform="rotate(${rot.toStringAsFixed(1)}, ${tx.toStringAsFixed(1)}, ${ty.toStringAsFixed(1)})" '
          'font-size="${fontSize.toStringAsFixed(1)}" font-weight="600" fill="#003962" '
          'font-family="var(--font-sans)">${escapeHtml(label)}</text>',
        );
      }
      svg.write('</g>');
    }
  }

  // Center focus person hub
  final focusAccent = _sexColor(focus.sex);
  svg
    ..write('<g class="fan-wedge" data-person-id="${escapeHtml(focus.id)}">')
    ..write(
      '<title>${escapeHtml(focus.displayName)} [@${escapeHtml(focus.id)}@]</title>',
    )
    ..write(
      '<circle cx="$cx" cy="$cy" r="${innerRadius.toStringAsFixed(1)}" '
      'fill="#f0f7fc" stroke="$focusAccent" stroke-width="2.5"/>',
    )
    ..write(
      '<text x="$cx" y="${(cy - 6).toStringAsFixed(1)}" text-anchor="middle" '
      'font-size="12.5" font-weight="700" fill="#003962" font-family="var(--font-sans)">'
      '${escapeHtml(_truncate(focus.displayName, 16))}</text>',
    )
    ..write(
      '<text x="$cx" y="${(cy + 11).toStringAsFixed(1)}" text-anchor="middle" '
      'font-size="10.5" font-weight="600" fill="$focusAccent" font-family="var(--font-sans)">'
      '${escapeHtml(_truncate(focus.lifespan.isNotEmpty ? focus.lifespan : '@${focus.id}@', 16))}</text>',
    )
    ..write('</g></svg>');

  fanCanvas.innerHTML = svg.toString().toJS;
  treeInfo.textContent =
      'Showing $gens-generation pedigree fan for ${focus.displayName} ($filledAncestors recorded ancestors). Click to re-center, double-click to edit.';
}

void renderTimeline() {
  final includeUndated = checkTimelineUndated.checked;
  final sortMode = selectTimelineSort.value;

  final rows =
      <
        ({
          GedcomIndividual person,
          int? birthYear,
          int? deathYear,
          List<int> marriageYears,
        })
      >[];

  for (final p in currentDoc.individuals) {
    final b = p.birth?.date?.sortYear;
    final d = p.death?.date?.sortYear;
    if (!includeUndated && b == null && d == null) continue;
    final marriages = <int>[
      for (final fam in currentDoc.familiesAsSpouseOf(p))
        ?fam.marriage?.date?.sortYear,
    ];
    rows.add((person: p, birthYear: b, deathYear: d, marriageYears: marriages));
  }

  if (rows.isEmpty) {
    timelineCanvas.innerHTML = '<div class="tree-empty">No dated individuals to plot on the timeline. Enable "Include undated" or add birth/death dates.</div>'
        .toJS;
    treeInfo.textContent = '';
    return;
  }

  rows.sort((a, b) {
    if (sortMode == 'name') {
      return a.person.displayName.toLowerCase().compareTo(
        b.person.displayName.toLowerCase(),
      );
    }
    final ya = a.birthYear ?? a.deathYear ?? 999999;
    final yb = b.birthYear ?? b.deathYear ?? 999999;
    final cmp = ya.compareTo(yb);
    return cmp != 0
        ? cmp
        : a.person.displayName.compareTo(b.person.displayName);
  });

  final years = <int>[
    for (final r in rows) ...[
      if (r.birthYear != null) r.birthYear!,
      if (r.deathYear != null) r.deathYear!,
      ...r.marriageYears,
    ],
  ];
  var minYear = years.isEmpty ? 1800 : years.reduce(math.min) - 10;
  var maxYear = years.isEmpty ? 1900 : years.reduce(math.max) + 15;
  if (maxYear - minYear < 40) {
    minYear -= 15;
    maxYear += 15;
  }

  final rawSpan = maxYear - minYear;
  final step = rawSpan <= 80
      ? 10
      : (rawSpan <= 180 ? 20 : (rawSpan <= 350 ? 50 : 100));
  minYear = (minYear ~/ step) * step;
  maxYear = ((maxYear + step - 1) ~/ step) * step;
  final span = math.max(1, maxYear - minYear);

  const width = 920.0;
  const labelW = 225.0;
  const chartRight = width - 24.0;
  const chartW = chartRight - labelW;
  const headerH = 36.0;
  const rowH = 32.0;
  final height = headerH + rows.length * rowH + 20.0;

  double xOf(int year) => labelW + ((year - minYear) / span) * chartW;

  final svg = StringBuffer()
    ..write(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $width ${height.toStringAsFixed(0)}" width="100%" style="min-width:640px;">',
    );

  // Vertical year gridlines
  for (var y = minYear; y <= maxYear; y += step) {
    final x = xOf(y);
    final yearLabel = y < 0 ? '${-y} BC' : '$y';
    svg
      ..write(
        '<line x1="${x.toStringAsFixed(1)}" y1="$headerH" '
        'x2="${x.toStringAsFixed(1)}" y2="${(height - 10).toStringAsFixed(1)}" '
        'stroke="#e2e8f0" stroke-width="1"/>',
      )
      ..write(
        '<text x="${x.toStringAsFixed(1)}" y="22" text-anchor="middle" '
        'font-size="11" font-weight="600" fill="#64748b" font-family="var(--font-mono)">$yearLabel</text>',
      );
  }

  // Person swimlanes
  for (var i = 0; i < rows.length; i++) {
    final r = rows[i];
    final yTop = headerH + i * rowH;
    final yMid = yTop + rowH / 2.0;
    final isSelected = r.person.id == selectedPersonId;
    final accent = _sexColor(r.person.sex);
    final rowFill = isSelected
        ? 'rgba(14, 95, 142, 0.10)'
        : (i.isEven ? '#ffffff' : '#f8fafc');

    svg
      ..write(
        '<g class="timeline-row" data-person-id="${escapeHtml(r.person.id)}">',
      )
      ..write(
        '<title>${escapeHtml(r.person.displayName)}'
        '${r.person.lifespan.isNotEmpty ? ' (${escapeHtml(r.person.lifespan)})' : ''}</title>',
      )
      ..write(
        '<rect class="timeline-row-bg" x="0" y="${yTop.toStringAsFixed(1)}" '
        'width="$width" height="$rowH" fill="$rowFill"/>',
      )
      ..write(
        '<text x="12" y="${(yMid + 4).toStringAsFixed(1)}" font-size="12" '
        'font-weight="${isSelected ? '700' : '600'}" fill="${isSelected ? '#003962' : '#334155'}" '
        'font-family="var(--font-sans)">${escapeHtml(_truncate(r.person.displayName, 26))}</text>',
      );

    final b = r.birthYear;
    final d = r.deathYear;
    if (b != null && d != null) {
      final x1 = xOf(b);
      final x2 = math.max(x1 + 6.0, xOf(d));
      svg.write(
        '<rect x="${x1.toStringAsFixed(1)}" y="${(yMid - 7).toStringAsFixed(1)}" '
        'width="${(x2 - x1).toStringAsFixed(1)}" height="14" rx="4" '
        'fill="$accent" opacity="0.88"/>',
      );
      final lifeText = r.person.lifespan;
      final labelX = x2 + 6.0 < chartRight - 70 ? x2 + 6.0 : x1 - 6.0;
      final anchor = x2 + 6.0 < chartRight - 70 ? 'start' : 'end';
      svg.write(
        '<text x="${labelX.toStringAsFixed(1)}" y="${(yMid + 4).toStringAsFixed(1)}" '
        'text-anchor="$anchor" font-size="10.5" font-weight="600" fill="#475569" '
        'font-family="var(--font-sans)">${escapeHtml(lifeText)}</text>',
      );
    } else if (b != null) {
      final x1 = xOf(b);
      final x2 = math.min(chartRight - 8.0, xOf(math.min(maxYear, b + 75)));
      svg
        ..write(
          '<rect x="${x1.toStringAsFixed(1)}" y="${(yMid - 7).toStringAsFixed(1)}" '
          'width="${math.max(10.0, x2 - x1).toStringAsFixed(1)}" height="14" rx="4" '
          'fill="$accent" opacity="0.35" stroke="$accent" stroke-width="1.2" stroke-dasharray="4,2"/>',
        )
        ..write(
          '<text x="${(x1 + 6).toStringAsFixed(1)}" y="${(yMid + 4).toStringAsFixed(1)}" '
          'font-size="10.5" font-weight="600" fill="#003962" font-family="var(--font-sans)">'
          '${escapeHtml(r.person.lifespan)}</text>',
        );
    } else if (d != null) {
      final x2 = xOf(d);
      final x1 = math.max(labelW, xOf(math.max(minYear, d - 75)));
      svg
        ..write(
          '<rect x="${x1.toStringAsFixed(1)}" y="${(yMid - 7).toStringAsFixed(1)}" '
          'width="${math.max(10.0, x2 - x1).toStringAsFixed(1)}" height="14" rx="4" '
          'fill="$accent" opacity="0.35" stroke="$accent" stroke-width="1.2" stroke-dasharray="4,2"/>',
        )
        ..write(
          '<text x="${(x2 + 6).toStringAsFixed(1)}" y="${(yMid + 4).toStringAsFixed(1)}" '
          'font-size="10.5" font-weight="600" fill="#475569" font-family="var(--font-sans)">'
          '${escapeHtml(r.person.lifespan)}</text>',
        );
    } else {
      svg.write(
        '<circle cx="${(labelW + 8).toStringAsFixed(1)}" cy="${yMid.toStringAsFixed(1)}" '
        'r="4" fill="#ffffff" stroke="$accent" stroke-width="1.5"/>',
      );
    }

    // Marriage year diamonds
    for (final my in r.marriageYears) {
      final mx = xOf(my);
      svg.write(
        '<polygon points="${mx.toStringAsFixed(1)},${(yMid - 5).toStringAsFixed(1)} '
        '${(mx + 5).toStringAsFixed(1)},${yMid.toStringAsFixed(1)} '
        '${mx.toStringAsFixed(1)},${(yMid + 5).toStringAsFixed(1)} '
        '${(mx - 5).toStringAsFixed(1)},${yMid.toStringAsFixed(1)}" '
        'fill="#f59e0b" stroke="#ffffff" stroke-width="1"><title>Married $my</title></polygon>',
      );
    }
    svg.write('</g>');
  }

  svg.write('</svg>');
  timelineCanvas.innerHTML = svg.toString().toJS;
  treeInfo.textContent =
      'Showing ${rows.length} lifespans ($minYear–$maxYear). Gold diamonds mark marriages. Click to select, double-click to edit.';
}

void renderKinshipPath() {
  final individuals = currentDoc.individuals;
  if (individuals.isEmpty) {
    kinshipFrom.innerHTML = ''.toJS;
    kinshipTo.innerHTML = ''.toJS;
    kinshipCanvas.innerHTML = '<div class="tree-empty">Add individuals to explore kinship paths.</div>'
        .toJS;
    treeInfo.textContent = '';
    return;
  }

  final prevFrom = kinshipFrom.value;
  final prevTo = kinshipTo.value;
  final validIds = {for (final p in individuals) p.id};

  final fromId = validIds.contains(prevFrom)
      ? prevFrom
      : (selectedPersonId != null && validIds.contains(selectedPersonId)
            ? selectedPersonId!
            : individuals.first.id);
  final toId = validIds.contains(prevTo)
      ? prevTo
      : (individuals.length > 1
            ? individuals.firstWhere((p) => p.id != fromId).id
            : fromId);

  final optionsHtml = [
    for (final p in individuals)
      '<option value="${escapeHtml(p.id)}">${escapeHtml(p.displayName)} (@${escapeHtml(p.id)}@)</option>',
  ].join();
  kinshipFrom.innerHTML = optionsHtml.toJS;
  kinshipTo.innerHTML = optionsHtml.toJS;
  kinshipFrom.value = fromId;
  kinshipTo.value = toId;

  final from = currentDoc.individualById(fromId);
  final to = currentDoc.individualById(toId);
  if (from == null || to == null) return;

  final relation = GedcomRelationship.between(currentDoc, from, to);
  if (relation == null) {
    kinshipCanvas.innerHTML =
        '<div class="kinship-summary">No recorded family path connects '
                '<strong>${escapeHtml(from.displayName)}</strong> and '
                '<strong>${escapeHtml(to.displayName)}</strong>.</div>'
            .toJS;
    treeInfo.textContent =
        'No kinship connection found between selected individuals.';
    return;
  }

  final familySteps = relation.steps.length;
  final summaryText = relation.path.length == 1
      ? 'Same individual'
      : '$familySteps family link${familySteps == 1 ? '' : 's'} (${relation.path.length - 1} graph hops)';

  final chainBuf = StringBuffer();
  if (from.id == to.id) {
    chainBuf.write(
      '<div class="kinship-summary">'
      '<div class="kinship-relation-line"><strong>${escapeHtml(from.displayName)}</strong> is the same individual.</div>'
      '</div>',
    );
  } else {
    chainBuf.write(
      '<div class="kinship-summary">'
      '<div class="kinship-relations">'
      '<div class="kinship-relation-line">'
      '<strong>${escapeHtml(from.displayName)}</strong> is the '
      '<span class="kinship-relation-badge">${escapeHtml(relation.label)}</span> of '
      '<strong>${escapeHtml(to.displayName)}</strong>'
      '</div>'
      '<div class="kinship-relation-line">'
      '<strong>${escapeHtml(to.displayName)}</strong> is the '
      '<span class="kinship-relation-badge">${escapeHtml(relation.inverseLabel)}</span> of '
      '<strong>${escapeHtml(from.displayName)}</strong>'
      '</div>'
      '</div>'
      '<div class="kinship-meta">$familySteps family link${familySteps == 1 ? '' : 's'} · ${relation.path.length - 1} graph hops</div>'
      '</div>',
    );
  }
  chainBuf.write('<div class="kinship-chain">');

  for (var i = 0; i < relation.path.length; i++) {
    switch (relation.path[i]) {
      case IndividualGraphNode(:final individual):
        final selected = individual.id == selectedPersonId ? ' selected' : '';
        final accent = _sexColor(individual.sex);
        final meta = [
          if (individual.lifespan.isNotEmpty) individual.lifespan,
          '@${individual.id}@',
        ].join(' • ');
        chainBuf.write(
          '<div class="kinship-card$selected" data-person-id="${escapeHtml(individual.id)}" '
          'style="border-left-color:$accent;">'
          '<div class="kinship-card-title">${escapeHtml(individual.displayName)}</div>'
          '<div class="kinship-card-meta">${escapeHtml(meta)}</div>'
          '</div>',
        );
      case FamilyGraphNode(:final family):
        final step = relation.steps[i ~/ 2];
        final marrYear = family.marriage?.date?.year;
        final label = marrYear != null ? 'm. $marrYear' : '@${family.id}@';
        final tip =
            '${step.from.displayName} is the ${step.label} of '
            '${step.to.displayName} (Family @${family.id}@)';
        chainBuf.write(
          '<div class="kinship-link" data-family-id="${escapeHtml(family.id)}" '
          'title="${escapeHtml(tip)}">'
          '<span class="kinship-link-role">${escapeHtml(step.label)} of →</span>'
          '<span>♥ ${escapeHtml(label)}</span>'
          '</div>',
        );
    }
  }
  chainBuf.write('</div>');

  kinshipCanvas.innerHTML = chainBuf.toString().toJS;
  treeInfo.textContent =
      '${relation.description} ($summaryText). Click a card to select, double-click to edit.';
}

// --- Tab 2: Person & Family Inspector ---

String _renderEventTagOptions() {
  const groups = <(String, List<String>)>[
    (
      'Life & Civil Events',
      [
        'ADOP',
        'BURI',
        'CENS',
        'CREM',
        'EMIG',
        'GRAD',
        'IMMI',
        'NATU',
        'PROB',
        'RESI',
        'RETI',
        'WILL',
      ],
    ),
    (
      'Religious Events',
      ['BAPM', 'BARM', 'BASM', 'BLES', 'CHR', 'CHRA', 'CONF', 'FCOM', 'ORDN'],
    ),
    (
      'Attributes & Facts',
      [
        'CAST',
        'DSCR',
        'EDUC',
        'IDNO',
        'NATI',
        'NCHI',
        'NMR',
        'OCCU',
        'PROP',
        'RELI',
        'SSN',
        'TITL',
      ],
    ),
    ('Custom', ['EVEN', 'FACT']),
  ];
  final buf = StringBuffer();
  for (final (groupLabel, tags) in groups) {
    buf.write('<optgroup label="${escapeHtml(groupLabel)}">');
    for (final tag in tags) {
      final label = gedcomEventLabels[tag] ?? tag;
      final selected = tag == 'RESI' ? ' selected' : '';
      buf.write(
        '<option value="$tag"$selected>${escapeHtml(label)} ($tag)</option>',
      );
    }
    buf.write('</optgroup>');
  }
  return buf.toString();
}

void renderInspector() {
  _inspectorSaveTimer?.cancel();
  _inspectorSaveTimer = null;
  _flushPendingInspectorSave = null;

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
  final primaryOccu = person.record.firstChild('OCCU');
  final extraEvents = [
    for (final e in person.events)
      if (e.tag != 'BIRT' &&
          e.tag != 'DEAT' &&
          (e.record != primaryOccu || e.dateRaw != null || e.place != null))
        e,
  ];

  String renderChips(List<GedcomIndividual> people, String emptyText) {
    if (people.isEmpty) {
      return '<span class="hint" style="margin:0;">$emptyText</span>';
    }
    return [
      for (final p in people)
        '<button type="button" class="chip" data-select-person="${escapeHtml(p.id)}">'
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
        <button type="button" class="preset-btn button-danger" data-remove-event="$i" style="margin:0;">Remove</button>
      </div>
    ''');
  }

  panelInspector.innerHTML =
      '''
    <div class="card-header">
      <h2 id="insp-person-title">${escapeHtml(person.displayName)} <span class="badge badge-primary">@${escapeHtml(person.id)}@</span></h2>
      <div class="button-group" style="align-items:center;">
        <span id="insp-status" class="status-pill" role="status" aria-live="polite">All changes saved</span>
        <button type="button" class="preset-btn" id="insp-jump-editor">Jump to Record</button>
        <button type="button" class="preset-btn button-danger" id="insp-delete-person">Delete Person</button>
      </div>
    </div>

    <div class="inspector-grid">
      <div class="panel-section">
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

        <h3 style="margin-top:2rem;">Additional Events &amp; Attributes</h3>
        ${extraEvents.isEmpty ? '<p class="hint">No additional events recorded.</p>' : eventsHtml.toString()}
        <div class="form-grid" style="margin-top:0.8rem;">
          <div class="form-field">
            <label for="ev-tag">Event / Attribute Type</label>
            <select id="ev-tag">${_renderEventTagOptions()}</select>
          </div>
          <div class="form-field">
            <label for="ev-date">Date</label>
            <input type="text" id="ev-date" placeholder="e.g. 1843 or 10 DEC 1845">
          </div>
          <div class="form-field">
            <label for="ev-detail">Detail / Type (optional)</label>
            <input type="text" id="ev-detail" placeholder="e.g. U.S. Citizen, PhD, or event type">
          </div>
          <div class="form-field">
            <label for="ev-place">Place</label>
            <input type="text" id="ev-place" placeholder="City, Region, Country">
          </div>
        </div>
        <button type="button" class="preset-btn" id="insp-add-event" style="margin-top:0.8rem;">+ Add Event</button>
      </div>

      <div class="panel-section">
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

  final statusEl = panelInspector.querySelector('#insp-status') as HTMLElement?;
  final titleEl =
      panelInspector.querySelector('#insp-person-title') as HTMLElement?;

  void applyInspectorFields() {
    _inspectorSaveTimer?.cancel();
    _inspectorSaveTimer = null;

    final currentPerson = currentDoc.individualById(person.id);
    if (currentPerson == null) return;

    final beforeGedcom = currentDoc.toGedcom();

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

    currentPerson.setName(
      prefix: prefix,
      given: given,
      surname: surname,
      suffix: suffix,
    );
    currentPerson.sex = GedcomSex.parse(sexCode);
    currentPerson.occupation = occu;
    currentPerson.note = note;

    void updateEventFields(String tag, String dateVal, String placeVal) {
      final existingRecord = currentPerson.record.firstChild(tag);
      if (dateVal.isEmpty && placeVal.isEmpty) {
        if (existingRecord != null) {
          existingRecord
            ..removeChildren('DATE')
            ..removeChildren('PLAC');
          if ((existingRecord.value == null || existingRecord.value!.isEmpty) &&
              existingRecord.children.isEmpty) {
            currentPerson.record.children.remove(existingRecord);
          }
        }
      } else {
        final ev = currentPerson.ensureEvent(tag);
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

    for (final fam in currentDoc.familiesAsSpouseOf(currentPerson)) {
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

    final afterGedcom = currentDoc.toGedcom();
    if (afterGedcom != beforeGedcom) {
      if (titleEl != null) {
        titleEl.innerHTML =
            '${escapeHtml(currentPerson.displayName)} <span class="badge badge-primary">@${escapeHtml(currentPerson.id)}@</span>'
                .toJS;
      }
      commitDocumentMutation(
        selectPerson: currentPerson.id,
        fitTree: false,
        skipInspector: true,
      );
    }

    if (statusEl != null) {
      statusEl.textContent = 'All changes saved';
      statusEl.classList.remove('warning');
    }
  }

  _flushPendingInspectorSave = applyInspectorFields;

  void scheduleInspectorSave() {
    if (statusEl != null) {
      statusEl.textContent = 'Saving…';
      statusEl.classList.add('warning');
    }
    _inspectorSaveTimer?.cancel();
    _inspectorSaveTimer = Timer(
      const Duration(milliseconds: 800),
      applyInspectorFields,
    );
  }

  const autoSaveSelector =
      '#f-prefix, #f-given, #f-surname, #f-suffix, '
      '#f-birt-date, #f-birt-place, #f-deat-date, #f-deat-place, '
      '#f-occu, #f-note, [data-fam-marr-date], [data-fam-marr-place]';
  final autoFields = panelInspector.querySelectorAll(autoSaveSelector);
  for (var i = 0; i < autoFields.length; i++) {
    final field = autoFields.item(i) as HTMLElement;
    field.addEventListener(
      'input',
      ((Event _) => scheduleInspectorSave()).toJS,
    );
    field.addEventListener('blur', ((Event _) => flushInspectorChanges()).toJS);
  }
  (panelInspector.querySelector('#f-sex') as HTMLSelectElement?)?.onChange
      .listen((_) => flushInspectorChanges());

  // Bind inspector actions
  (panelInspector.querySelector('#insp-jump-editor') as HTMLButtonElement?)
      ?.onClick
      .listen((_) {
        flushInspectorChanges();
        navigateToXref(person.id, scrollEditor: true);
      });

  (panelInspector.querySelector('#insp-delete-person') as HTMLButtonElement?)
      ?.onClick
      .listen((_) {
        _inspectorSaveTimer?.cancel();
        _inspectorSaveTimer = null;
        _flushPendingInspectorSave = null;
        currentDoc.removeIndividual(person.id);
        selectedPersonId = currentDoc.individuals.firstOrNull?.id;
        activeRecordXref = selectedPersonId;
        commitDocumentMutation(fitTree: true);
      });

  (panelInspector.querySelector(
    '#insp-add-event',
  ) as HTMLButtonElement?)?.onClick.listen((_) {
    flushInspectorChanges();
    final target = currentDoc.individualById(person.id);
    if (target == null) return;
    final tag =
        (panelInspector.querySelector('#ev-tag') as HTMLSelectElement).value;
    final date = (panelInspector.querySelector('#ev-date') as HTMLInputElement)
        .value
        .trim();
    final detail = (panelInspector.querySelector(
      '#ev-detail',
    ) as HTMLInputElement).value.trim();
    final place = (panelInspector.querySelector(
      '#ev-place',
    ) as HTMLInputElement).value.trim();
    if (detail.isEmpty && date.isEmpty && place.isEmpty) return;
    final isCustomTag = tag == 'EVEN' || tag == 'FACT';
    target.addEvent(
      tag,
      value: isCustomTag ? null : (detail.isEmpty ? null : detail),
      type: isCustomTag ? (detail.isEmpty ? null : detail) : null,
      date: date,
      place: place,
    );
    commitDocumentMutation(selectPerson: target.id, fitTree: false);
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
        flushInspectorChanges();
        final target = currentDoc.individualById(person.id);
        if (target == null) return;
        target.record.children.remove(extraEvents[idx].record);
        commitDocumentMutation(selectPerson: target.id, fitTree: false);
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
    ..write('<table class="table-interactive"><thead><tr>')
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
    ..write('<table class="table-interactive"><thead><tr>')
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
      ..write('<table class="table-interactive"><thead><tr>')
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
  flushInspectorChanges();
  final target = selectedPerson;
  if (target == null) {
    newPersonAction();
    return;
  }
  final parent = currentDoc.addParentTo(target);
  commitDocumentMutation(selectPerson: parent.id, fitTree: true);
}

void addSpouseAction() {
  flushInspectorChanges();
  final target = selectedPerson;
  if (target == null) {
    newPersonAction();
    return;
  }
  final spouse = currentDoc.addSpouseTo(target);
  commitDocumentMutation(selectPerson: spouse.id, fitTree: true);
}

void addChildAction() {
  flushInspectorChanges();
  final target = selectedPerson;
  if (target == null) {
    newPersonAction();
    return;
  }
  final child = currentDoc.addChildTo(target);
  commitDocumentMutation(selectPerson: child.id, fitTree: true);
}

void newPersonAction() {
  flushInspectorChanges();
  final person = currentDoc.addIndividual(givenName: 'New', surname: 'Person');
  commitDocumentMutation(selectPerson: person.id, fitTree: true);
}

// --- Presets & Import/Export ---

void setActivePresetButton(HTMLButtonElement? activeBtn) {
  for (final btn in [btnAda, btnTudor, btnStarter, btnEmpty]) {
    btn.classList.toggle('active', btn == activeBtn);
  }
}

Future<String> fetchPresetSource(String key) async {
  final cached = presetCache[key];
  if (cached != null) return cached;

  final embedded = document.querySelector('script[data-gedcom-sample="$key"]');
  final embeddedText = embedded?.textContent;
  if (embeddedText != null && embeddedText.trim().isNotEmpty) {
    final normalized = embeddedText.trim();
    presetCache[key] = normalized;
    return normalized;
  }

  final url = presetFiles[key];
  if (url == null) {
    throw ArgumentError.value(key, 'key', 'Unknown sample GEDCOM preset.');
  }

  final response = await window.fetch(url.toJS).toDart;
  if (!response.ok) {
    final statusDetail = response.statusText.isEmpty
        ? ''
        : ' ${response.statusText}';
    throw StateError(
      'Failed to load $url: HTTP ${response.status}$statusDetail',
    );
  }
  final text = (await response.text().toDart).toDart;
  presetCache[key] = text;
  return text;
}

Future<void> loadPreset(
  String key,
  HTMLButtonElement button, {
  String? initialFocus,
}) async {
  final token = ++_presetLoadToken;
  _inspectorSaveTimer?.cancel();
  _inspectorSaveTimer = null;
  _flushPendingInspectorSave = null;
  setActivePresetButton(button);
  if (!presetCache.containsKey(key)) {
    stats.textContent = 'Loading sample…';
  }

  final String source;
  try {
    source = await fetchPresetSource(key);
  } on Object catch (error) {
    if (token != _presetLoadToken) return;
    parseError.style.display = 'block';
    parseError.textContent = 'Could not load sample GEDCOM file: $error';
    stats.textContent = 'Failed to load sample.';
    return;
  }
  if (token != _presetLoadToken) return;

  input.value = source;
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
  flushInspectorChanges();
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

void setupVisualizationInteractions() {
  _setupContainerDelegation(treeCanvas, checkDrag: true);
  _setupContainerDelegation(fanCanvas);
  _setupContainerDelegation(timelineCanvas);
  _setupContainerDelegation(kinshipCanvas);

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
    final nextScale = (viewScale * factor).clamp(0.08, 3.0);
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

  input.onInput.listen((_) {
    _inspectorSaveTimer?.cancel();
    _inspectorSaveTimer = null;
    parseAndRender(fitTree: false);
  });
  input.onClick.listen(handleEditorClick);
  input.onKeyUp.listen((_) => syncActiveRecordFromCursor());

  // Re-fit tree if it was updated while the Visualizations tab was hidden.
  final firstTabButton =
      document.querySelector('.tab-buttons > button') as HTMLButtonElement?;
  firstTabButton?.onClick.listen((_) {
    if (activeVizMode == 'graph' && needsTreeFit) fitTreeToCanvas();
  });

  // Visualization mode switchers
  btnVizGraph.onClick.listen((_) => setVizMode('graph'));
  btnVizFan.onClick.listen((_) => setVizMode('fan'));
  btnVizTimeline.onClick.listen((_) => setVizMode('timeline'));
  btnVizKinship.onClick.listen((_) => setVizMode('kinship'));
  selectFanGens.onChange.listen((_) => renderFanChart());
  selectTimelineSort.onChange.listen((_) => renderTimeline());
  checkTimelineUndated.onChange.listen((_) => renderTimeline());
  kinshipFrom.onChange.listen((_) => renderKinshipPath());
  kinshipTo.onChange.listen((_) => renderKinshipPath());
  btnKinshipSwap.onClick.listen((_) {
    final a = kinshipFrom.value;
    final b = kinshipTo.value;
    kinshipFrom.value = b;
    kinshipTo.value = a;
    renderKinshipPath();
  });

  // Presets
  btnAda.onClick.listen(
    (_) => unawaited(loadPreset('ada', btnAda, initialFocus: 'I5')),
  );
  btnTudor.onClick.listen(
    (_) => unawaited(loadPreset('tudor', btnTudor, initialFocus: 'I5')),
  );
  btnStarter.onClick.listen(
    (_) => unawaited(loadPreset('starter', btnStarter, initialFocus: 'I3')),
  );
  btnEmpty.onClick.listen(
    (_) => unawaited(loadPreset('empty', btnEmpty, initialFocus: 'I1')),
  );

  // File import / export
  fileImport.onChange.listen((_) {
    final file = fileImport.files?.item(0);
    if (file == null) return;
    final reader = FileReader();
    reader.onLoadEnd.listen((_) {
      final text = (reader.result as JSString?)?.toDart;
      if (text != null) {
        _inspectorSaveTimer?.cancel();
        _inspectorSaveTimer = null;
        _flushPendingInspectorSave = null;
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

  setupVisualizationInteractions();

  // Default preset centered on Ada Lovelace
  unawaited(loadPreset('ada', btnAda, initialFocus: 'I5'));
}
