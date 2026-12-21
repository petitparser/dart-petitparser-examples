import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';
import 'package:petitparser_examples/src/workbench/compiler.dart';
import 'package:petitparser_examples/src/workbench/dependency_graph.dart';
import 'package:petitparser_examples/src/workbench/diagnostics.dart';
import 'package:petitparser_examples/src/workbench/escaping.dart';
import 'package:petitparser_examples/src/workbench/generator.dart'
    deferred as generator_lib;
import 'package:petitparser_examples/src/workbench/generator_model.dart';
import 'package:petitparser_examples/src/workbench/model.dart';
import 'package:petitparser_examples/src/workbench/optimizer.dart'
    deferred as optimizer_lib;
import 'package:petitparser_examples/src/workbench/optimizer_model.dart';
import 'package:petitparser_examples/src/workbench/peg/peg_grammar.dart';
import 'package:petitparser_examples/src/workbench/peg/peg_highlighter.dart';
import 'package:petitparser_examples/src/workbench/peg/peg_lexer.dart';
import 'package:petitparser_examples/src/workbench/peg/peg_navigation.dart';
import 'package:petitparser_examples/src/workbench/peg/peg_printer.dart';
import 'package:petitparser_examples/src/workbench/railroad.dart';
import 'package:petitparser_examples/src/workbench/refactorings.dart';
import 'package:web/web.dart';

import 'canvas_controller.dart';
import 'formats.dart';
import 'helpers.dart';
import 'icons.dart';
import 'playground_views.dart';
import 'presets.dart';
import 'storage.dart';
import 'tabs_a11y.dart';

part 'editor_part.dart';
part 'import_export_part.dart';
part 'inspector_part.dart';
part 'layout_part.dart';
part 'menus_part.dart';
part 'properties_part.dart';
part 'tests_part.dart';

const _maxUndoEntries = 200;
const _autoSelectRailroadThreshold = 40;

enum _TestStatus { pass, fail, warning }

final class _TestRunOutcome {
  const new({
    required this.status,
    required this.succeeded,
    required this.steps,
    required this.elapsedUs,
    required this.detail,
    this.partial = false,
  });

  final _TestStatus status;
  final bool succeeded;
  final int steps;
  final int elapsedUs;
  final String detail;
  final bool partial;
}

final class _UndoSnapshot {
  const new({
    required this.grammar,
    required this.input,
    required this.selectedRule,
    required this.selectionStart,
    required this.selectionEnd,
  });

  final String grammar;
  final String input;
  final String? selectedRule;
  final int selectionStart;
  final int selectionEnd;
}

extension _SafeMouseCoords on MouseEvent {
  @JS('clientX')
  external num get _rawClientX;

  @JS('clientY')
  external num get _rawClientY;

  double get clientXDouble => _rawClientX.toDouble();
  double get clientYDouble => _rawClientY.toDouble();
}

@JS('CSS.supports')
external bool _cssSupports(String conditionText);

@JS('document.execCommand')
external bool _execCommand(String command);

bool _supportsAnchorPositioning() {
  try {
    return _cssSupports('position-area: block-end');
  } on Object {
    return false;
  }
}

bool _isMacPlatform() {
  try {
    final platform = window.navigator.platform.toLowerCase();
    final ua = window.navigator.userAgent.toLowerCase();
    return platform.contains('mac') || ua.contains('macintosh');
  } on Object {
    return false;
  }
}

final class _WorkbenchApp {
  final _app = document.getElementById('wb-app') as HTMLElement;
  final _workspace = document.getElementById('wb-workspace') as HTMLElement;
  final _sidebar = document.getElementById('wb-sidebar') as HTMLElement;
  final _inspector = document.getElementById('wb-inspector') as HTMLElement;
  final _propertiesPane =
      document.getElementById('wb-properties') as HTMLElement;
  final _drawerBackdrop =
      document.getElementById('wb-drawer-backdrop') as HTMLElement;
  final _resizerLeft = document.getElementById('resizer-left') as HTMLElement;
  final _resizerRight = document.getElementById('resizer-right') as HTMLElement;
  final _resizerBottom =
      document.getElementById('resizer-bottom') as HTMLElement;
  final _resizerPlayground =
      document.getElementById('resizer-playground') as HTMLElement;
  final _playgroundPanel =
      document.getElementById('wb-playground-panel') as HTMLElement;
  final _pgInputWrap =
      document.getElementById('wb-pg-input-wrap') as HTMLElement;

  final _toggleLeftBtn =
      document.getElementById('toggle-left-btn') as HTMLButtonElement;
  final _toggleBottomBtn =
      document.getElementById('toggle-bottom-btn') as HTMLButtonElement;
  final _toggleRightBtn =
      document.getElementById('toggle-right-btn') as HTMLButtonElement;
  final _closeLeftBtn =
      document.getElementById('close-left-btn') as HTMLButtonElement;
  final _closeBottomBtn =
      document.getElementById('close-bottom-btn') as HTMLButtonElement;
  final _closeRightBtn =
      document.getElementById('close-right-btn') as HTMLButtonElement;

  final _menuFileBtn =
      document.getElementById('menu-file-btn') as HTMLButtonElement;
  final _menuFilePanel =
      document.getElementById('menu-file-panel') as HTMLElement;
  final _menuNewBtn =
      document.getElementById('menu-new-btn') as HTMLButtonElement;
  final _menuDuplicateBtn =
      document.getElementById('menu-duplicate-btn') as HTMLButtonElement;
  final _menuOpenBtn =
      document.getElementById('menu-open-btn') as HTMLButtonElement;
  final _menuOpenPanel =
      document.getElementById('menu-open-panel') as HTMLElement;
  final _menuExamplesBtn =
      document.getElementById('menu-examples-btn') as HTMLButtonElement;
  final _menuExamplesPanel =
      document.getElementById('menu-examples-panel') as HTMLElement;
  final _examplesMenuList =
      document.getElementById('examples-menu-list') as HTMLElement;
  final _menuEditBtn =
      document.getElementById('menu-edit-btn') as HTMLButtonElement;
  final _menuEditPanel =
      document.getElementById('menu-edit-panel') as HTMLElement;
  final _editUndoBtn =
      document.getElementById('edit-undo-btn') as HTMLButtonElement;
  final _editRedoBtn =
      document.getElementById('edit-redo-btn') as HTMLButtonElement;
  final _editFindBtn =
      document.getElementById('edit-find-btn') as HTMLButtonElement;
  final _editCommentBtn =
      document.getElementById('edit-comment-btn') as HTMLButtonElement;
  final _editRenameBtn =
      document.getElementById('edit-rename-btn') as HTMLButtonElement;
  final _editInlineBtn =
      document.getElementById('edit-inline-btn') as HTMLButtonElement;
  final _editExtractBtn =
      document.getElementById('edit-extract-btn') as HTMLButtonElement;
  final _editRemoveUnusedBtn =
      document.getElementById('edit-remove-unused-btn') as HTMLButtonElement;
  final _editSortBtn =
      document.getElementById('edit-sort-btn') as HTMLButtonElement;
  final _editFormatBtn =
      document.getElementById('edit-format-btn') as HTMLButtonElement;
  final _menuImportBtn =
      document.getElementById('menu-import-btn') as HTMLButtonElement;
  final _menuExportBtn =
      document.getElementById('menu-export-btn') as HTMLButtonElement;
  final _menuShareBtn =
      document.getElementById('menu-share-btn') as HTMLButtonElement;
  final _savedList = document.getElementById('saved-list') as HTMLElement;

  final _undoBtn = document.getElementById('undo-btn') as HTMLButtonElement;
  final _redoBtn = document.getElementById('redo-btn') as HTMLButtonElement;

  final _helpBtn = document.getElementById('help-btn') as HTMLButtonElement;
  final _helpDialog =
      document.getElementById('help-dialog') as HTMLDialogElement;
  final _aboutBtn = document.getElementById('about-btn') as HTMLButtonElement;
  final _aboutDialog =
      document.getElementById('about-dialog') as HTMLDialogElement;
  final _confirmDialog =
      document.getElementById('confirm-dialog') as HTMLDialogElement;
  final _confirmTitle =
      document.getElementById('confirm-dialog-title') as HTMLElement;
  final _confirmMessage =
      document.getElementById('confirm-dialog-message') as HTMLElement;
  final _confirmCancelBtn =
      document.getElementById('confirm-cancel-btn') as HTMLButtonElement;
  final _confirmOkBtn =
      document.getElementById('confirm-ok-btn') as HTMLButtonElement;

  final _compileStats = document.getElementById('compile-stats') as HTMLElement;
  final _selectedRuleStatus =
      document.getElementById('selected-rule-status') as HTMLElement;
  final _statusToast = document.getElementById('status-toast') as HTMLElement;
  final _diagnosticsBanner =
      document.getElementById('diagnostics-banner') as HTMLDetailsElement;
  final _diagnosticsSummary =
      document.getElementById('diagnostics-summary') as HTMLElement;
  final _diagnosticsList =
      document.getElementById('diagnostics-list') as HTMLElement;

  final _ruleCount = document.getElementById('rule-count') as HTMLElement;
  final _ruleFilter =
      document.getElementById('rule-filter') as HTMLInputElement;
  final _ruleList = document.getElementById('rule-list') as HTMLElement;
  final _rulePropsName =
      document.getElementById('rule-props-name') as HTMLElement;
  final _rulePropsMeta =
      document.getElementById('rule-props-meta') as HTMLElement;
  final _propsTabs = document.getElementById('props-tabs') as HTMLElement;
  final _propsCountDeps =
      document.getElementById('props-count-deps') as HTMLElement;
  final _propsCountRefs =
      document.getElementById('props-count-refs') as HTMLElement;
  final _propsCountFirst =
      document.getElementById('props-count-first') as HTMLElement;
  final _propsCountFollow =
      document.getElementById('props-count-follow') as HTMLElement;
  final _propsCountProblems =
      document.getElementById('props-count-problems') as HTMLElement;
  final _propsCountOpt =
      document.getElementById('props-count-opt') as HTMLElement;
  final _propsCountParams =
      document.getElementById('props-count-params') as HTMLElement;
  final _propsCountCycle =
      document.getElementById('props-count-cycle') as HTMLElement;
  final _rulePropsBody =
      document.getElementById('rule-props-body') as HTMLElement;

  final _grammarNameInput =
      document.getElementById('grammar-name-input') as HTMLInputElement;
  final _saveStatusBtn =
      document.getElementById('save-status-btn') as HTMLButtonElement;
  final _addRuleBtn =
      document.getElementById('add-rule-btn') as HTMLButtonElement;
  final _ruleFilterChips =
      document.getElementById('rule-filter-chips') as HTMLElement;
  final _cursorPosStatus =
      document.getElementById('cursor-pos-status') as HTMLElement;
  final _editorFindBar =
      document.getElementById('editor-find-bar') as HTMLElement;
  final _editorFindInput =
      document.getElementById('editor-find-input') as HTMLInputElement;
  final _editorFindCaseBtn =
      document.getElementById('editor-find-case') as HTMLButtonElement;
  final _editorFindCount =
      document.getElementById('editor-find-count') as HTMLElement;
  final _editorFindPrevBtn =
      document.getElementById('editor-find-prev') as HTMLButtonElement;
  final _editorFindNextBtn =
      document.getElementById('editor-find-next') as HTMLButtonElement;
  final _editorReplaceToggleBtn =
      document.getElementById('editor-replace-toggle') as HTMLButtonElement;
  final _editorFindCloseBtn =
      document.getElementById('editor-find-close') as HTMLButtonElement;
  final _editorReplaceRow =
      document.getElementById('editor-replace-row') as HTMLElement;
  final _editorReplaceInput =
      document.getElementById('editor-replace-input') as HTMLInputElement;
  final _editorReplaceOneBtn =
      document.getElementById('editor-replace-one') as HTMLButtonElement;
  final _editorReplaceAllBtn =
      document.getElementById('editor-replace-all') as HTMLButtonElement;
  final _grammarGutter =
      document.getElementById('grammar-gutter') as HTMLElement;
  final _grammarHighlight =
      document.getElementById('grammar-highlight') as HTMLElement;
  final _grammarEditor =
      document.getElementById('grammar-editor') as HTMLTextAreaElement;
  final _grammarError = document.getElementById('grammar-error') as HTMLElement;

  final _inspectorTabs =
      document.getElementById('inspector-tabs') as HTMLElement;
  final _playgroundTabs =
      document.getElementById('playground-tabs') as HTMLElement;
  final _exportTabs = document.getElementById('export-tabs') as HTMLElement;

  final _lintBadge = document.getElementById('lint-badge') as HTMLElement;
  final _lintFilterError =
      document.getElementById('lint-filter-error') as HTMLInputElement;
  final _lintFilterWarning =
      document.getElementById('lint-filter-warning') as HTMLInputElement;
  final _lintFilterInfo =
      document.getElementById('lint-filter-info') as HTMLInputElement;
  final _lintSummary = document.getElementById('lint-summary') as HTMLElement;
  final _optBadge = document.getElementById('opt-badge') as HTMLElement;

  final _rrScope = document.getElementById('rr-scope') as HTMLSelectElement;
  final _rrScopeInfo = document.getElementById('rr-scope-info') as HTMLElement;
  final _rrZoomOut =
      document.getElementById('rr-zoom-out') as HTMLButtonElement;
  final _rrZoomReset =
      document.getElementById('rr-zoom-reset') as HTMLButtonElement;
  final _rrZoomIn = document.getElementById('rr-zoom-in') as HTMLButtonElement;
  final _rrZoomFit =
      document.getElementById('rr-zoom-fit') as HTMLButtonElement;
  final _railroadOutput =
      document.getElementById('railroad-output') as HTMLElement;

  final _dgScope = document.getElementById('dg-scope') as HTMLSelectElement;
  final _dgLayout = document.getElementById('dg-layout') as HTMLSelectElement;
  final _dgZoomOut =
      document.getElementById('dg-zoom-out') as HTMLButtonElement;
  final _dgZoomReset =
      document.getElementById('dg-zoom-reset') as HTMLButtonElement;
  final _dgZoomIn = document.getElementById('dg-zoom-in') as HTMLButtonElement;
  final _dgZoomFit =
      document.getElementById('dg-zoom-fit') as HTMLButtonElement;
  final _dgCopyMenuBtn =
      document.getElementById('dg-copy-menu-btn') as HTMLButtonElement;
  final _dgCopyMenuPanel =
      document.getElementById('dg-copy-menu-panel') as HTMLElement;
  final _dgCopyDotBtn =
      document.getElementById('dg-copy-dot-btn') as HTMLButtonElement;
  final _dgCopyMermaidBtn =
      document.getElementById('dg-copy-mermaid-btn') as HTMLButtonElement;
  final _dgCopySvgBtn =
      document.getElementById('dg-copy-svg-btn') as HTMLButtonElement;
  final _depsOutput = document.getElementById('deps-output') as HTMLElement;

  final _linterOutput = document.getElementById('linter-output') as HTMLElement;

  final _optStats = document.getElementById('opt-stats') as HTMLElement;
  final _optApplyBtn =
      document.getElementById('opt-apply-btn') as HTMLButtonElement;
  final _optimizerOutput =
      document.getElementById('optimizer-output') as HTMLElement;

  final _exRuleSelect =
      document.getElementById('ex-rule-select') as HTMLSelectElement;
  final _exSeed = document.getElementById('ex-seed') as HTMLInputElement;
  final _exRandomSeedBtn =
      document.getElementById('ex-random-seed-btn') as HTMLButtonElement;
  final _exDepth = document.getElementById('ex-depth') as HTMLInputElement;
  final _exRepeat = document.getElementById('ex-repeat') as HTMLInputElement;
  final _exCount = document.getElementById('ex-count') as HTMLInputElement;
  final _examplesOutput =
      document.getElementById('examples-output') as HTMLElement;

  final _pgRuleSelect =
      document.getElementById('pg-rule-select') as HTMLSelectElement;
  final _pgRulesOnly =
      document.getElementById('pg-rules-only') as HTMLInputElement;
  final _pgHeatmapToggle =
      document.getElementById('pg-heatmap-toggle') as HTMLInputElement;
  final _pgOptimized =
      document.getElementById('pg-optimized') as HTMLInputElement;
  final _pgMaxSteps =
      document.getElementById('pg-max-steps') as HTMLSelectElement;
  final _pgSettingsBtn =
      document.getElementById('pg-settings-btn') as HTMLButtonElement;
  final _pgSettingsPopover =
      document.getElementById('pg-settings-popover') as HTMLElement;
  final _pgStats = document.getElementById('pg-stats') as HTMLElement;
  final _pgInputHighlight =
      document.getElementById('pg-input-highlight') as HTMLElement;
  final _pgInput = document.getElementById('pg-input') as HTMLTextAreaElement;
  final _pgTests = document.getElementById('pg-tests') as HTMLElement;
  final _pgTestsBadge =
      document.getElementById('pg-tests-badge') as HTMLElement;

  final _extractDialog =
      document.getElementById('extract-dialog') as HTMLDialogElement;
  final _extractPreview =
      document.getElementById('extract-preview') as HTMLElement;
  final _extractNameInput =
      document.getElementById('extract-name-input') as HTMLInputElement;
  final _extractError = document.getElementById('extract-error') as HTMLElement;
  final _extractConfirmBtn =
      document.getElementById('extract-confirm-btn') as HTMLButtonElement;
  final _dropOverlay =
      document.getElementById('wb-drop-overlay') as HTMLElement;

  final _importDialog =
      document.getElementById('import-dialog') as HTMLDialogElement;
  final _importFormat =
      document.getElementById('import-format') as HTMLSelectElement;
  final _importFile =
      document.getElementById('import-file') as HTMLInputElement;
  final _importFileName =
      document.getElementById('import-file-name') as HTMLElement;
  final _importTextarea =
      document.getElementById('import-textarea') as HTMLTextAreaElement;
  final _importError = document.getElementById('import-error') as HTMLElement;
  final _importApplyBtn =
      document.getElementById('import-apply-btn') as HTMLButtonElement;

  final _exportDialog =
      document.getElementById('export-dialog') as HTMLDialogElement;
  final _exportOptionsBar =
      document.getElementById('export-options-bar') as HTMLElement;
  final _exportOptimized =
      document.getElementById('export-optimized') as HTMLInputElement;
  final _exportIncludeActions =
      document.getElementById('export-include-actions') as HTMLInputElement;
  final _exportWarning =
      document.getElementById('export-warning') as HTMLElement;
  final _exportTextarea =
      document.getElementById('export-textarea') as HTMLTextAreaElement;
  final _exportCopyBtn =
      document.getElementById('export-copy-btn') as HTMLButtonElement;
  final _exportDownloadBtn =
      document.getElementById('export-download-btn') as HTMLButtonElement;

  late final PlaygroundViews _playgroundViews;
  late final SvgCanvasController _railroadCanvas;
  late final SvgCanvasController _depsCanvas;

  GrammarModel? _model;
  CompiledGrammar? _compiled;
  DependencyGraphModel? _depGraph;
  OptimizationResult? _optimization;
  PlaygroundResult? _lastPlayground;
  List<GeneratedExample> _lastExamples = const [];
  List<GrammarTestCase> _testCases = [];
  Map<int, _TestRunOutcome> _testResults = {};
  bool _dirtyTests = false;
  bool _testsStale = false;
  bool _testsFailedOnly = false;
  Timer? _testEditTimer;
  (int start, int end)? _pendingExtractRange;
  int _dragDepth = 0;
  String _lastExamplesRule = '';
  List<String>? _importedFileContents;
  bool _committingGrammarName = false;
  bool _cancelNameEdit = false;
  String? _selectedRule;
  String? _lastRulePropsName;
  String _activePropsTab = 'railroad';
  String _currentGrammarName = 'Arithmetic';
  String? _savedName;
  String _sourceKind = 'example';
  String _exportKind = 'dart';
  int _exportRequestToken = 0;
  int _toolsOptRequestToken = 0;
  int _propsOptRequestToken = 0;
  int _genRequestToken = 0;
  int _pgRunToken = 0;
  Future<OptimizationResult?>? _inFlightOptFuture;
  ({int line, int column})? _syntaxErrorLocation;
  Completer<bool>? _confirmCompleter;

  // Cached tokens, highlight state, gutter count, and rule definitions.
  String? _cachedTokensSource;
  List<PegToken> _cachedTokens = const [];
  String? _cachedDefsSource;
  List<PegRuleDefinition> _cachedRuleDefs = const [];
  String? _lastHighlightedSource;
  String? _lastHighlightedRule;
  String _lastGutterSignature = '';
  String _ruleFilterKind = 'all';
  bool _findCaseSensitive = false;
  List<({int start, int end})> _findMatches = const [];
  int _findActiveIndex = -1;

  // Lazy library load flags.
  bool _optimizerLibLoaded = false;
  bool _generatorLibLoaded = false;

  // Lazy per-panel dirty flags.
  bool _dirtyRuleList = true;
  bool _dirtyRuleProps = true;
  bool _dirtyRailroad = true;
  bool _railroadNeedsScroll = false;
  bool _dirtyDeps = true;
  bool _dirtyLinter = true;
  bool _dirtyOptimizer = true;
  bool _dirtyExamples = true;
  bool _dirtyPlayground = true;
  bool _dirtyPlaygroundSelection = false;
  bool _highlightQueued = false;
  int _depsRenderToken = 0;
  int _exampleLoadToken = 0;
  bool _rrScopeManualOverride = false;
  bool _dgScopeManualOverride = false;

  // Layout & mobile drawer state.
  bool _leftVisible = true;
  bool _rightVisible = true;
  bool _bottomVisible = true;
  double _leftWidthPx = 230;
  double _rightWidthPx = 540;
  double _bottomHeightPx = 190;
  double _pgInputHeightPx = 120;
  String? _mobileDrawer;

  // Undo / Redo history.
  final List<_UndoSnapshot> _undoStack = [];
  final List<_UndoSnapshot> _redoStack = [];
  Timer? _undoCoalesceTimer;

  Timer? _compileTimer;
  Timer? _cursorTimer;
  Timer? _lazyAnalysisTimer;
  Timer? _pgTimer;
  Timer? _toastTimer;
  Timer? _submenuTimer;

  Future<void> start() async {
    _playgroundViews = PlaygroundViews(
      pgResult: document.getElementById('pg-result') as HTMLElement,
      pgTrace: document.getElementById('pg-trace') as HTMLElement,
      pgDiagnose: document.getElementById('pg-diagnose') as HTMLElement,
      pgProfile: document.getElementById('pg-profile') as HTMLElement,
      pgBacktrack: document.getElementById('pg-backtrack') as HTMLElement,
      pgProgress: document.getElementById('pg-progress') as HTMLElement,
      onSelectRule: _selectRule,
      onHighlightInputRange: _highlightInputRange,
      onActivateInspectorTab: _activateInspectorTab,
      onActivateSubtab: _activatePlaygroundTab,
      onToggleProfileBadges: (_) => _patchRuleHitBadges(),
      onAddTestFromInput: _addTestCaseFromPlaygroundInput,
      selectedRuleGetter: () => _selectedRule,
    );
    _playgroundViews.wireDelegatedEvents();

    _railroadCanvas = SvgCanvasController(
      _railroadOutput,
      zoomResetBtn: _rrZoomReset,
    )..wire();
    _depsCanvas = SvgCanvasController(_depsOutput, zoomResetBtn: _dgZoomReset)
      ..wire();

    _applyPlatformShortcuts();
    _restoreLayout();
    _applyLayout();
    _renderExamplesMenu();
    _wireMenus();
    _wireTabs();
    _wirePaneControls();
    _wireDialogLightDismiss();
    _wireConfirmDialog();
    _wireExtractDialog();
    _wireDragAndDropImport();
    _wireDelegatedContainers();
    _wireEvents();
    _renderTestCases();
    _renderSavedList();

    final loaded =
        await _tryLoadFromHash() ||
        await _tryLoadExampleFromUrl() ||
        _tryRestoreLastSaved() ||
        _tryRestoreDraft();
    if (!loaded) {
      await _loadExample(defaultExampleId);
    }
    _resetHistory();
  }

  void _applyModel(GrammarModel model, {bool autoScopeRailroad = false}) {
    _grammarEditor.value = printPeg(model);
    _updateHighlightImmediate();
    _compileModel(model, autoScopeRailroad: autoScopeRailroad);
  }

  void _compileFromEditor({String? name, bool autoScopeRailroad = false}) {
    _updateHighlightImmediate();
    final source = _grammarEditor.value;
    try {
      final model = parsePeg(source, name: name ?? _currentGrammarName);
      if (model.definitionName != null && _savedName == null) {
        _syncDraftDisplayName(model.name);
      }
      _syntaxErrorLocation = null;
      _grammarError.hidden = true.toJS;
      _grammarError.classList.remove('wb-error-clickable');
      _compileModel(model, autoScopeRailroad: autoScopeRailroad);
      _updateGutter();
    } on ParserException catch (error) {
      final loc = error.failure.location;
      _syntaxErrorLocation = loc;
      _updateGutter();
      _grammarError.hidden = false.toJS;
      _grammarError.classList.add('wb-error-clickable');
      _grammarError.title =
          'Click to jump to line ${loc.line}, column ${loc.column}';
      _grammarError.textContent =
          'PEG syntax error at ${error.failure.toPositionString()}: ${error.message}';
      _compileStats.textContent =
          'Syntax error at ${error.failure.toPositionString()}';
    }
  }

  void _compileModel(GrammarModel model, {bool autoScopeRailroad = false}) {
    final sw = Stopwatch()..start();
    final compiled = compileGrammar(model);
    final depGraph = buildDependencyGraph(model);
    sw.stop();

    _model = model;
    _compiled = compiled;
    _depGraph = depGraph;
    _optimization = null;
    _inFlightOptFuture = null;
    _lastPlayground = null;
    _testResults = {};
    _updateTestsBadge();

    if (autoScopeRailroad || !_rrScopeManualOverride) {
      _rrScope.value = model.rules.length > _autoSelectRailroadThreshold
          ? 'selected'
          : 'all';
    }
    if (autoScopeRailroad || !_dgScopeManualOverride) {
      _dgScope.value = model.rules.length > _autoSelectRailroadThreshold
          ? '1'
          : 'all';
    }

    final prevSelected = _selectedRule;
    if (_selectedRule == null || model.ruleByName(_selectedRule!) == null) {
      _selectedRule = compiled.startRule;
    }
    if (_selectedRule != prevSelected) {
      _syncHighlightSelectedRule(prevSelected, _selectedRule);
    }
    _selectedRuleStatus.textContent = _selectedRule == null
        ? ''
        : 'Rule: $_selectedRule';
    _updateRulePropsHeader(_selectedRule);

    final errors = compiled.lintIssues
        .where((i) => i.type == LinterType.error)
        .length;
    final warnings = compiled.lintIssues
        .where((i) => i.type == LinterType.warning)
        .length;
    final infoPart = compiled.hasComputedInfoLints
        ? ', ${compiled.infoLintIssues.length} info'
        : '';
    _compileStats.textContent =
        '${model.rules.length} rules · $errors error(s), $warnings warning(s)'
        '$infoPart · ${sw.elapsedMicroseconds} µs';
    _ruleCount.textContent = '${model.rules.length}';

    final warnErrCount = errors + warnings;
    _lintBadge.textContent = '$warnErrCount';
    _lintBadge.className =
        'wb-pill '
        '${errors > 0
            ? 'wb-pill-error'
            : warnings > 0
            ? 'wb-pill-warn'
            : 'wb-pill-ok'}';

    _optBadge.textContent = '–';
    _optBadge.className = 'wb-pill';

    _renderDiagnostics(compiled.diagnostics);
    _populateRuleSelect(_pgRuleSelect, model, compiled.startRule);
    _populateRuleSelect(
      _exRuleSelect,
      model,
      _selectedRule ?? compiled.startRule,
    );

    _dirtyRuleList = true;
    _dirtyRuleProps = true;
    _dirtyRailroad = true;
    _railroadNeedsScroll = true;
    _dirtyDeps = true;
    _dirtyLinter = true;
    _dirtyOptimizer = true;
    _dirtyExamples = true;
    _dirtyPlayground = true;
    _dirtyPlaygroundSelection = false;

    _flushLeftPane();
    _flushRuleProperties();
    _flushActiveInspectorTab();
    if (_isRightPaneVisible() &&
        _activeInspectorTabName() == 'playground' &&
        _activePlaygroundSubtabName() == 'tests') {
      unawaited(_runAllTestCasesAsync());
    } else {
      _dirtyTests = true;
      _testsStale = true;
      _updateTestsBadge();
    }
  }

  void _selectRule(
    String name, {
    bool revealInEditor = true,
    bool focusEditorRule = false,
  }) {
    if (_model?.ruleByName(name) == null) return;
    final previous = _selectedRule;
    _selectedRule = name;
    _selectedRuleStatus.textContent = 'Rule: $name';
    _updateRulePropsHeader(name);

    if (previous != name) {
      _syncHighlightSelectedRule(previous, name);
      _syncRuleListSelection(name);
      if (_rrScope.value == 'selected') {
        _dirtyRailroad = true;
      } else {
        _syncRailroadSelection(name, scrollToSelected: true);
      }
      _syncDependencyGraphSelection(name);
      if (_dgScope.value != 'all') {
        _dirtyDeps = true;
      }

      _dirtyRuleProps = true;
      _dirtyPlaygroundSelection = true;
      if (_model?.ruleByName(name)?.parameters.isEmpty == true &&
          _exRuleSelect.value != name) {
        _exRuleSelect.value = name;
        _dirtyExamples = true;
      }

      _lazyAnalysisTimer?.cancel();
      final needsRuleProps = _isBottomPaneVisible();
      final tab = _activeInspectorTabName();
      final needsInspector =
          _isRightPaneVisible() &&
          (tab == 'examples' || tab == 'playground' || tab == 'railroad');
      if (needsRuleProps || needsInspector) {
        _lazyAnalysisTimer = Timer(const Duration(milliseconds: 60), () {
          _flushRuleProperties();
          if (_isRightPaneVisible()) _flushActiveInspectorTab();
        });
      }
    } else if (_rrScope.value == 'all') {
      _syncRailroadSelection(name, scrollToSelected: true);
    }

    if (revealInEditor) {
      _revealRuleInEditor(name, focusRule: focusEditorRule);
    }
  }

  Future<bool> _tryLoadExampleFromUrl() async {
    final id = parseExampleDeepLink(
      search: window.location.search,
      hash: window.location.hash,
    );
    if (id == null || exampleById(id) == null) return false;
    return _loadExample(id);
  }

  Future<bool> _tryLoadFromHash() async {
    final payload = await decodeShareHash(window.location.hash);
    if (payload == null) return false;
    writeActiveSavedName(null);
    _rrScopeManualOverride = false;
    _setGrammarIdentity(
      null,
      displayName: payload.name ?? 'Shared',
      sourceKind: 'unsaved',
    );
    _grammarEditor.value = payload.grammar;
    _pgInput.value = payload.input;
    _testCases = List<GrammarTestCase>.of(payload.testCases);
    _testResults = {};
    _dirtyTests = true;
    _testsStale = _testCases.isNotEmpty;
    _compileFromEditor(name: _currentGrammarName, autoScopeRailroad: true);
    _autoSave();
    return true;
  }

  bool _tryRestoreLastSaved() {
    final name = readActiveSavedName();
    if (name == null) return false;
    final entry = readSavedEntries()[name];
    if (entry == null) return false;
    _rrScopeManualOverride = false;
    _setGrammarIdentity(name);
    _grammarEditor.value = entry.grammar;
    _pgInput.value = entry.input;
    _testCases = List<GrammarTestCase>.of(entry.testCases);
    _testResults = {};
    _compileFromEditor(name: name, autoScopeRailroad: true);
    return true;
  }

  bool _tryRestoreDraft() {
    final draft = readDraft();
    if (draft == null) return false;
    _rrScopeManualOverride = false;
    _setGrammarIdentity(
      null,
      displayName: draft.displayName,
      sourceKind: draft.sourceKind,
    );
    _grammarEditor.value = draft.grammar;
    _pgInput.value = draft.input;
    _testCases = List<GrammarTestCase>.of(draft.testCases);
    _testResults = {};
    _compileFromEditor(name: draft.displayName, autoScopeRailroad: true);
    return true;
  }

  final _copyResetTimers = Expando<Timer>();
  final _copyOriginalSvgs = Expando<Element>();

  Future<void> _copyText(
    String text,
    String toastMessage, {
    HTMLButtonElement? button,
  }) async {
    var copied = false;
    try {
      await window.navigator.clipboard.writeText(text).toDart;
      copied = true;
    } on Object {
      copied = _copyViaExecCommand(text);
    }
    if (copied) {
      _showToast(toastMessage);
      if (button != null) {
        _flashCopiedButton(button);
      }
    } else {
      _showToast('Clipboard write blocked by browser');
    }
  }

  bool _copyViaExecCommand(String text) {
    final host = document.querySelector('dialog[open]') ?? document.body;
    if (host == null) return false;
    final area = document.createElement('textarea') as HTMLTextAreaElement;
    area.value = text;
    area.readOnly = true;
    area.style
      ..position = 'fixed'
      ..top = '-9999px'
      ..left = '-9999px'
      ..opacity = '0';
    host.append(area);
    try {
      area.focus();
      area.select();
      return _execCommand('copy');
    } on Object {
      return false;
    } finally {
      area.remove();
    }
  }

  void _flashCopiedButton(HTMLButtonElement button) {
    _copyResetTimers[button]?.cancel();
    final svg = button.querySelector('svg');
    if (svg != null) {
      if (!button.hasAttribute('data-copied')) {
        _copyOriginalSvgs[button] = svg;
      }
      button.setAttribute('data-copied', '');
      final temp = document.createElement('div')..innerHTML = applyIconSvg.toJS;
      final checkSvg = temp.firstElementChild;
      if (checkSvg != null) {
        svg.replaceWith(checkSvg);
      }
    } else {
      button.setAttribute('data-copied', '');
      button.innerHTML = applyIconSvg.toJS;
    }
    _copyResetTimers[button] = Timer(const Duration(milliseconds: 1500), () {
      _copyResetTimers[button] = null;
      if (!button.isConnected) return;
      button.removeAttribute('data-copied');
      final originalSvg = _copyOriginalSvgs[button];
      final currentSvg = button.querySelector('svg');
      if (originalSvg != null && currentSvg != null) {
        currentSvg.replaceWith(originalSvg);
      } else if (currentSvg != null) {
        final temp = document.createElement('div')
          ..innerHTML = copyIconSvg.toJS;
        final fallbackSvg = temp.firstElementChild;
        if (fallbackSvg != null) currentSvg.replaceWith(fallbackSvg);
      } else {
        button.innerHTML = copyIconSvg.toJS;
      }
      _copyOriginalSvgs[button] = null;
    });
  }

  void _downloadText(String filename, String content, String mimeType) {
    final blob = Blob([content.toJS].toJS, BlobPropertyBag(type: mimeType));
    final url = URL.createObjectURL(blob);
    final anchor = document.createElement('a') as HTMLAnchorElement;
    anchor.href = url;
    anchor.download = filename;
    anchor.click();
    Timer(const Duration(seconds: 1), () => URL.revokeObjectURL(url));
    _showToast('Downloaded $filename');
  }

  void _showToast(String message) {
    _statusToast.textContent = message;
    _statusToast.hidden = false.toJS;
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(seconds: 2), () {
      _statusToast.hidden = true.toJS;
    });
  }
}

void main() {
  unawaited(_WorkbenchApp().start());
}
