import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:web/web.dart';

import '../shared/shared.dart';

const _storageKey = 'petitparser_workbench_grammars_v1';
const _activeStorageKey = 'petitparser_workbench_active_v1';
const _layoutStorageKey = 'petitparser_workbench_layout_v1';
const _maxUndoEntries = 200;

const _newStarterGrammar = '''// New grammar
start <- expr eof
expr <- digit+
''';

const _exprPreset = '''// Arithmetic expressions with precedence
start <- expr eof
expr <- term (('+' / '-') term)*
term <- factor (('*' / '/') factor)*
factor <- '-'@trim factor / primary
primary <- '('@trim expr ')'@trim / number
number <- (digit+ ('.' digit+)?)@flatten@trim
''';

const _jsonDartPreset = r'''
class JsonDefinition extends GrammarDefinition<Object?> {
  @override
  Parser<Object?> start() => ref0(value).end();

  Parser<Object?> value() => [
    ref0(object),
    ref0(array),
    ref0(stringToken),
    ref0(numberToken),
    ref0(trueToken),
    ref0(falseToken),
    ref0(nullToken),
  ].toChoiceParser();

  Parser<Map<String, Object?>> object() => ref0(objectElements)
      .skip(before: char('{').trim(), after: char('}').trim());
  Parser<Map<String, Object?>> objectElements() => ref0(objectElement)
      .starSeparated(char(',').trim())
      .map((list) => Map.fromEntries(list.elements));
  Parser<MapEntry<String, Object?>> objectElement() => seq3(
    ref0(stringToken),
    char(':').trim(),
    ref0(value),
  ).map3((key, _, value) => MapEntry(key, value));

  Parser<List<Object?>> array() => ref0(arrayElements)
      .skip(before: char('[').trim(), after: char(']').trim());
  Parser<List<Object?>> arrayElements() =>
      ref0(value).starSeparated(char(',').trim()).map((list) => list.elements);

  Parser<bool> trueToken() => string('true').trim().map((_) => true);
  Parser<bool> falseToken() => string('false').trim().map((_) => false);
  Parser<Object?> nullToken() => string('null').trim().map((_) => null);

  Parser<String> stringToken() => ref0(characterPrimitive)
      .star()
      .skip(before: char('"'), after: char('"'))
      .trim()
      .map((chars) => chars.join());
  Parser<String> characterPrimitive() => [
    ref0(characterNormal),
    ref0(characterEscape),
    ref0(characterUnicode),
  ].toChoiceParser();
  Parser<String> characterNormal() => pattern('^"\\');
  Parser<String> characterEscape() =>
      seq2(char('\\'), anyOf('"\\/bfnrt')).flatten();
  Parser<String> characterUnicode() =>
      seq2(string('\\u'), pattern('0-9A-Fa-f').timesString(4)).flatten();

  Parser<num> numberToken() => ref0(numberPrimitive)
      .flatten(message: 'number expected')
      .trim()
      .map(num.parse);
  Parser<void> numberPrimitive() => [
    char('-').optional(),
    [char('0'), digit().plus()].toChoiceParser(),
    [char('.'), digit().plus()].toSequenceParser().optional(),
    [anyOf('eE'), anyOf('-+').optional(), digit().plus()]
        .toSequenceParser()
        .optional(),
  ].toSequenceParser();
}
''';

const _mathDartPreset = r'''
final mathParser = () {
  final builder = ExpressionBuilder<num>();
  builder
    ..primitive(
      seq3(
        digit().plus(),
        seq2(char('.'), digit().plus()).optional(),
        seq3(pattern('eE'), anyOf('+-').optional(), digit().plus()).optional(),
      ).flatten(message: 'number expected').trim().map(num.parse),
    )
    ..primitive(
      seq2(
        seq2(letter(), word().starString()).flatten().trim(),
        builder.loopback
            .starSeparated(char(',').trim())
            .skip(before: char('(').trim(), after: char(')').trim())
            .optional(),
      ).map2<num>((name, args) => 0),
    );
  builder.wrapper(char('(').trim(), char(')').trim(), (_, value, _) => value);
  builder.group().right(char('^').trim(), (a, _, b) => a);
  builder.group()
    ..prefix(char('+').trim(), (_, a) => a)
    ..prefix(char('-').trim(), (_, a) => -a);
  builder.group()
    ..left(char('*').trim(), (a, _, b) => a * b)
    ..left(char('/').trim(), (a, _, b) => a / b);
  builder.group()
    ..left(char('+').trim(), (a, _, b) => a + b)
    ..left(char('-').trim(), (a, _, b) => a - b);
  return builder.build().end();
}();
''';

const _abnfDatePreset = '''; RFC 3339 Internet Date/Time (ABNF)
date-time       = full-date "T" full-time
full-date       = date-fullyear "-" date-month "-" date-mday
date-fullyear   = 4DIGIT
date-month      = 2DIGIT
date-mday       = 2DIGIT
full-time       = partial-time time-offset
partial-time    = time-hour ":" time-minute ":" time-second [time-secfrac]
time-hour       = 2DIGIT
time-minute     = 2DIGIT
time-second     = 2DIGIT
time-secfrac    = "." 1*DIGIT
time-offset     = "Z" / time-numoffset
time-numoffset  = ("+" / "-") time-hour ":" time-minute
''';

const _antlrExprPreset =
    '''// ANTLR4 left-recursive expression grammar — inspect Cycles & Linter!
grammar Calc;

prog : expr EOF ;
expr : expr ('*' | '/') expr # MulDiv
     | expr ('+' | '-') expr # AddSub
     | INT                   # Int
     | '(' expr ')'          # Parens
     ;
INT  : [0-9]+ ;
WS   : [ \\t\\r\\n]+ -> skip ;
''';

const _uriPreset = r'''// Simplified RFC 3986 URI grammar
start <- (scheme ':')? ('//' authority)? path ('?' query)? ('#' fragment)? eof
scheme <- letter [a-zA-Z0-9+.-]*
authority <- (userinfo '@')? host (':' port)?
userinfo <- [a-zA-Z0-9._~:%-]+
host <- [a-zA-Z0-9.-]+
port <- digit+
path <- [a-zA-Z0-9._~:@!$&'()*+,;=/-]*
query <- [a-zA-Z0-9._~:@!$&'()*+,;=/?-]*
fragment <- [a-zA-Z0-9._~:@!$&'()*+,;=/?-]*
''';

const _csvPreset = '''// RFC 4180 style CSV grammar
start <- row % newline eof
row <- field % ','
field <- quoted / unquoted
quoted <- '"' ( '""' / [^"] )* '"'
unquoted <- [^,\\r\\n]*
''';

const _sexpPreset = '''// S-Expressions
start <- expr eof
expr <- (list / atom)@trim
list <- '(' expr* ')'
atom <- number / string_lit / symbol
number <- ('-'? digit+)@flatten
string_lit <- ('"' ('\\\\' any / [^"\\\\])* '"')@flatten
symbol <- [a-zA-Z_+\\-*/<>=!?]+@flatten
''';

const _leftRecPreset =
    '''// Intentional left recursion — inspect Cycles & Linter!
start <- expr eof
expr <- expr '+' term / term
term <- digit+
''';

const _presetSamples = <String, String>{
  'expr': '1 + 2 * (3 - 4)',
  'json': '{"name": "PetitParser", "year": 2010, "dynamic": true, "tags": ["peg", "dart"]}',
  'math': '3 * (x + 2) ^ -2',
  'abnf-date': '2026-12-20T14:32:09.25Z',
  'antlr-expr': '1+2*3',
  'uri': 'https://user@example.com:8080/grammars/peg?mode=live#railroad',
  'csv': 'language,year,style\nDart,2011,"multi-paradigm"\nSmalltalk,1980,OO',
  'sexp': '(define (square x) (* x x))',
  'leftrec': '1+2+3',
};

final class _SavedEntry {
  const new({
    required this.grammar,
    required this.input,
    required this.updatedAt,
  });

  final String grammar;
  final String input;
  final int updatedAt;

  Map<String, Object?> toJson() => {
    'grammar': grammar,
    'input': input,
    'updatedAt': updatedAt,
  };
}

final class _UndoSnapshot {
  const new({
    required this.grammar,
    required this.selectedRule,
    required this.selectionStart,
    required this.selectionEnd,
  });

  final String grammar;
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

final class _WorkbenchApp {
  final _workspace = document.getElementById('wb-workspace') as HTMLElement;
  final _sidebar = document.getElementById('wb-sidebar') as HTMLElement;
  final _inspector = document.getElementById('wb-inspector') as HTMLElement;
  final _drawerBackdrop =
      document.getElementById('wb-drawer-backdrop') as HTMLElement;
  final _resizerLeft = document.getElementById('resizer-left') as HTMLElement;
  final _resizerRight = document.getElementById('resizer-right') as HTMLElement;

  final _toggleLeftBtn =
      document.getElementById('toggle-left-btn') as HTMLButtonElement;
  final _toggleRightBtn =
      document.getElementById('toggle-right-btn') as HTMLButtonElement;
  final _closeLeftBtn =
      document.getElementById('close-left-btn') as HTMLButtonElement;
  final _closeRightBtn =
      document.getElementById('close-right-btn') as HTMLButtonElement;

  final _menuNewBtn =
      document.getElementById('menu-new-btn') as HTMLButtonElement;
  final _menuOpenBtn =
      document.getElementById('menu-open-btn') as HTMLButtonElement;
  final _menuOpenPanel =
      document.getElementById('menu-open-panel') as HTMLElement;
  final _menuEditBtn =
      document.getElementById('menu-edit-btn') as HTMLButtonElement;
  final _menuEditPanel =
      document.getElementById('menu-edit-panel') as HTMLElement;
  final _editUndoBtn =
      document.getElementById('edit-undo-btn') as HTMLButtonElement;
  final _editRedoBtn =
      document.getElementById('edit-redo-btn') as HTMLButtonElement;
  final _editRenameBtn =
      document.getElementById('edit-rename-btn') as HTMLButtonElement;
  final _editInlineBtn =
      document.getElementById('edit-inline-btn') as HTMLButtonElement;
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
  final _savedList = document.getElementById('saved-list') as HTMLElement;

  final _undoBtn = document.getElementById('undo-btn') as HTMLButtonElement;
  final _redoBtn = document.getElementById('redo-btn') as HTMLButtonElement;

  final _helpBtn = document.getElementById('help-btn') as HTMLButtonElement;
  final _helpDialog =
      document.getElementById('help-dialog') as HTMLDialogElement;
  final _aboutBtn = document.getElementById('about-btn') as HTMLButtonElement;
  final _aboutDialog =
      document.getElementById('about-dialog') as HTMLDialogElement;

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

  final _grammarNameInput =
      document.getElementById('grammar-name-input') as HTMLInputElement;
  final _saveStatusBtn =
      document.getElementById('save-status-btn') as HTMLButtonElement;
  final _grammarHighlight =
      document.getElementById('grammar-highlight') as HTMLElement;
  final _grammarEditor =
      document.getElementById('grammar-editor') as HTMLTextAreaElement;
  final _grammarError = document.getElementById('grammar-error') as HTMLElement;

  final _lintBadge = document.getElementById('lint-badge') as HTMLElement;
  final _optBadge = document.getElementById('opt-badge') as HTMLElement;
  final _railroadOutput =
      document.getElementById('railroad-output') as HTMLElement;

  final _dgLayout = document.getElementById('dg-layout') as HTMLSelectElement;
  final _dgCopyDotBtn =
      document.getElementById('dg-copy-dot-btn') as HTMLButtonElement;
  final _depsOutput = document.getElementById('deps-output') as HTMLElement;

  final _analysisOutput =
      document.getElementById('analysis-output') as HTMLElement;
  final _linterOutput = document.getElementById('linter-output') as HTMLElement;

  // Optimizer pane elements
  final _optStats = document.getElementById('opt-stats') as HTMLElement;
  final _optApplyBtn =
      document.getElementById('opt-apply-btn') as HTMLButtonElement;
  final _optimizerOutput =
      document.getElementById('optimizer-output') as HTMLElement;

  // Examples pane elements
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

  // Playground elements
  final _pgRuleSelect =
      document.getElementById('pg-rule-select') as HTMLSelectElement;
  final _pgRulesOnly =
      document.getElementById('pg-rules-only') as HTMLInputElement;
  final _pgHeatmapToggle =
      document.getElementById('pg-heatmap-toggle') as HTMLInputElement;
  final _pgStats = document.getElementById('pg-stats') as HTMLElement;
  final _pgInputHighlight =
      document.getElementById('pg-input-highlight') as HTMLElement;
  final _pgInput = document.getElementById('pg-input') as HTMLTextAreaElement;
  final _pgResult = document.getElementById('pg-result') as HTMLElement;
  final _pgTrace = document.getElementById('pg-trace') as HTMLElement;
  final _pgDiagnose = document.getElementById('pg-diagnose') as HTMLElement;
  final _pgProfile = document.getElementById('pg-profile') as HTMLElement;
  final _pgBacktrack = document.getElementById('pg-backtrack') as HTMLElement;
  final _pgProgress = document.getElementById('pg-progress') as HTMLElement;

  // Import dialog elements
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

  // Export dialog elements
  final _exportDialog =
      document.getElementById('export-dialog') as HTMLDialogElement;
  final _exportOptionsBar =
      document.getElementById('export-options-bar') as HTMLElement;
  final _exportOptimized =
      document.getElementById('export-optimized') as HTMLInputElement;
  final _exportIncludeActions =
      document.getElementById('export-include-actions') as HTMLInputElement;
  final _exportTextarea =
      document.getElementById('export-textarea') as HTMLTextAreaElement;
  final _exportCopyBtn =
      document.getElementById('export-copy-btn') as HTMLButtonElement;
  final _exportDownloadBtn =
      document.getElementById('export-download-btn') as HTMLButtonElement;

  GrammarModel? _model;
  CompiledGrammar? _compiled;
  DependencyGraphModel? _depGraph;
  OptimizationResult? _optimization;
  PlaygroundResult? _lastPlayground;
  String? _selectedRule;
  String _currentGrammarName = 'Arithmetic';
  String? _savedName;
  String _exportKind = 'dart';
  bool _showProfileBadges = true;
  String _profileSortBy = 'time';

  // Lazy per-panel dirty flags to keep large grammars responsive.
  bool _dirtyRuleList = true;
  bool _dirtyRailroad = true;
  bool _dirtyDeps = true;
  bool _dirtyAnalysis = true;
  bool _dirtyLinter = true;
  bool _dirtyOptimizer = true;
  bool _dirtyExamples = true;
  bool _dirtyPlayground = true;
  bool _dirtyPlaygroundSelection = false;
  bool _highlightQueued = false;
  int _depsRenderToken = 0;

  // Layout & mobile drawer state.
  bool _leftVisible = true;
  bool _rightVisible = true;
  double _leftWidthPx = 230;
  double _rightWidthPx = 540;
  String? _mobileDrawer; // null, 'left', or 'right'

  // Undo / Redo history.
  final List<_UndoSnapshot> _undoStack = [];
  final List<_UndoSnapshot> _redoStack = [];
  Timer? _undoCoalesceTimer;

  Timer? _compileTimer;
  Timer? _cursorTimer;
  Timer? _lazyAnalysisTimer;
  Timer? _pgTimer;
  Timer? _toastTimer;

  Future<void> start() async {
    _restoreLayoutPreferences();
    _applyLayout();
    _wireMenus();
    _wireTabs();
    _wirePaneControls();
    _wireDialogLightDismiss();
    _wireEvents();
    _renderSavedList();
    if (!await _tryLoadFromHash() && !_tryRestoreLastSaved()) {
      _loadPreset('expr');
    }
    _resetHistory();
  }

  void _closeMenus() {
    _menuOpenPanel.hidden = true.toJS;
    _menuOpenBtn.setAttribute('aria-expanded', 'false');
    _menuEditPanel.hidden = true.toJS;
    _menuEditBtn.setAttribute('aria-expanded', 'false');
  }

  void _toggleMenu(HTMLButtonElement btn, HTMLElement panel) {
    final willOpen = btn.getAttribute('aria-expanded') != 'true';
    _closeMenus();
    if (willOpen) {
      panel.hidden = false.toJS;
      btn.setAttribute('aria-expanded', 'true');
    }
  }

  void _wireMenus() {
    _menuNewBtn.onClick.listen((_) {
      _closeMenus();
      _pushHistoryBeforeEdit();
      _setGrammarIdentity(null);
      _grammarEditor.value = _newStarterGrammar;
      _pgInput.value = '42';
      _compileFromEditor(name: _currentGrammarName);
      _pushHistorySnapshot();
      _grammarNameInput.focus();
    });

    _menuOpenBtn.onClick.listen((event) {
      event.stopPropagation();
      _renderSavedList();
      _toggleMenu(_menuOpenBtn, _menuOpenPanel);
    });

    _menuEditBtn.onClick.listen((event) {
      event.stopPropagation();
      _updateUndoRedoButtons();
      _toggleMenu(_menuEditBtn, _menuEditPanel);
    });

    _editUndoBtn.onClick.listen((_) {
      _closeMenus();
      _undo();
    });
    _editRedoBtn.onClick.listen((_) {
      _closeMenus();
      _redo();
    });
    _editRenameBtn.onClick.listen((_) {
      _closeMenus();
      _startRenameSelectedRule();
    });
    _editInlineBtn.onClick.listen((_) {
      _closeMenus();
      _refactorInlineSelectedRule();
    });
    _editRemoveUnusedBtn.onClick.listen((_) {
      _closeMenus();
      _refactorRemoveUnused();
    });
    _editSortBtn.onClick.listen((_) {
      _closeMenus();
      _refactorSortRules();
    });
    _editFormatBtn.onClick.listen((_) {
      _closeMenus();
      _refactorFormatGrammar();
    });

    final presetButtons = document.querySelectorAll('[data-preset]');
    for (var i = 0; i < presetButtons.length; i++) {
      final btn = presetButtons.item(i) as HTMLElement;
      final key = btn.getAttribute('data-preset') ?? '';
      btn.onClick.listen((_) {
        _closeMenus();
        _pushHistoryBeforeEdit();
        _loadPreset(key);
        _pushHistorySnapshot();
      });
    }

    _menuImportBtn.onClick.listen((_) {
      _closeMenus();
      _importError.hidden = true.toJS;
      _importTextarea.value = '';
      _importFile.value = '';
      _importFileName.textContent = 'No file chosen';
      _importDialog.showModal();
    });

    _menuExportBtn.onClick.listen((_) {
      _closeMenus();
      _refreshExportModal();
      _exportDialog.showModal();
    });

    document.addEventListener(
      'click',
      ((Event event) {
        final target = event.target as Element?;
        if (target != null && target.closest('.wb-menu-wrap') != null) return;
        _closeMenus();
      }).toJS,
    );

    document.addEventListener(
      'keydown',
      ((Event event) {
        final keyEvent = event as KeyboardEvent;
        if (keyEvent.key == 'Escape') {
          _closeMenus();
          if (_mobileDrawer != null) {
            _closeMobileDrawer();
          }
        }
      }).toJS,
    );
  }

  bool _isMobileViewport() => window.matchMedia('(max-width: 900px)').matches;

  bool _isLeftPaneVisible() =>
      _isMobileViewport() ? _mobileDrawer == 'left' : _leftVisible;

  bool _isRightPaneVisible() =>
      _isMobileViewport() ? _mobileDrawer == 'right' : _rightVisible;

  void _restoreLayoutPreferences() {
    try {
      final raw = window.localStorage.getItem(_layoutStorageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final leftVis = decoded['leftVisible'];
      final rightVis = decoded['rightVisible'];
      final leftW = decoded['leftWidth'];
      final rightW = decoded['rightWidth'];
      if (leftVis is bool) _leftVisible = leftVis;
      if (rightVis is bool) _rightVisible = rightVis;
      if (leftW is num) _leftWidthPx = leftW.toDouble().clamp(160, 480);
      if (rightW is num) _rightWidthPx = rightW.toDouble().clamp(280, 900);
    } catch (_) {
      // Ignore corrupt layout state.
    }
  }

  void _saveLayoutPreferences() {
    try {
      window.localStorage.setItem(
        _layoutStorageKey,
        jsonEncode({
          'leftVisible': _leftVisible,
          'rightVisible': _rightVisible,
          'leftWidth': _leftWidthPx.round(),
          'rightWidth': _rightWidthPx.round(),
        }),
      );
    } catch (_) {
      // Ignore storage quota errors.
    }
  }

  void _applyLayout() {
    final mobile = _isMobileViewport();
    final maxRight = math.max(320.0, window.innerWidth - 320.0);
    final clampedLeft = _leftWidthPx.clamp(160.0, 480.0);
    final clampedRight = _rightWidthPx.clamp(280.0, maxRight);
    _workspace.style.setProperty('--wb-left-width', '${clampedLeft}px');
    _workspace.style.setProperty('--wb-right-width', '${clampedRight}px');

    if (mobile) {
      _workspace.classList.remove('wb-left-hidden');
      _workspace.classList.remove('wb-right-hidden');
      final leftOpen = _mobileDrawer == 'left';
      final rightOpen = _mobileDrawer == 'right';
      _sidebar.classList.toggle('wb-drawer-open', leftOpen);
      _inspector.classList.toggle('wb-drawer-open', rightOpen);
      _drawerBackdrop.hidden = (!leftOpen && !rightOpen).toJS;
      _toggleLeftBtn.setAttribute('aria-pressed', leftOpen ? 'true' : 'false');
      _toggleRightBtn.setAttribute(
        'aria-pressed',
        rightOpen ? 'true' : 'false',
      );
    } else {
      _mobileDrawer = null;
      _sidebar.classList.remove('wb-drawer-open');
      _inspector.classList.remove('wb-drawer-open');
      _drawerBackdrop.hidden = true.toJS;
      _workspace.classList.toggle('wb-left-hidden', !_leftVisible);
      _workspace.classList.toggle('wb-right-hidden', !_rightVisible);
      _toggleLeftBtn.setAttribute(
        'aria-pressed',
        _leftVisible ? 'true' : 'false',
      );
      _toggleRightBtn.setAttribute(
        'aria-pressed',
        _rightVisible ? 'true' : 'false',
      );
    }
  }

  void _closeMobileDrawer() {
    if (_mobileDrawer == null) return;
    _mobileDrawer = null;
    _applyLayout();
  }

  void _toggleLeftPane() {
    if (_isMobileViewport()) {
      _mobileDrawer = _mobileDrawer == 'left' ? null : 'left';
    } else {
      _leftVisible = !_leftVisible;
      _saveLayoutPreferences();
    }
    _applyLayout();
    if (_isLeftPaneVisible()) {
      _flushLeftPane();
    }
  }

  void _toggleRightPane() {
    if (_isMobileViewport()) {
      _mobileDrawer = _mobileDrawer == 'right' ? null : 'right';
    } else {
      _rightVisible = !_rightVisible;
      _saveLayoutPreferences();
    }
    _applyLayout();
    if (_isRightPaneVisible()) {
      _flushActiveInspectorTab();
    }
  }

  void _wirePaneControls() {
    _toggleLeftBtn.onClick.listen((_) => _toggleLeftPane());
    _toggleRightBtn.onClick.listen((_) => _toggleRightPane());
    _closeLeftBtn.onClick.listen((_) {
      if (_isMobileViewport()) {
        _closeMobileDrawer();
      } else {
        _leftVisible = false;
        _saveLayoutPreferences();
        _applyLayout();
      }
    });
    _closeRightBtn.onClick.listen((_) {
      if (_isMobileViewport()) {
        _closeMobileDrawer();
      } else {
        _rightVisible = false;
        _saveLayoutPreferences();
        _applyLayout();
      }
    });
    _drawerBackdrop.onClick.listen((_) => _closeMobileDrawer());

    window.addEventListener(
      'resize',
      ((Event _) {
        _applyLayout();
        if (_isLeftPaneVisible()) _flushLeftPane();
        if (_isRightPaneVisible()) _flushActiveInspectorTab();
      }).toJS,
    );

    _wireResizer(_resizerLeft, isLeft: true);
    _wireResizer(_resizerRight, isLeft: false);
  }

  void _wireResizer(HTMLElement handle, {required bool isLeft}) {
    var dragging = false;
    var pointerId = -1;
    var startX = 0.0;
    var startWidth = 0.0;

    handle.addEventListener(
      'pointerdown',
      ((Event raw) {
        final event = raw as PointerEvent;
        if (event.button != 0) return;
        event.preventDefault();
        dragging = true;
        pointerId = event.pointerId;
        startX = event.clientXDouble;
        startWidth = isLeft
            ? _sidebar.getBoundingClientRect().width
            : _inspector.getBoundingClientRect().width;
        handle.classList.add('wb-resizing');
        try {
          handle.setPointerCapture(pointerId);
        } catch (_) {}
      }).toJS,
    );

    handle.addEventListener(
      'pointermove',
      ((Event raw) {
        if (!dragging) return;
        final event = raw as PointerEvent;
        final dx = event.clientXDouble - startX;
        if (isLeft) {
          _leftWidthPx = (startWidth + dx).clamp(160.0, 480.0);
        } else {
          final maxRight = math.max(320.0, window.innerWidth - 320.0);
          _rightWidthPx = (startWidth - dx).clamp(280.0, maxRight);
        }
        _applyLayout();
      }).toJS,
    );

    void finishDrag(Event _) {
      if (!dragging) return;
      dragging = false;
      handle.classList.remove('wb-resizing');
      try {
        if (pointerId >= 0) handle.releasePointerCapture(pointerId);
      } catch (_) {}
      pointerId = -1;
      _saveLayoutPreferences();
    }

    handle.addEventListener('pointerup', finishDrag.toJS);
    handle.addEventListener('pointercancel', finishDrag.toJS);

    handle.addEventListener(
      'keydown',
      ((Event raw) {
        final event = raw as KeyboardEvent;
        final step = event.shiftKey ? 40.0 : 16.0;
        if (event.key == 'ArrowLeft') {
          event.preventDefault();
          if (isLeft) {
            _leftWidthPx = (_leftWidthPx - step).clamp(160.0, 480.0);
          } else {
            final maxRight = math.max(320.0, window.innerWidth - 320.0);
            _rightWidthPx = (_rightWidthPx + step).clamp(280.0, maxRight);
          }
          _applyLayout();
          _saveLayoutPreferences();
        } else if (event.key == 'ArrowRight') {
          event.preventDefault();
          if (isLeft) {
            _leftWidthPx = (_leftWidthPx + step).clamp(160.0, 480.0);
          } else {
            final maxRight = math.max(320.0, window.innerWidth - 320.0);
            _rightWidthPx = (_rightWidthPx - step).clamp(280.0, maxRight);
          }
          _applyLayout();
          _saveLayoutPreferences();
        }
      }).toJS,
    );
  }

  void _wireDialogLightDismiss() {
    final dialogs = document.querySelectorAll('dialog[closedby="any"]');
    for (var i = 0; i < dialogs.length; i++) {
      final dlg = dialogs.item(i) as HTMLDialogElement;
      var pressedOutside = false;
      bool isOutside(PointerEvent e) {
        final r = dlg.getBoundingClientRect();
        final x = e.clientXDouble;
        final y = e.clientYDouble;
        return x < r.left || x > r.right || y < r.top || y > r.bottom;
      }

      dlg.addEventListener(
        'pointerdown',
        ((Event raw) {
          pressedOutside = isOutside(raw as PointerEvent);
        }).toJS,
      );
      dlg.addEventListener(
        'pointerup',
        ((Event raw) {
          if (pressedOutside && isOutside(raw as PointerEvent)) {
            dlg.close();
          }
          pressedOutside = false;
        }).toJS,
      );
    }
  }

  _UndoSnapshot _captureSnapshot() => _UndoSnapshot(
    grammar: _grammarEditor.value,
    selectedRule: _selectedRule,
    selectionStart: _grammarEditor.selectionStart,
    selectionEnd: _grammarEditor.selectionEnd,
  );

  void _resetHistory() {
    _undoCoalesceTimer?.cancel();
    _undoStack
      ..clear()
      ..add(_captureSnapshot());
    _redoStack.clear();
    _updateUndoRedoButtons();
  }

  void _pushHistoryBeforeEdit() {
    _undoCoalesceTimer?.cancel();
    final current = _captureSnapshot();
    if (_undoStack.isEmpty || _undoStack.last.grammar != current.grammar) {
      _undoStack.add(current);
      if (_undoStack.length > _maxUndoEntries) {
        _undoStack.removeAt(0);
      }
    }
  }

  void _pushHistorySnapshot() {
    _undoCoalesceTimer?.cancel();
    final snap = _captureSnapshot();
    if (_undoStack.isNotEmpty && _undoStack.last.grammar == snap.grammar) {
      _undoStack[_undoStack.length - 1] = snap;
      _updateUndoRedoButtons();
      return;
    }
    _undoStack.add(snap);
    if (_undoStack.length > _maxUndoEntries) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
    _updateUndoRedoButtons();
  }

  void _scheduleTypingHistoryCommit() {
    _undoCoalesceTimer?.cancel();
    _undoCoalesceTimer = Timer(
      const Duration(milliseconds: 400),
      _pushHistorySnapshot,
    );
  }

  void _updateUndoRedoButtons() {
    final hasPendingTyping =
        _undoStack.isNotEmpty &&
        _undoStack.last.grammar != _grammarEditor.value;
    final canUndo = _undoStack.length > 1 || hasPendingTyping;
    final canRedo = _redoStack.isNotEmpty;
    _undoBtn.disabled = !canUndo;
    _redoBtn.disabled = !canRedo;
    _editUndoBtn.disabled = !canUndo;
    _editRedoBtn.disabled = !canRedo;
  }

  void _applyHistorySnapshot(_UndoSnapshot snap) {
    _compileTimer?.cancel();
    _grammarEditor.value = snap.grammar;
    final len = snap.grammar.length;
    final s = snap.selectionStart.clamp(0, len);
    final e = snap.selectionEnd.clamp(s, len);
    _grammarEditor.setSelectionRange(s, e);
    if (snap.selectedRule != null) {
      _selectedRule = snap.selectedRule;
    }
    _updateHighlightImmediate();
    _compileFromEditor();
    _autoSave();
    _updateUndoRedoButtons();
  }

  void _undo() {
    _undoCoalesceTimer?.cancel();
    final current = _captureSnapshot();
    if (_undoStack.isNotEmpty && _undoStack.last.grammar != current.grammar) {
      _undoStack.add(current);
    }
    if (_undoStack.length <= 1) {
      _updateUndoRedoButtons();
      return;
    }
    final popped = _undoStack.removeLast();
    _redoStack.add(popped);
    _applyHistorySnapshot(_undoStack.last);
    _showToast('Undid change');
  }

  void _redo() {
    _undoCoalesceTimer?.cancel();
    if (_redoStack.isEmpty) {
      _updateUndoRedoButtons();
      return;
    }
    final next = _redoStack.removeLast();
    _undoStack.add(next);
    _applyHistorySnapshot(next);
    _showToast('Redid change');
  }

  String _activeInspectorTabName() {
    final active = document.querySelector(
      '#inspector-tabs > .tab-button.active',
    );
    return active?.getAttribute('data-tab') ?? 'railroad';
  }

  void _flushLeftPane() {
    if (!_isLeftPaneVisible() || !_dirtyRuleList) return;
    _dirtyRuleList = false;
    _renderRuleList();
  }

  void _flushActiveInspectorTab() {
    if (!_isRightPaneVisible()) return;
    final tab = _activeInspectorTabName();
    switch (tab) {
      case 'railroad':
        if (_dirtyRailroad) {
          _dirtyRailroad = false;
          _renderRailroad(scrollToSelected: true);
        }
      case 'deps':
        if (_dirtyDeps) {
          _dirtyDeps = false;
          _scheduleDependencyGraphRender();
        }
      case 'analysis':
        if (_dirtyAnalysis) {
          _dirtyAnalysis = false;
          _renderAnalysis();
        }
      case 'linter':
        if (_dirtyLinter) {
          _dirtyLinter = false;
          _renderLinter();
        }
      case 'optimizer':
        if (_dirtyOptimizer) {
          _dirtyOptimizer = false;
          _renderOptimizer();
        }
      case 'examples':
        if (_dirtyExamples) {
          _dirtyExamples = false;
          _renderExamples();
        }
      case 'playground':
        if (_dirtyPlayground) {
          _dirtyPlayground = false;
          _dirtyPlaygroundSelection = false;
          _runPlayground();
        } else if (_dirtyPlaygroundSelection) {
          _dirtyPlaygroundSelection = false;
          _syncPlaygroundRuleHighlight();
        }
    }
  }

  void _activateInspectorTab(String name) {
    final tabs = document.querySelectorAll('#inspector-tabs > .tab-button');
    final panels = document.querySelectorAll(
      '.wb-inspector-pane > .tab-bodies > .tab-body',
    );
    for (var j = 0; j < tabs.length; j++) {
      final t = tabs.item(j) as HTMLElement;
      t.classList.toggle('active', t.getAttribute('data-tab') == name);
    }
    for (var j = 0; j < panels.length; j++) {
      final p = panels.item(j) as HTMLElement;
      p.classList.toggle('active', p.getAttribute('data-panel') == name);
    }
    _flushActiveInspectorTab();
  }

  void _activatePlaygroundTab(String name) {
    final subtabs = document.querySelectorAll('#playground-tabs > .tab-button');
    final subpanels = document.querySelectorAll(
      '.wb-pg-tabs > .tab-bodies > .tab-body',
    );
    for (var j = 0; j < subtabs.length; j++) {
      final other = subtabs.item(j) as HTMLElement;
      other.classList.toggle(
        'active',
        other.getAttribute('data-subtab') == name,
      );
    }
    for (var j = 0; j < subpanels.length; j++) {
      final sp = subpanels.item(j) as HTMLElement;
      sp.classList.toggle('active', sp.getAttribute('data-subpanel') == name);
    }
  }

  void _openExportTab(String kind, {bool? optimized}) {
    _exportKind = kind;
    if (optimized != null) {
      _exportOptimized.checked = optimized;
    }
    final exportTabs = document.querySelectorAll('#export-tabs > .tab-button');
    for (var j = 0; j < exportTabs.length; j++) {
      final other = exportTabs.item(j) as HTMLElement;
      other.classList.toggle(
        'active',
        other.getAttribute('data-export') == kind,
      );
    }
    _refreshExportModal();
    if (!_exportDialog.open) {
      _exportDialog.showModal();
    }
  }

  void _wireTabs() {
    final tabs = document.querySelectorAll('#inspector-tabs > .tab-button');
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs.item(i) as HTMLElement;
      final name = tab.getAttribute('data-tab') ?? '';
      tab.onClick.listen((_) => _activateInspectorTab(name));
    }

    final subtabs = document.querySelectorAll('#playground-tabs > .tab-button');
    for (var i = 0; i < subtabs.length; i++) {
      final st = subtabs.item(i) as HTMLElement;
      final target = st.getAttribute('data-subtab');
      if (target == null) continue;
      st.onClick.listen((_) => _activatePlaygroundTab(target));
    }

    final exportTabs = document.querySelectorAll('#export-tabs > .tab-button');
    for (var i = 0; i < exportTabs.length; i++) {
      final et = exportTabs.item(i) as HTMLElement;
      et.onClick.listen((_) {
        _openExportTab(et.getAttribute('data-export') ?? 'dart');
      });
    }
  }

  void _wireEvents() {
    _helpBtn.onClick.listen((_) => _helpDialog.showModal());
    _aboutBtn.onClick.listen((_) => _aboutDialog.showModal());

    _undoBtn.onClick.listen((_) => _undo());
    _redoBtn.onClick.listen((_) => _redo());

    document.addEventListener(
      'keydown',
      ((Event raw) {
        final event = raw as KeyboardEvent;
        if (event.metaKey || event.ctrlKey) {
          _grammarEditor.classList.add('wb-nav-modifier');
        }
        final active = document.activeElement;
        final hasOpenDialog = document.querySelector('dialog[open]') != null;
        final inOtherInput =
            hasOpenDialog ||
            (active != null &&
                active != _grammarEditor &&
                (active.isA<HTMLInputElement>() ||
                    active.isA<HTMLTextAreaElement>()));
        final mod = event.metaKey || event.ctrlKey;
        if (mod && !event.altKey && !inOtherInput) {
          final key = event.key.toLowerCase();
          if (key == 'z' && !event.shiftKey) {
            event.preventDefault();
            _undo();
            return;
          }
          if ((key == 'z' && event.shiftKey) ||
              (key == 'y' && !event.shiftKey)) {
            event.preventDefault();
            _redo();
            return;
          }
        }
        if (event.key == 'F2' && !inOtherInput) {
          event.preventDefault();
          _startRenameSelectedRule();
        }
      }).toJS,
    );

    document.addEventListener(
      'keyup',
      ((Event raw) {
        final event = raw as KeyboardEvent;
        if (!event.metaKey && !event.ctrlKey) {
          _grammarEditor.classList.remove('wb-nav-modifier');
        }
      }).toJS,
    );

    window.addEventListener(
      'blur',
      ((Event _) => _grammarEditor.classList.remove('wb-nav-modifier')).toJS,
    );

    _saveStatusBtn.onClick.listen((_) {
      _grammarNameInput.focus();
      _grammarNameInput.select();
    });
    _grammarNameInput.onInput.listen((_) => _syncNameInputSize());
    _grammarNameInput.onChange.listen((_) => _commitGrammarName());
    _grammarNameInput.addEventListener(
      'keydown',
      ((Event event) {
        if ((event as KeyboardEvent).key == 'Enter') {
          _commitGrammarName();
          _grammarNameInput.blur();
        }
      }).toJS,
    );

    window.addEventListener('beforeunload', ((Event _) => _autoSave()).toJS);

    _grammarEditor.onScroll.listen((_) {
      _grammarHighlight.scrollTop = _grammarEditor.scrollTop;
      _grammarHighlight.scrollLeft = _grammarEditor.scrollLeft;
    });

    _grammarEditor.onInput.listen((_) {
      _redoStack.clear();
      _scheduleHighlight();
      _scheduleTypingHistoryCommit();
      _updateUndoRedoButtons();
      _compileTimer?.cancel();
      final delayMs = _grammarEditor.value.length > 4000 ? 350 : 200;
      _compileTimer = Timer(Duration(milliseconds: delayMs), () {
        _compileFromEditor();
        _autoSave();
      });
    });

    void syncRuleFromCursor() {
      final rule = _ruleAtEditorCursor();
      if (rule != null && rule != _selectedRule) {
        _selectRule(rule, revealInEditor: false);
      }
    }

    _grammarEditor.onClick.listen((event) {
      if (event.metaKey || event.ctrlKey) {
        final target = _productionRefAtEditorCursor();
        if (target != null && _model?.ruleByName(target) != null) {
          event.preventDefault();
          _selectRule(target, revealInEditor: true, focusEditorRule: true);
          return;
        }
      }
      syncRuleFromCursor();
    });

    _grammarEditor.onKeyUp.listen((_) {
      _cursorTimer?.cancel();
      _cursorTimer = Timer(
        const Duration(milliseconds: 50),
        syncRuleFromCursor,
      );
    });

    _ruleFilter.onInput.listen((_) {
      _dirtyRuleList = false;
      _renderRuleList();
    });

    _dgLayout.onChange.listen((_) {
      _dirtyDeps = false;
      _scheduleDependencyGraphRender();
    });
    _dgCopyDotBtn.onClick.listen((_) {
      final dg = _depGraph;
      if (dg == null) return;
      _copyText(exportDependencyDot(dg), 'DOT graph copied');
    });

    _enableDragPan(_railroadOutput);
    _enableDragPan(_depsOutput);

    // Optimizer controls
    _optApplyBtn.onClick.listen((_) {
      final opt = _ensureOptimization();
      if (opt == null) return;
      _pushHistoryBeforeEdit();
      _applyModel(opt.optimizedModel);
      _pushHistorySnapshot();
      _autoSave();
      _showToast('Applied all optimizations to editor');
    });

    // Examples controls
    void randomizeSeedAndGenerate() {
      final current = int.tryParse(_exSeed.value.trim()) ?? 42;
      final rng = math.Random();
      var next = rng.nextInt(1000000);
      if (next == current) next = (next + 1) % 1000000;
      _exSeed.value = '$next';
      _dirtyExamples = false;
      _renderExamples();
    }

    _exRuleSelect.onChange.listen((_) {
      _dirtyExamples = false;
      _renderExamples();
    });
    _exSeed.onChange.listen((_) {
      _dirtyExamples = false;
      _renderExamples();
    });
    _exSeed.addEventListener(
      'keydown',
      ((Event raw) {
        if ((raw as KeyboardEvent).key == 'Enter') {
          _dirtyExamples = false;
          _renderExamples();
        }
      }).toJS,
    );
    _exDepth.onChange.listen((_) {
      _dirtyExamples = false;
      _renderExamples();
    });
    _exRepeat.onChange.listen((_) {
      _dirtyExamples = false;
      _renderExamples();
    });
    _exCount.onChange.listen((_) {
      _dirtyExamples = false;
      _renderExamples();
    });
    _exRandomSeedBtn.onClick.listen((_) => randomizeSeedAndGenerate());

    // Playground controls & scroll sync
    _pgRuleSelect.onChange.listen((_) {
      _dirtyPlayground = false;
      _runPlayground();
    });
    _pgRulesOnly.onChange.listen((_) {
      _dirtyPlayground = false;
      _runPlayground();
    });
    _pgHeatmapToggle.onChange.listen((_) => _updatePlaygroundHeatmap());
    _pgInput.onScroll.listen((_) {
      _pgInputHighlight.scrollTop = _pgInput.scrollTop;
      _pgInputHighlight.scrollLeft = _pgInput.scrollLeft;
    });
    _pgInput.onInput.listen((_) {
      _updatePlaygroundHeatmap();
      _pgTimer?.cancel();
      _pgTimer = Timer(const Duration(milliseconds: 160), () {
        _dirtyPlayground = false;
        _runPlayground();
        _autoSave();
      });
    });

    // Dialog close buttons
    final closeButtons = document.querySelectorAll('[data-close]');
    for (var i = 0; i < closeButtons.length; i++) {
      final btn = closeButtons.item(i) as HTMLElement;
      final targetId = btn.getAttribute('data-close') ?? '';
      btn.onClick.listen((_) {
        final dlg = document.getElementById(targetId) as HTMLDialogElement?;
        dlg?.close();
      });
    }

    _importFile.onChange.listen((_) async {
      final files = _importFile.files;
      if (files == null || files.length == 0) return;
      final names = <String>[];
      final contents = <String>[];
      for (var i = 0; i < files.length; i++) {
        final file = files.item(i);
        if (file == null) continue;
        names.add(file.name);
        contents.add((await file.text().toDart).toDart);
      }
      if (names.isEmpty) return;
      _importFileName.textContent = names.length == 1
          ? names.first
          : '${names.length} files (${names.join(', ')})';
      _importTextarea.value = contents.join('\n\n');
      final firstName = names.first.toLowerCase();
      if (firstName.endsWith('.dart')) {
        _importFormat.value = 'dart';
      } else if (firstName.endsWith('.abnf')) {
        _importFormat.value = 'abnf';
      } else if (firstName.endsWith('.g4')) {
        _importFormat.value = 'antlr';
      } else if (firstName.endsWith('.json')) {
        _importFormat.value = 'json';
      } else if (firstName.endsWith('.peg') || firstName.endsWith('.ebnf')) {
        _importFormat.value = 'peg';
      }
    });

    _importApplyBtn.onClick.listen((_) => _applyImport());

    _exportOptimized.onChange.listen((_) => _refreshExportModal());
    _exportIncludeActions.onChange.listen((_) => _refreshExportModal());
    _exportCopyBtn.onClick.listen((_) {
      _copyText(_exportTextarea.value, 'Export copied');
    });
    _exportDownloadBtn.onClick.listen((_) {
      final (ext, mime) = switch (_exportKind) {
        'dart' => ('dart', 'text/plain'),
        'java' => ('java', 'text/x-java-source'),
        'kotlin' => ('kt', 'text/x-kotlin'),
        'peg' => ('peg', 'text/plain'),
        'json' => ('json', 'application/json'),
        'svg' => ('svg', 'image/svg+xml'),
        'dot' => ('dot', 'text/vnd.graphviz'),
        'mermaid' => ('mmd', 'text/plain'),
        _ => ('txt', 'text/plain'),
      };
      final baseName = switch (_exportKind) {
        'java' => _model?.resolveClassName('java') ?? _currentGrammarName,
        'kotlin' => _model?.resolveClassName('kotlin') ?? _currentGrammarName,
        _ => _currentGrammarName,
      };
      _downloadText('$baseName.$ext', _exportTextarea.value, mime);
    });
  }

  Map<String, _SavedEntry> _readSavedEntries() {
    try {
      final raw = window.localStorage.getItem(_storageKey);
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final result = <String, _SavedEntry>{};
      for (final entry in decoded.entries) {
        final key = entry.key;
        final val = entry.value;
        if (key is String && val is Map) {
          final g = val['grammar'];
          final i = val['input'];
          final t = val['updatedAt'];
          if (g is String) {
            result[key] = _SavedEntry(
              grammar: g,
              input: i is String ? i : '',
              updatedAt: t is int ? t : 0,
            );
          }
        }
      }
      return result;
    } catch (_) {
      return {};
    }
  }

  void _writeSavedEntries(Map<String, _SavedEntry> entries) {
    final map = {for (final e in entries.entries) e.key: e.value.toJson()};
    window.localStorage.setItem(_storageKey, jsonEncode(map));
  }

  void _setGrammarIdentity(String? savedName) {
    _savedName = savedName;
    if (savedName == null) {
      _currentGrammarName = 'Untitled';
      _grammarNameInput.value = '';
    } else {
      _currentGrammarName = savedName;
      _grammarNameInput.value = savedName;
    }
    _syncNameInputSize();
    _updateSavePill();
  }

  void _syncNameInputSize() {
    final len = _grammarNameInput.value.isEmpty
        ? _grammarNameInput.placeholder.length
        : _grammarNameInput.value.length;
    _grammarNameInput.size = len.clamp(6, 32);
  }

  void _scheduleHighlight() {
    if (_highlightQueued) return;
    _highlightQueued = true;
    window.requestAnimationFrame(
      ((num _) {
        _highlightQueued = false;
        _updateHighlightImmediate();
      }).toJS,
    );
  }

  void _updateHighlightImmediate() {
    _grammarHighlight.innerHTML =
        '${highlightPegHtml(_grammarEditor.value, selectedRule: _selectedRule)}\n'
            .toJS;
    _grammarHighlight.scrollTop = _grammarEditor.scrollTop;
    _grammarHighlight.scrollLeft = _grammarEditor.scrollLeft;
  }

  void _syncHighlightSelectedRule(String? oldRule, String? newRule) {
    if (oldRule == newRule) return;
    if (oldRule != null) {
      final oldNodes = _grammarHighlight.querySelectorAll(
        '.hl-rule-selected, .hl-ref-selected',
      );
      for (var i = 0; i < oldNodes.length; i++) {
        final el = oldNodes.item(i) as HTMLElement;
        if (el.classList.contains('hl-rule-selected')) {
          el.classList.remove('hl-rule-selected');
        }
        if (el.classList.contains('hl-ref-selected')) {
          el.classList.remove('hl-ref-selected');
          el.classList.add('hl-ref');
        }
      }
    }
    if (newRule != null) {
      final allRuleSpans = _grammarHighlight.querySelectorAll('[data-hl-rule]');
      for (var i = 0; i < allRuleSpans.length; i++) {
        final el = allRuleSpans.item(i) as HTMLElement;
        if (el.getAttribute('data-hl-rule') != newRule) continue;
        if (el.classList.contains('hl-rule')) {
          el.classList.add('hl-rule-selected');
        } else {
          el.classList.add('hl-ref');
          el.classList.add('hl-ref-selected');
        }
      }
    }
  }

  void _updatePlaygroundHeatmap() {
    final text = _pgInput.value;
    final hits = _lastPlayground?.positionHits;
    if (_pgHeatmapToggle.checked && hits != null && hits.isNotEmpty) {
      _pgInputHighlight.innerHTML =
          '${renderBacktrackHeatmapHtml(text, hits)}\n'.toJS;
    } else {
      _pgInputHighlight.innerHTML = '${escapeHtml(text)}\n'.toJS;
    }
    _pgInputHighlight.scrollTop = _pgInput.scrollTop;
    _pgInputHighlight.scrollLeft = _pgInput.scrollLeft;
  }

  void _revealRuleInEditor(String name, {bool focusRule = false}) {
    final text = _grammarEditor.value;
    for (final def in _scanRuleDefinitions(text)) {
      if (def.name == name) {
        const lineHeight = 20.0;
        final target = (def.line * lineHeight - _grammarEditor.clientHeight / 3)
            .clamp(0.0, double.infinity);
        _grammarEditor.scrollTop = target;
        _grammarHighlight.scrollTop = target;
        if (focusRule) {
          _grammarEditor.focus();
          _grammarEditor.setSelectionRange(
            def.offset,
            def.offset + name.length,
          );
        }
        break;
      }
    }
  }

  /// Returns the identifier token at the editor caret if it is a production
  /// reference (outside comments, strings, character classes, and `@modifiers`).
  String? _productionRefAtEditorCursor() {
    final source = _grammarEditor.value;
    final caret = _grammarEditor.selectionStart.clamp(0, source.length);
    final len = source.length;
    var i = 0;
    bool isIdentStart(int c) =>
        (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c == 0x5F;
    bool isIdentPart(int c) =>
        isIdentStart(c) || (c >= 0x30 && c <= 0x39) || c == 0x2D;

    while (i < len) {
      final ch = source.codeUnitAt(i);
      if (ch == 0x23 ||
          (ch == 0x2F && i + 1 < len && source.codeUnitAt(i + 1) == 0x2F)) {
        final start = i;
        while (i < len &&
            source.codeUnitAt(i) != 0x0A &&
            source.codeUnitAt(i) != 0x0D) {
          i++;
        }
        if (caret >= start && caret <= i) return null;
        continue;
      }
      if (ch == 0x2F && i + 1 < len && source.codeUnitAt(i + 1) == 0x2A) {
        final start = i;
        i += 2;
        while (i + 1 < len &&
            !(source.codeUnitAt(i) == 0x2A &&
                source.codeUnitAt(i + 1) == 0x2F)) {
          i++;
        }
        i = i + 1 < len ? i + 2 : len;
        if (caret >= start && caret <= i) return null;
        continue;
      }
      if ((ch == 0x27 || ch == 0x22) &&
          i + 2 < len &&
          source.codeUnitAt(i + 1) == ch &&
          source.codeUnitAt(i + 2) == ch) {
        final start = i;
        final quote = ch;
        i += 3;
        while (i < len) {
          final c = source.codeUnitAt(i);
          if (c == 0x5C && i + 1 < len) {
            i += 2;
          } else if (c == quote &&
              i + 2 < len &&
              source.codeUnitAt(i + 1) == quote &&
              source.codeUnitAt(i + 2) == quote) {
            i += 3;
            if (i < len && source.codeUnitAt(i) == 0x69) i++;
            break;
          } else {
            i++;
          }
        }
        if (caret >= start && caret <= i) return null;
        continue;
      }
      if (ch == 0x27 || ch == 0x22) {
        final start = i;
        final quote = ch;
        i++;
        while (i < len) {
          final c = source.codeUnitAt(i++);
          if (c == 0x5C && i < len) {
            i++;
          } else if (c == quote) {
            if (i < len && source.codeUnitAt(i) == 0x69) i++;
            break;
          }
        }
        if (caret >= start && caret <= i) return null;
        continue;
      }
      if (ch == 0x5B) {
        final start = i;
        i++;
        while (i < len) {
          final c = source.codeUnitAt(i++);
          if (c == 0x5C && i < len) {
            i++;
          } else if (c == 0x5D) {
            break;
          }
        }
        if (caret >= start && caret <= i) return null;
        continue;
      }
      if (ch == 0x40) {
        final start = i;
        i++;
        while (i < len &&
            (isIdentStart(source.codeUnitAt(i)) ||
                (source.codeUnitAt(i) >= 0x30 &&
                    source.codeUnitAt(i) <= 0x39))) {
          i++;
        }
        if (caret >= start && caret <= i) return null;
        continue;
      }
      if (isIdentStart(ch)) {
        final start = i;
        i++;
        while (i < len && isIdentPart(source.codeUnitAt(i))) {
          i++;
        }
        if (caret >= start && caret <= i) {
          var j = i;
          while (j < len &&
              (source.codeUnitAt(j) == 0x20 || source.codeUnitAt(j) == 0x09)) {
            j++;
          }
          final isNamedArg =
              j < len &&
              source.codeUnitAt(j) == 0x3A &&
              !(j + 1 < len && source.codeUnitAt(j + 1) == 0x3A);
          return isNamedArg ? null : source.substring(start, i);
        }
        continue;
      }
      if (i > caret) break;
      i++;
    }
    return null;
  }

  String? _ruleAtEditorCursor() {
    final text = _grammarEditor.value;
    final caret = _grammarEditor.selectionStart.clamp(0, text.length);
    final lineEnd = text.indexOf('\n', caret);
    final limit = lineEnd == -1 ? text.length : lineEnd;
    String? current;
    for (final def in _scanRuleDefinitions(text)) {
      if (def.offset > limit) break;
      if (_model?.ruleByName(def.name) != null) {
        current = def.name;
      }
    }
    return current;
  }

  /// Scans [source] for real PEG rule definitions, skipping comments,
  /// single/double/triple-quoted strings, character classes, and `@annotations`.
  List<({String name, int offset, int line})> _scanRuleDefinitions(
    String source,
  ) {
    final results = <({String name, int offset, int line})>[];
    final len = source.length;
    var i = 0;
    var line = 0;

    bool isIdentStart(int c) =>
        (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c == 0x5F;
    bool isIdentPart(int c) =>
        isIdentStart(c) || (c >= 0x30 && c <= 0x39) || c == 0x2D;

    int skipString(int start) {
      final quote = source.codeUnitAt(start);
      final isTriple =
          start + 2 < len &&
          source.codeUnitAt(start + 1) == quote &&
          source.codeUnitAt(start + 2) == quote;
      var p = start + (isTriple ? 3 : 1);
      while (p < len) {
        final c = source.codeUnitAt(p);
        if (c == 0x0A) line++;
        if (c == 0x5C && p + 1 < len) {
          if (source.codeUnitAt(p + 1) == 0x0A) line++;
          p += 2;
        } else if (isTriple) {
          if (c == quote &&
              p + 2 < len &&
              source.codeUnitAt(p + 1) == quote &&
              source.codeUnitAt(p + 2) == quote) {
            return p + 3;
          }
          p++;
        } else {
          p++;
          if (c == quote) return p;
        }
      }
      return len;
    }

    int skipStringNoLine(int start) {
      final quote = source.codeUnitAt(start);
      final isTriple =
          start + 2 < len &&
          source.codeUnitAt(start + 1) == quote &&
          source.codeUnitAt(start + 2) == quote;
      var p = start + (isTriple ? 3 : 1);
      while (p < len) {
        final c = source.codeUnitAt(p);
        if (c == 0x5C && p + 1 < len) {
          p += 2;
        } else if (isTriple) {
          if (c == quote &&
              p + 2 < len &&
              source.codeUnitAt(p + 1) == quote &&
              source.codeUnitAt(p + 2) == quote) {
            return p + 3;
          }
          p++;
        } else {
          p++;
          if (c == quote) return p;
        }
      }
      return len;
    }

    bool isFollowedByAssign(int idx) {
      var p = idx;
      while (p < len &&
          (source.codeUnitAt(p) == 0x20 || source.codeUnitAt(p) == 0x09)) {
        p++;
      }
      if (p < len && source.codeUnitAt(p) == 0x28 /* ( */ ) {
        var depth = 1;
        p++;
        while (p < len && depth > 0) {
          final c = source.codeUnitAt(p);
          if (c == 0x23 ||
              (c == 0x2F && p + 1 < len && source.codeUnitAt(p + 1) == 0x2F)) {
            while (p < len &&
                source.codeUnitAt(p) != 0x0A &&
                source.codeUnitAt(p) != 0x0D) {
              p++;
            }
          } else if (c == 0x2F &&
              p + 1 < len &&
              source.codeUnitAt(p + 1) == 0x2A) {
            p += 2;
            while (p + 1 < len &&
                !(source.codeUnitAt(p) == 0x2A &&
                    source.codeUnitAt(p + 1) == 0x2F)) {
              p++;
            }
            p = p + 1 < len ? p + 2 : len;
          } else if (c == 0x27 || c == 0x22) {
            p = skipStringNoLine(p);
          } else if (c == 0x28) {
            depth++;
            p++;
          } else if (c == 0x29) {
            depth--;
            p++;
          } else {
            p++;
          }
        }
        if (depth != 0) return false;
        while (p < len &&
            (source.codeUnitAt(p) == 0x20 || source.codeUnitAt(p) == 0x09)) {
          p++;
        }
      }
      if (p + 1 < len &&
          source.codeUnitAt(p) == 0x3C &&
          source.codeUnitAt(p + 1) == 0x2D) {
        return true;
      }
      if (p + 2 < len &&
          source.codeUnitAt(p) == 0x3A &&
          source.codeUnitAt(p + 1) == 0x3A &&
          source.codeUnitAt(p + 2) == 0x3D) {
        return true;
      }
      return p < len && source.codeUnitAt(p) == 0x3D;
    }

    while (i < len) {
      final ch = source.codeUnitAt(i);
      if (ch == 0x0A) {
        line++;
        i++;
        continue;
      }
      if (ch == 0x23 ||
          (ch == 0x2F && i + 1 < len && source.codeUnitAt(i + 1) == 0x2F)) {
        while (i < len &&
            source.codeUnitAt(i) != 0x0A &&
            source.codeUnitAt(i) != 0x0D) {
          i++;
        }
        continue;
      }
      if (ch == 0x2F && i + 1 < len && source.codeUnitAt(i + 1) == 0x2A) {
        i += 2;
        while (i + 1 < len &&
            !(source.codeUnitAt(i) == 0x2A &&
                source.codeUnitAt(i + 1) == 0x2F)) {
          if (source.codeUnitAt(i) == 0x0A) line++;
          i++;
        }
        i = i + 1 < len ? i + 2 : len;
        continue;
      }
      if (ch == 0x27 || ch == 0x22) {
        i = skipString(i);
        continue;
      }
      if (ch == 0x5B) {
        i++;
        while (i < len) {
          final c = source.codeUnitAt(i++);
          if (c == 0x0A) line++;
          if (c == 0x5C && i < len) {
            if (source.codeUnitAt(i) == 0x0A) line++;
            i++;
          } else if (c == 0x5D) {
            break;
          }
        }
        continue;
      }
      if (ch == 0x40) {
        i++;
        while (i < len && isIdentPart(source.codeUnitAt(i))) {
          i++;
        }
        continue;
      }
      if (isIdentStart(ch)) {
        final start = i;
        final defLine = line;
        i++;
        while (i < len && isIdentPart(source.codeUnitAt(i))) {
          i++;
        }
        if (isFollowedByAssign(i)) {
          results.add((
            name: source.substring(start, i),
            offset: start,
            line: defLine,
          ));
        }
        continue;
      }
      i++;
    }
    return results;
  }

  void _highlightInputRange(int start, int stop) {
    final len = _pgInput.value.length;
    final s = start.clamp(0, len);
    final e = stop.clamp(s, len);
    _pgInput.focus();
    _pgInput.setSelectionRange(s, e);
  }

  void _updateSavePill() {
    if (_savedName != null) {
      _saveStatusBtn.textContent = 'Auto-saved';
      _saveStatusBtn.title = 'Auto-saving as "$_savedName" in Local Storage';
      _saveStatusBtn.classList.add('wb-save-pill-saved');
    } else {
      _saveStatusBtn.textContent = 'Not saved';
      _saveStatusBtn.title = 'Click to enter a name and auto-save';
      _saveStatusBtn.classList.remove('wb-save-pill-saved');
    }
  }

  void _commitGrammarName() {
    final newName = _grammarNameInput.value.trim();
    if (newName.isEmpty) {
      _grammarNameInput.value = _savedName ?? '';
      _syncNameInputSize();
      return;
    }
    final oldSaved = _savedName;
    if (oldSaved == newName) return;

    final entries = _readSavedEntries();
    if (entries.containsKey(newName) &&
        !window.confirm('Overwrite existing saved grammar "$newName"?')) {
      _grammarNameInput.value = oldSaved ?? '';
      _syncNameInputSize();
      return;
    }
    if (oldSaved != null) {
      entries.remove(oldSaved);
    }
    entries[newName] = _SavedEntry(
      grammar: _grammarEditor.value,
      input: _pgInput.value,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _writeSavedEntries(entries);
    window.localStorage.setItem(_activeStorageKey, newName);
    _setGrammarIdentity(newName);
    _renderSavedList();
    _showToast('Auto-saving as "$newName"');
  }

  void _autoSave() {
    final name = _savedName;
    if (name == null) return;
    final entries = _readSavedEntries();
    entries[name] = _SavedEntry(
      grammar: _grammarEditor.value,
      input: _pgInput.value,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _writeSavedEntries(entries);
    window.localStorage.setItem(_activeStorageKey, name);
    _updateSavePill();
  }

  bool _tryRestoreLastSaved() {
    final name = window.localStorage.getItem(_activeStorageKey);
    if (name == null || name.isEmpty) return false;
    final entry = _readSavedEntries()[name];
    if (entry == null) return false;
    _setGrammarIdentity(name);
    _grammarEditor.value = entry.grammar;
    _pgInput.value = entry.input;
    _compileFromEditor(name: name);
    return true;
  }

  void _renderSavedList() {
    final entries = _readSavedEntries();
    if (entries.isEmpty) {
      _savedList.innerHTML =
          '<div class="wb-menu-empty">No saved grammars yet</div>'.toJS;
      return;
    }
    final sorted = entries.entries.toList()
      ..sort((a, b) => b.value.updatedAt.compareTo(a.value.updatedAt));
    final html = StringBuffer();
    for (final e in sorted) {
      final escaped = escapeHtml(e.key);
      html.writeln(
        '<div class="wb-saved-row">'
        '<button type="button" class="wb-menu-item" role="menuitem" '
        'data-saved-open="$escaped">$escaped</button>'
        '<button type="button" class="wb-saved-delete" '
        'title="Delete $escaped" aria-label="Delete $escaped" '
        'data-saved-del="$escaped">&times;</button>'
        '</div>',
      );
    }
    _savedList.innerHTML = html.toString().toJS;

    final openBtns = _savedList.querySelectorAll('[data-saved-open]');
    for (var i = 0; i < openBtns.length; i++) {
      final btn = openBtns.item(i) as HTMLElement;
      final name = btn.getAttribute('data-saved-open');
      if (name != null) {
        btn.onClick.listen((_) {
          final entry = _readSavedEntries()[name];
          if (entry == null) return;
          _closeMenus();
          _pushHistoryBeforeEdit();
          window.localStorage.setItem(_activeStorageKey, name);
          _setGrammarIdentity(name);
          _grammarEditor.value = entry.grammar;
          _pgInput.value = entry.input;
          _compileFromEditor(name: name);
          _pushHistorySnapshot();
          _showToast('Opened "$name"');
        });
      }
    }

    final delBtns = _savedList.querySelectorAll('[data-saved-del]');
    for (var i = 0; i < delBtns.length; i++) {
      final btn = delBtns.item(i) as HTMLElement;
      final name = btn.getAttribute('data-saved-del');
      if (name != null) {
        btn.onClick.listen((event) {
          event.stopPropagation();
          final current = _readSavedEntries();
          current.remove(name);
          _writeSavedEntries(current);
          if (_savedName == name) {
            window.localStorage.removeItem(_activeStorageKey);
            _setGrammarIdentity(null);
          }
          _renderSavedList();
          _showToast('Deleted "$name"');
        });
      }
    }
  }

  void _loadPreset(String key) {
    switch (key) {
      case 'json':
        final model = importDartGrammar(_jsonDartPreset);
        _pgInput.value = _presetSamples['json'] ?? '';
        _setGrammarIdentity(null);
        _currentGrammarName = model.name;
        _applyModel(model);
      case 'math':
        final model = importDartGrammar(_mathDartPreset);
        _pgInput.value = _presetSamples['math'] ?? '';
        _setGrammarIdentity(null);
        _currentGrammarName = model.name;
        _applyModel(model);
      case 'abnf-date':
        final model = importAbnfGrammar(_abnfDatePreset, name: 'Rfc3339Date');
        _pgInput.value = _presetSamples['abnf-date'] ?? '';
        _setGrammarIdentity(null);
        _currentGrammarName = model.name;
        _applyModel(model);
      case 'antlr-expr':
        final model = importAntlrGrammar(_antlrExprPreset);
        _pgInput.value = _presetSamples['antlr-expr'] ?? '';
        _setGrammarIdentity(null);
        _currentGrammarName = model.name;
        _applyModel(model);
      case 'expr':
        _setGrammarIdentity(null);
        _grammarEditor.value = _exprPreset;
        _pgInput.value = _presetSamples['expr'] ?? '';
        _compileFromEditor(name: _currentGrammarName);
      case 'uri':
        _setGrammarIdentity(null);
        _grammarEditor.value = _uriPreset;
        _pgInput.value = _presetSamples['uri'] ?? '';
        _compileFromEditor(name: _currentGrammarName);
      case 'csv':
        _setGrammarIdentity(null);
        _grammarEditor.value = _csvPreset;
        _pgInput.value = _presetSamples['csv'] ?? '';
        _compileFromEditor(name: _currentGrammarName);
      case 'sexp':
        _setGrammarIdentity(null);
        _grammarEditor.value = _sexpPreset;
        _pgInput.value = _presetSamples['sexp'] ?? '';
        _compileFromEditor(name: _currentGrammarName);
      case 'leftrec':
        _setGrammarIdentity(null);
        _grammarEditor.value = _leftRecPreset;
        _pgInput.value = _presetSamples['leftrec'] ?? '';
        _compileFromEditor(name: _currentGrammarName);
    }
  }

  String _detectImportFormat(String source) {
    final trimmed = source.trimLeft();
    if (trimmed.startsWith('{') && trimmed.contains('"rules"')) {
      return 'json';
    }
    if (source.contains('extends GrammarDefinition') ||
        RegExp(r'\bmixin\s+\w+\s+on\b').hasMatch(source) ||
        source.contains('Parser<') ||
        source.contains('ExpressionBuilder') ||
        source.contains('ref0(')) {
      return 'dart';
    }
    if (RegExp(
      r'^\s*(?:lexer\s+|parser\s+)?grammar\s+\w+\s*;',
      multiLine: true,
    ).hasMatch(source)) {
      return 'antlr';
    }
    if (!source.contains('<-') &&
        (source.contains('=/') ||
            RegExp(r'%[xdbXB][0-9A-Fa-f]+').hasMatch(source) ||
            RegExp(r'^\s*;', multiLine: true).hasMatch(source))) {
      return 'abnf';
    }
    if (!source.contains('<-') &&
        RegExp(
          r'^\s*(?:fragment\s+)?[a-zA-Z_]\w*\s*:',
          multiLine: true,
        ).hasMatch(source) &&
        source.contains(';')) {
      return 'antlr';
    }
    return 'peg';
  }

  void _applyImport() {
    final rawSource = _importTextarea.value;
    final source = rawSource.trim();
    if (source.isEmpty) {
      _importError.hidden = false.toJS;
      _importError.textContent = 'Paste a grammar before importing.';
      return;
    }
    var format = _importFormat.value;
    if (format == 'auto') {
      format = _detectImportFormat(source);
    }
    try {
      final model = switch (format) {
        'dart' => importDartGrammar(source),
        'abnf' => importAbnfGrammar(rawSource),
        'antlr' => importAntlrGrammar(source),
        'json' => decodeGrammarJson(source),
        _ => parsePeg(source, name: 'ImportedGrammar'),
      };
      if (model.rules.isEmpty) {
        _importError.hidden = false.toJS;
        _importError.textContent = model.diagnostics.isEmpty
            ? 'No grammar rules found.'
            : model.diagnostics.first.message;
        return;
      }
      _importError.hidden = true.toJS;
      _importDialog.close();
      _pushHistoryBeforeEdit();
      _setGrammarIdentity(null);
      _currentGrammarName = model.name;
      _applyModel(model);
      _pushHistorySnapshot();
      _showToast(
        'Imported ${model.rules.length} rules from ${format.toUpperCase()}',
      );
    } on ParserException catch (error) {
      _importError.hidden = false.toJS;
      _importError.textContent =
          '${error.message} at ${error.failure.toPositionString()}';
    } on FormatException catch (error) {
      _importError.hidden = false.toJS;
      _importError.textContent = error.message;
    }
  }

  void _applyModel(GrammarModel model) {
    _grammarEditor.value = printPeg(model);
    _updateHighlightImmediate();
    _compileModel(model);
  }

  void _compileFromEditor({String? name}) {
    _updateHighlightImmediate();
    final source = _grammarEditor.value;
    try {
      final model = parsePeg(source, name: name ?? _currentGrammarName);
      if (model.definitionName != null && _savedName == null) {
        _currentGrammarName = model.name;
      }
      _grammarError.hidden = true.toJS;
      _compileModel(model);
    } on ParserException catch (error) {
      _grammarError.hidden = false.toJS;
      _grammarError.textContent =
          'PEG syntax error at ${error.failure.toPositionString()}: ${error.message}';
    }
  }

  void _compileModel(GrammarModel model) {
    final sw = Stopwatch()..start();
    final compiled = compileGrammar(model);
    final depGraph = buildDependencyGraph(model);
    sw.stop();

    _model = model;
    _compiled = compiled;
    _depGraph = depGraph;
    _optimization = null;
    _lastPlayground = null;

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

    // Update compile stats
    final errors = compiled.lintIssues
        .where((i) => i.type == LinterType.error)
        .length;
    final warnings = compiled.lintIssues
        .where((i) => i.type == LinterType.warning)
        .length;
    final infos = compiled.lintIssues
        .where((i) => i.type == LinterType.info)
        .length;
    _compileStats.textContent =
        '${model.rules.length} rules · $errors error(s), $warnings warning(s), '
        '$infos info · ${sw.elapsedMicroseconds} µs';
    _ruleCount.textContent = '${model.rules.length}';

    _lintBadge.textContent = '${compiled.lintIssues.length}';
    _lintBadge.className =
        'wb-pill '
        '${errors > 0
            ? 'wb-pill-error'
            : warnings > 0
            ? 'wb-pill-warn'
            : 'wb-pill-ok'}';

    _renderDiagnostics(compiled.diagnostics);
    _populateRuleSelect(_pgRuleSelect, model, compiled.startRule);
    _populateRuleSelect(
      _exRuleSelect,
      model,
      _selectedRule ?? compiled.startRule,
    );

    // Mark all views dirty and update only what is currently visible.
    _dirtyRuleList = true;
    _dirtyRailroad = true;
    _dirtyDeps = true;
    _dirtyAnalysis = true;
    _dirtyLinter = true;
    _dirtyOptimizer = true;
    _dirtyExamples = true;
    _dirtyPlayground = true;
    _dirtyPlaygroundSelection = false;

    _updateOptimizerBadge();
    _flushLeftPane();
    _flushActiveInspectorTab();
  }

  bool _isInspectorTabActive(String tabName) {
    final active = document.querySelector(
      '#inspector-tabs > .tab-button.active',
    );
    return active?.getAttribute('data-tab') == tabName;
  }

  OptimizationResult? _ensureOptimization() {
    final compiled = _compiled;
    if (compiled == null) return null;
    return _optimization ??= optimizeGrammar(compiled);
  }

  void _updateOptimizerBadge() {
    final compiled = _compiled;
    if (compiled == null || compiled.model.rules.isEmpty) {
      _optBadge.textContent = '0';
      _optBadge.className = 'wb-pill';
      return;
    }
    if (compiled.model.rules.length > 40 &&
        !_isInspectorTabActive('optimizer')) {
      _optBadge.textContent = '…';
      _optBadge.className = 'wb-pill';
      return;
    }
    final opt = _ensureOptimization();
    final saved = opt == null
        ? 0
        : (opt.beforeNodeCount - opt.afterNodeCount).clamp(0, 999999);
    _optBadge.textContent = opt == null ? '0' : '${opt.simplifiedRuleCount}';
    _optBadge.className = 'wb-pill ${saved > 0 ? 'wb-pill-ok' : ''}';
  }

  void _renderDiagnostics(List<ImportDiagnostic> diagnostics) {
    if (diagnostics.isEmpty) {
      _diagnosticsBanner.hidden = true.toJS;
      return;
    }
    _diagnosticsBanner.hidden = false.toJS;
    _diagnosticsSummary.textContent =
        '${diagnostics.length} import/compile diagnostic(s)';
    _diagnosticsList.innerHTML = [
      for (final d in diagnostics)
        '<li><strong>[${escapeHtml(d.severity.name)}]</strong> '
            '${d.ruleName != null ? '<code>${escapeHtml(d.ruleName!)}</code>: ' : ''}'
            '${escapeHtml(d.message)}</li>',
    ].join().toJS;
  }

  void _renderRuleList() {
    final model = _model;
    final compiled = _compiled;
    final depGraph = _depGraph;
    if (model == null || compiled == null || depGraph == null) return;
    final query = _ruleFilter.value.trim().toLowerCase();
    final filtered = model.rules
        .where((r) => query.isEmpty || r.name.toLowerCase().contains(query))
        .toList();
    _ruleCount.textContent = '${filtered.length}';

    final hitCounts = <String, int>{};
    if (_showProfileBadges && _lastPlayground != null) {
      for (final p in _lastPlayground!.profileEntries) {
        if (p.isRule && p.count > 0) {
          hitCounts[p.label] = p.count;
        }
      }
    }

    final html = StringBuffer();
    for (final rule in filtered) {
      final isSelected = rule.name == _selectedRule;
      final isStart = rule.name == compiled.startRule;
      final isNullable = compiled.isRuleNullable(rule.name);
      final isCycle = depGraph.cycleRules.contains(rule.name);
      final lintCount = compiled.ruleLintCount(rule.name);
      final hits = hitCounts[rule.name];
      html.writeln(
        '<li class="wb-rule-item${isSelected ? ' active' : ''}" '
        'data-rule="${escapeHtml(rule.name)}" '
        'title="Click to select · Double-click to rename">'
        '<span class="wb-rule-label">${escapeHtml(rule.name)}'
        '${rule.parameters.isNotEmpty ? '(${rule.parameterNames.join(',')})' : ''}</span>'
        '<span class="wb-rule-badges">'
        '${hits != null ? '<span class="wb-pill wb-pill-hits" title="Profile activations">$hits×</span>' : ''}'
        '${isStart ? '<span class="wb-pill wb-pill-start" title="Start rule">S</span>' : ''}'
        '${isNullable ? '<span class="wb-pill wb-pill-null" title="Nullable">ε</span>' : ''}'
        '${isCycle ? '<span class="wb-pill wb-pill-cycle" title="Cyclic">↺</span>' : ''}'
        '${lintCount > 0 ? '<span class="wb-pill wb-pill-warn" title="Lint issues">$lintCount</span>' : ''}'
        '</span></li>',
      );
    }
    _ruleList.innerHTML = html.toString().toJS;

    final items = _ruleList.querySelectorAll('.wb-rule-item');
    for (var i = 0; i < items.length; i++) {
      final item = items.item(i) as HTMLElement;
      final name = item.getAttribute('data-rule');
      if (name != null) {
        item.onClick.listen((event) {
          if (item.querySelector('input.wb-rename-input') != null) return;
          _selectRule(name);
          if (_isMobileViewport() && event.detail == 1) {
            _closeMobileDrawer();
          }
        });
        item.onDoubleClick.listen((event) {
          event.stopPropagation();
          _startInlineRename(item, name);
        });
      }
    }
  }

  void _startRenameSelectedRule() {
    final name = _selectedRule;
    final model = _model;
    if (name == null || model == null || model.ruleByName(name) == null) {
      _showToast('Select a production to rename');
      return;
    }
    if (!_isLeftPaneVisible()) {
      _toggleLeftPane();
    }
    _flushLeftPane();
    final items = _ruleList.querySelectorAll('.wb-rule-item');
    for (var i = 0; i < items.length; i++) {
      final item = items.item(i) as HTMLElement;
      if (item.getAttribute('data-rule') == name) {
        item.scrollIntoView();
        _startInlineRename(item, name);
        return;
      }
    }
    // Rule filtered out of sidebar: clear filter and re-open inline rename.
    _ruleFilter.value = '';
    _renderRuleList();
    final allItems = _ruleList.querySelectorAll('.wb-rule-item');
    for (var i = 0; i < allItems.length; i++) {
      final item = allItems.item(i) as HTMLElement;
      if (item.getAttribute('data-rule') == name) {
        item.scrollIntoView();
        _startInlineRename(item, name);
        return;
      }
    }
  }

  void _startInlineRename(HTMLElement item, String oldName) {
    if (item.querySelector('input.wb-rename-input') != null) return;
    final label = item.querySelector('.wb-rule-label') as HTMLElement?;
    if (label == null) return;

    final input = document.createElement('input') as HTMLInputElement;
    input.type = 'text';
    input.className = 'wb-rename-input';
    input.value = oldName;
    input.setAttribute('aria-label', 'Rename production $oldName');
    label.replaceWith(input);
    input.focus();
    input.select();

    var finished = false;
    void cancel() {
      if (finished) return;
      finished = true;
      input.replaceWith(label);
    }

    void commit() {
      if (finished) return;
      finished = true;
      final newName = input.value.trim();
      if (newName == oldName || newName.isEmpty) {
        input.replaceWith(label);
        return;
      }
      final error = _commitRuleRename(oldName, newName);
      if (error != null) {
        input.replaceWith(label);
        _showToast(error);
      }
    }

    input.addEventListener(
      'keydown',
      ((Event raw) {
        final e = raw as KeyboardEvent;
        e.stopPropagation();
        if (e.key == 'Enter') {
          e.preventDefault();
          commit();
        } else if (e.key == 'Escape') {
          e.preventDefault();
          cancel();
        }
      }).toJS,
    );
    input.addEventListener('blur', ((Event _) => commit()).toJS);
    input.addEventListener('click', ((Event e) => e.stopPropagation()).toJS);
  }

  String? _commitRuleRename(String oldName, String newName) {
    final model = _model;
    if (model == null) return 'No grammar loaded.';
    final validation = validateProductionName(newName);
    if (validation != null) return validation;
    if (oldName != newName && model.ruleByName(newName) != null) {
      return 'Production "$newName" already exists.';
    }
    _pushHistoryBeforeEdit();
    final updated = renameProductionInPeg(
      _grammarEditor.value,
      oldName,
      newName,
    );
    _selectedRule = newName;
    _grammarEditor.value = updated;
    _updateHighlightImmediate();
    _compileFromEditor();
    _pushHistorySnapshot();
    _autoSave();
    _showToast('Renamed "$oldName" → "$newName"');
    return null;
  }

  void _refactorInlineSelectedRule() {
    final model = _model;
    final name = _selectedRule;
    if (model == null || name == null) {
      _showToast('Select a production to inline');
      return;
    }
    try {
      final updated = inlineProduction(model, name);
      _pushHistoryBeforeEdit();
      _applyModel(updated);
      _pushHistorySnapshot();
      _autoSave();
      _showToast('Inlined "$name"');
    } on ArgumentError catch (e) {
      _showToast(e.message?.toString() ?? 'Cannot inline "$name"');
    }
  }

  void _refactorRemoveUnused() {
    final model = _model;
    if (model == null) return;
    final updated = removeUnusedProductions(model);
    final removed = model.rules.length - updated.rules.length;
    if (removed == 0) {
      _showToast('No unused productions found');
      return;
    }
    _pushHistoryBeforeEdit();
    _applyModel(updated);
    _pushHistorySnapshot();
    _autoSave();
    _showToast('Removed $removed unused production(s)');
  }

  void _refactorSortRules() {
    final model = _model;
    if (model == null) return;
    final updated = sortProductions(model);
    _pushHistoryBeforeEdit();
    _applyModel(updated);
    _pushHistorySnapshot();
    _autoSave();
    _showToast('Sorted productions alphabetically');
  }

  void _refactorFormatGrammar() {
    final model = _model;
    if (model == null) return;
    _pushHistoryBeforeEdit();
    _applyModel(model);
    _pushHistorySnapshot();
    _autoSave();
    _showToast('Formatted grammar');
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

    if (previous != name) {
      // O(1) DOM class updates — never rebuild SVG, graph layout, or rule list.
      _syncHighlightSelectedRule(previous, name);
      _syncRuleListSelection(name);
      _syncRailroadSelection(name, scrollToSelected: true);
      _syncDependencyGraphSelection(name);

      _dirtyAnalysis = true;
      _dirtyPlaygroundSelection = true;
      if (_model?.ruleByName(name)?.parameters.isEmpty == true &&
          _exRuleSelect.value != name) {
        _exRuleSelect.value = name;
        _dirtyExamples = true;
      }

      _lazyAnalysisTimer?.cancel();
      if (_isRightPaneVisible()) {
        final tab = _activeInspectorTabName();
        if (tab == 'analysis' || tab == 'examples' || tab == 'playground') {
          _lazyAnalysisTimer = Timer(
            const Duration(milliseconds: 60),
            _flushActiveInspectorTab,
          );
        }
      }
    } else {
      _syncRailroadSelection(name, scrollToSelected: true);
    }

    if (revealInEditor) {
      _revealRuleInEditor(name, focusRule: focusEditorRule);
    }
  }

  void _syncRuleListSelection(String name) {
    if (_dirtyRuleList) return;
    final prevActive = _ruleList.querySelector('.wb-rule-item.active');
    prevActive?.classList.remove('active');
    final items = _ruleList.querySelectorAll('.wb-rule-item');
    for (var i = 0; i < items.length; i++) {
      final item = items.item(i) as HTMLElement;
      if (item.getAttribute('data-rule') == name) {
        item.classList.add('active');
        if (_isLeftPaneVisible()) {
          item.scrollIntoView();
        }
        break;
      }
    }
  }

  void _syncRailroadSelection(String name, {bool scrollToSelected = false}) {
    if (_dirtyRailroad) return;
    final prev = _railroadOutput.querySelector('.rr-rule-selected');
    prev?.classList.remove('rr-rule-selected');
    final sections = _railroadOutput.querySelectorAll('[data-rule-section]');
    Element? targetSection;
    for (var i = 0; i < sections.length; i++) {
      final section = sections.item(i) as Element;
      if (section.getAttribute('data-rule-section') == name) {
        section.classList.add('rr-rule-selected');
        targetSection = section;
        break;
      }
    }
    if (scrollToSelected &&
        targetSection != null &&
        _isRightPaneVisible() &&
        _activeInspectorTabName() == 'railroad') {
      final canvasRect = _railroadOutput.getBoundingClientRect();
      final sectionRect = targetSection.getBoundingClientRect();
      if (sectionRect.top < canvasRect.top ||
          sectionRect.bottom > canvasRect.bottom) {
        targetSection.scrollIntoView();
      }
    }
  }

  void _syncDependencyGraphSelection(String name) {
    if (_dirtyDeps) return;
    final prev = _depsOutput.querySelector('.dg-node-selected');
    prev?.classList.remove('dg-node-selected');
    final nodes = _depsOutput.querySelectorAll('.dg-node[data-rule]');
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes.item(i) as Element;
      if (node.getAttribute('data-rule') == name) {
        node.classList.add('dg-node-selected');
        break;
      }
    }
  }

  void _syncPlaygroundRuleHighlight() {
    final selected = _selectedRule;
    final traceRows = _pgTrace.querySelectorAll('.wb-trace-row[data-rule]');
    for (var i = 0; i < traceRows.length; i++) {
      final row = traceRows.item(i) as HTMLElement;
      row.classList.toggle(
        'wb-trace-row-match',
        selected != null && row.getAttribute('data-rule') == selected,
      );
    }
    for (final panel in [_pgResult, _pgDiagnose, _pgProfile, _pgBacktrack]) {
      final links = panel.querySelectorAll('.wb-rule-link[data-rule]');
      for (var i = 0; i < links.length; i++) {
        final link = links.item(i) as HTMLElement;
        link.classList.toggle(
          'active',
          selected != null && link.getAttribute('data-rule') == selected,
        );
      }
    }
  }

  String _currentRailroadSvg() {
    final model = _model;
    if (model == null) return '';
    return renderGrammarRailroadSvg(model, selectedRule: _selectedRule);
  }

  void _enableDragPan(HTMLElement canvas) {
    var isDown = false;
    var didDrag = false;
    var suppressClick = false;
    var startX = 0.0;
    var startY = 0.0;
    var startLeft = 0.0;
    var startTop = 0.0;

    canvas.onMouseDown.listen((event) {
      if (event.button != 0) return;
      isDown = true;
      didDrag = false;
      startX = event.clientXDouble;
      startY = event.clientYDouble;
      startLeft = canvas.scrollLeft;
      startTop = canvas.scrollTop;
    });

    window.addEventListener(
      'mousemove',
      ((Event raw) {
        if (!isDown) return;
        final event = raw as MouseEvent;
        final dx = event.clientXDouble - startX;
        final dy = event.clientYDouble - startY;
        if (!didDrag && (dx.abs() > 4 || dy.abs() > 4)) {
          didDrag = true;
          canvas.classList.add('wb-dragging');
        }
        if (didDrag) {
          event.preventDefault();
          canvas.scrollLeft = startLeft - dx;
          canvas.scrollTop = startTop - dy;
        }
      }).toJS,
    );

    window.addEventListener(
      'mouseup',
      ((Event _) {
        if (!isDown) return;
        isDown = false;
        if (didDrag) {
          canvas.classList.remove('wb-dragging');
          suppressClick = true;
          Timer(Duration.zero, () => suppressClick = false);
        }
      }).toJS,
    );

    canvas.addEventListener(
      'click',
      ((Event event) {
        if (suppressClick) {
          event.stopPropagation();
          event.preventDefault();
          suppressClick = false;
        }
      }).toJS,
      AddEventListenerOptions(capture: true),
    );
  }

  void _renderRailroad({bool scrollToSelected = false}) {
    final prevLeft = _railroadOutput.scrollLeft;
    final prevTop = _railroadOutput.scrollTop;
    final svg = _currentRailroadSvg();
    _railroadOutput.innerHTML = svg.toJS;
    _wireSvgRuleClicks(_railroadOutput);
    _railroadOutput.scrollLeft = prevLeft;
    _railroadOutput.scrollTop = prevTop;
    final selected = _selectedRule;
    if (scrollToSelected && selected != null) {
      final sections = _railroadOutput.querySelectorAll('[data-rule-section]');
      final canvasRect = _railroadOutput.getBoundingClientRect();
      for (var i = 0; i < sections.length; i++) {
        final section = sections.item(i) as Element;
        if (section.getAttribute('data-rule-section') == selected) {
          final sectionRect = section.getBoundingClientRect();
          if (sectionRect.top < canvasRect.top ||
              sectionRect.bottom > canvasRect.bottom) {
            section.scrollIntoView();
          }
          break;
        }
      }
    }
  }

  void _scheduleDependencyGraphRender() {
    final dg = _depGraph;
    if (dg == null) return;
    final token = ++_depsRenderToken;
    if (dg.graph.vertices.length > 35) {
      _depsOutput.innerHTML =
          '<p class="wb-muted">Computing layout for ${dg.graph.vertices.length} rules…</p>'
              .toJS;
      Timer(const Duration(milliseconds: 24), () {
        if (token != _depsRenderToken) return;
        _renderDependencyGraph();
      });
    } else {
      _renderDependencyGraph();
    }
  }

  void _renderDependencyGraph() {
    final dg = _depGraph;
    if (dg == null) return;
    final prevLeft = _depsOutput.scrollLeft;
    final prevTop = _depsOutput.scrollTop;
    final layout = switch (_dgLayout.value) {
      'stress' => DependencyLayoutKind.stress,
      'tree' => DependencyLayoutKind.tree,
      'radial' => DependencyLayoutKind.radial,
      _ => DependencyLayoutKind.layered,
    };
    _depsOutput.innerHTML = renderDependencyGraphSvg(
      dg,
      layout: layout,
      selectedRule: _selectedRule,
    ).toJS;
    _wireSvgRuleClicks(_depsOutput);
    _depsOutput.scrollLeft = prevLeft;
    _depsOutput.scrollTop = prevTop;
  }

  void _wireSvgRuleClicks(HTMLElement container) {
    final nodes = container.querySelectorAll('[data-rule]');
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes.item(i) as Element;
      final name = node.getAttribute('data-rule');
      if (name != null) {
        node.addEventListener('click', ((Event _) => _selectRule(name)).toJS);
      }
    }
  }

  void _renderAnalysis() {
    final compiled = _compiled;
    final name = _selectedRule;
    if (compiled == null || name == null) {
      _analysisOutput.innerHTML = '<p class="wb-muted">Select a rule.</p>'.toJS;
      return;
    }
    final analysis = compiled.analyzeRule(name);
    if (analysis == null) {
      _analysisOutput.innerHTML =
          '<p class="wb-muted">No compiled analysis for '
                  '<code>${escapeHtml(name)}</code> (parameterized or unreachable).</p>'
              .toJS;
      return;
    }
    String pills(List<String> items, String empty) => items.isEmpty
        ? '<span class="wb-muted">$empty</span>'
        : '<div class="wb-set-pills">'
              '${items.map((t) => '<span class="wb-term-pill">${escapeHtml(t)}</span>').join()}'
              '</div>';

    _analysisOutput.innerHTML =
        '''
      <h3>Rule: <code>${escapeHtml(analysis.ruleName)}</code></h3>
      <p>Nullable: <span class="wb-pill ${analysis.isNullable ? 'wb-pill-null' : ''}">${analysis.isNullable ? 'yes (ε)' : 'no'}</span></p>
      <h3>FIRST set (${analysis.firstSet.length})</h3>
      ${pills(analysis.firstSet, 'empty')}
      <h3>FOLLOW set (${analysis.followSet.length})</h3>
      ${pills(analysis.followSet, 'empty (or EOF)')}
      <h3>Left-Recursion Cycle Set</h3>
      ${pills(analysis.cycleSet, 'No left-recursion cycle detected')}
    '''
            .toJS;
  }

  void _renderLinter() {
    final compiled = _compiled;
    if (compiled == null) return;
    if (compiled.lintIssues.isEmpty) {
      _linterOutput.innerHTML =
          '<p class="wb-trace-ok"><strong>No lint issues found.</strong></p>'
              .toJS;
      return;
    }
    final out = StringBuffer();
    for (final issue in compiled.lintIssues) {
      final cls = switch (issue.type) {
        LinterType.error => 'wb-lint-error',
        LinterType.warning => 'wb-lint-warning',
        LinterType.info => 'wb-lint-info',
      };
      final owner = compiled.owningRuleOf(issue.parser);
      out.writeln(
        '<div class="wb-lint-item $cls"${owner != null ? ' data-owner="${escapeHtml(owner)}"' : ''}>'
        '<div class="wb-lint-title">[${escapeHtml(issue.type.name.toUpperCase())}] '
        '${escapeHtml(issue.title)}'
        '${owner != null ? ' — <code>${escapeHtml(owner)}</code>' : ''}</div>'
        '<div class="wb-lint-desc">${escapeHtml(issue.description)}</div>'
        '</div>',
      );
    }
    _linterOutput.innerHTML = out.toString().toJS;

    final cards = _linterOutput.querySelectorAll('[data-owner]');
    for (var i = 0; i < cards.length; i++) {
      final card = cards.item(i) as HTMLElement;
      final owner = card.getAttribute('data-owner');
      if (owner != null) {
        card.onClick.listen((_) => _selectRule(owner));
      }
    }
  }

  void _renderOptimizer() {
    final opt = _ensureOptimization();
    if (opt == null) {
      _optStats.textContent = 'No compiled grammar';
      _optApplyBtn.disabled = true;
      _optimizerOutput.innerHTML =
          '<p class="wb-muted">Compile a grammar to run optimize().</p>'.toJS;
      return;
    }

    final diffs = opt.ruleDiffs.where((d) => d.changed).toList();
    final delta = opt.beforeNodeCount - opt.afterNodeCount;
    final pct = opt.beforeNodeCount > 0
        ? (delta * 100 / opt.beforeNodeCount).round()
        : 0;
    _optStats.textContent =
        'Nodes: ${opt.beforeNodeCount} → ${opt.afterNodeCount} '
        '(${delta >= 0 ? '-$delta' : '+${-delta}'}, $pct%) · '
        '${diffs.length} rule(s) to simplify';
    _optBadge.textContent = '${diffs.length}';
    _optApplyBtn.disabled = diffs.isEmpty;

    if (diffs.isEmpty) {
      _optimizerOutput.innerHTML =
          '<p class="wb-trace-ok"><strong>Grammar is already optimal!</strong> '
                  'No rule bodies changed (${opt.beforeNodeCount} → ${opt.afterNodeCount} nodes).</p>'
              .toJS;
      return;
    }

    final out = StringBuffer();
    for (final diff in diffs) {
      final status = diff.beforeRule == null
          ? 'deduplicated'
          : diff.afterRule == null
          ? 'inlined / removed'
          : 'simplified';
      final beforeRr = diff.beforeRule == null
          ? '<span class="wb-muted">—</span>'
          : renderRuleRailroadSvg(diff.beforeRule!);
      final afterRr = diff.afterRule == null
          ? '<span class="wb-muted">—</span>'
          : renderRuleRailroadSvg(diff.afterRule!);
      final reasonsHtml = diff.reasons.isEmpty
          ? ''
          : '<ul class="wb-opt-reasons">'
                '${diff.reasons.map((r) => '<li>${escapeHtml(r)}</li>').join()}'
                '</ul>';
      out.writeln(
        '<div class="wb-opt-card wb-opt-card-changed">'
        '<div class="wb-opt-card-header">'
        '<button type="button" class="wb-rule-link" data-rule="${escapeHtml(diff.ruleName)}">'
        '${escapeHtml(diff.ruleName)}</button>'
        '<span class="wb-opt-card-actions">'
        '<span class="wb-pill wb-pill-ok">$status</span>'
        '<button type="button" class="button button-outline button-sm" '
        'data-opt-apply="${escapeHtml(diff.ruleName)}">Apply</button>'
        '</span>'
        '</div>'
        '$reasonsHtml'
        '<div class="wb-opt-grid">'
        '<div class="wb-opt-col wb-opt-before">'
        '<h4>Before</h4>'
        '<pre>${escapeHtml(diff.beforePeg.isEmpty ? '—' : diff.beforePeg)}</pre>'
        '<div class="wb-opt-rr">$beforeRr</div>'
        '</div>'
        '<div class="wb-opt-col wb-opt-after">'
        '<h4>After</h4>'
        '<pre>${escapeHtml(diff.afterPeg.isEmpty ? '—' : diff.afterPeg)}</pre>'
        '<div class="wb-opt-rr">$afterRr</div>'
        '</div>'
        '</div>'
        '</div>',
      );
    }
    _optimizerOutput.innerHTML = out.toString().toJS;

    final links = _optimizerOutput.querySelectorAll('[data-rule]');
    for (var i = 0; i < links.length; i++) {
      final link = links.item(i) as HTMLElement;
      final rule = link.getAttribute('data-rule');
      if (rule != null) {
        link.onClick.listen((_) => _selectRule(rule));
      }
    }

    final applyButtons = _optimizerOutput.querySelectorAll('[data-opt-apply]');
    for (var i = 0; i < applyButtons.length; i++) {
      final btn = applyButtons.item(i) as HTMLElement;
      final ruleName = btn.getAttribute('data-opt-apply');
      if (ruleName != null) {
        btn.onClick.listen((_) {
          final currentModel = _model;
          if (currentModel == null) return;
          final updated = applyRuleOptimization(currentModel, opt, ruleName);
          if (updated == currentModel) return;
          _pushHistoryBeforeEdit();
          _applyModel(updated);
          _pushHistorySnapshot();
          _autoSave();
          _showToast('Applied optimization to "$ruleName"');
        });
      }
    }
  }

  void _renderExamples() {
    final compiled = _compiled;
    if (compiled == null) {
      _examplesOutput.innerHTML =
          '<p class="wb-muted">Compile a grammar to generate examples.</p>'
              .toJS;
      return;
    }
    final ruleName = _exRuleSelect.value.isEmpty
        ? compiled.startRule
        : _exRuleSelect.value;
    final seed = int.tryParse(_exSeed.value) ?? 42;
    final maxDepth = (int.tryParse(_exDepth.value) ?? 6).clamp(1, 20);
    final maxRepeat = (int.tryParse(_exRepeat.value) ?? 4).clamp(0, 16);
    final count = (int.tryParse(_exCount.value) ?? 5).clamp(1, 30);

    final examples = generateExamples(
      compiled,
      ruleName: ruleName,
      count: count,
      seed: seed,
      maxDepth: maxDepth,
      maxRepeat: maxRepeat,
    );

    if (examples.isEmpty) {
      _examplesOutput.innerHTML =
          '<p class="wb-muted">Could not synthesize finite examples for '
                  '<code>${escapeHtml(ruleName)}</code> (rule may be uninhabited or blocked by lookahead).</p>'
              .toJS;
      return;
    }

    final out = StringBuffer();
    for (var i = 0; i < examples.length; i++) {
      final ex = examples[i];
      final badgeCls = ex.verified ? 'wb-pill-ok' : 'wb-pill-warn';
      final badgeText = ex.verified ? '✓ verified' : '⚠ unverified';
      final display = ex.text.isEmpty ? 'ε (empty string)' : ex.text;
      out.writeln(
        '<div class="wb-example-card">'
        '<div class="wb-example-head">'
        '<span><span class="wb-pill $badgeCls">$badgeText</span> '
        '<span class="wb-muted">seed ${ex.seed} · ${ex.text.length} chars</span></span>'
        '<span class="wb-example-actions">'
        '<button type="button" class="button button-outline button-sm" data-ex-copy="$i">Copy</button>'
        '<button type="button" class="button button-sm" data-ex-send="$i">Send to Playground</button>'
        '</span>'
        '</div>'
        '<pre class="wb-example-pre">${escapeHtml(display)}</pre>'
        '</div>',
      );
    }
    _examplesOutput.innerHTML = out.toString().toJS;

    final copyBtns = _examplesOutput.querySelectorAll('[data-ex-copy]');
    for (var i = 0; i < copyBtns.length; i++) {
      final btn = copyBtns.item(i) as HTMLElement;
      final idx = int.tryParse(btn.getAttribute('data-ex-copy') ?? '');
      if (idx != null && idx < examples.length) {
        btn.onClick.listen(
          (_) => _copyText(examples[idx].text, 'Example copied'),
        );
      }
    }

    final sendBtns = _examplesOutput.querySelectorAll('[data-ex-send]');
    for (var i = 0; i < sendBtns.length; i++) {
      final btn = sendBtns.item(i) as HTMLElement;
      final idx = int.tryParse(btn.getAttribute('data-ex-send') ?? '');
      if (idx != null && idx < examples.length) {
        btn.onClick.listen((_) {
          _pgRuleSelect.value = ruleName;
          _pgInput.value = examples[idx].text;
          _dirtyPlayground = true;
          _activateInspectorTab('playground');
          _showToast('Sent example to Playground ($ruleName)');
        });
      }
    }
  }

  void _populateRuleSelect(
    HTMLSelectElement select,
    GrammarModel model,
    String fallbackRule,
  ) {
    final previous = select.value;
    select.innerHTML = [
      for (final rule in model.rules)
        if (rule.parameters.isEmpty)
          '<option value="${escapeHtml(rule.name)}">${escapeHtml(rule.name)}</option>',
    ].join().toJS;
    if (previous.isNotEmpty &&
        model.ruleByName(previous)?.parameters.isEmpty == true) {
      select.value = previous;
    } else {
      select.value = fallbackRule;
    }
  }

  String _formatResultValueHtml(Object? value) {
    if (value is Token) {
      return '<button type="button" class="wb-result-token" '
          'data-start="${value.start}" data-stop="${value.stop}" '
          'title="Select input [${value.start}..${value.stop}]">'
          '${escapeHtml(value.toString())}</button>';
    }
    if (value is SeparatedList) {
      return '[${value.sequential.map(_formatResultValueHtml).join(', ')}]';
    }
    if (value is List) {
      return '[${value.map(_formatResultValueHtml).join(', ')}]';
    }
    return escapeHtml(value.toString());
  }

  void _runPlayground() {
    final compiled = _compiled;
    if (compiled == null) return;
    final input = _pgInput.value;
    final ruleName = _pgRuleSelect.value.isEmpty ? null : _pgRuleSelect.value;
    final effectiveRule = ruleName ?? compiled.startRule;
    final result = runPlayground(
      compiled,
      input,
      ruleName: ruleName,
      labeledOnlyTrace: _pgRulesOnly.checked,
    );
    _lastPlayground = result;
    _updatePlaygroundHeatmap();
    if (_showProfileBadges) {
      _dirtyRuleList = true;
      _flushLeftPane();
    }

    _pgStats.textContent =
        '${result.steps} steps · ${result.elapsedMicroseconds} µs';

    // Result tab
    if (result.succeeded) {
      final endPos = result.matchedPosition ?? input.length;
      final trailing = endPos < input.length
          ? ' <span class="wb-muted">(${input.length - endPos} trailing)</span>'
          : '';
      _pgResult.innerHTML =
          '<div class="wb-pg-header">'
                  '<span class="wb-trace-ok"><strong>Success</strong></span>'
                  '<button type="button" class="wb-rule-link" '
                  'data-rule="${escapeHtml(effectiveRule)}">'
                  '${escapeHtml(effectiveRule)}</button>'
                  '<button type="button" class="wb-span-link" '
                  'data-start="0" data-stop="$endPos" '
                  'title="Select matched input">[0..$endPos]</button>'
                  '$trailing'
                  '</div>'
                  '<pre>${_formatResultValueHtml(result.value)}</pre>'
              .toJS;
    } else {
      final loc = result.failureLocation;
      final failPos = (result.failurePosition ?? 0).clamp(0, input.length);
      final locBtn = loc == null
          ? ''
          : '<button type="button" class="wb-span-link" data-pos="$failPos" '
                'title="Jump to failure position">at ${loc.line}:${loc.column}</button>';
      final kindLabel = result.blockedByLintErrors
          ? 'Blocked by lint error'
          : result.stepLimitExceeded
          ? 'Step limit exceeded'
          : 'Failure';
      final actions = StringBuffer();
      if (result.blockedByLintErrors) {
        actions.write(
          '<button type="button" class="wb-action-link" data-open-tab="linter">'
          'Inspect in Linter</button>',
        );
      }
      if (result.diagnoseEntries.isNotEmpty) {
        actions.write(
          '<button type="button" class="wb-action-link" data-open-subtab="diagnose">'
          'View Diagnose</button>',
        );
      }
      if (result.traceTree.isNotEmpty) {
        actions.write(
          '<button type="button" class="wb-action-link" data-open-subtab="trace">'
          'View Trace</button>',
        );
      }
      _pgResult.innerHTML =
          '<div class="wb-pg-header">'
                  '<span class="wb-trace-fail"><strong>$kindLabel</strong></span>'
                  '<button type="button" class="wb-rule-link" '
                  'data-rule="${escapeHtml(effectiveRule)}">'
                  '${escapeHtml(effectiveRule)}</button>'
                  '$locBtn'
                  '$actions'
                  '</div>'
                  '<pre>${escapeHtml(result.failureMessage ?? '')}</pre>'
              .toJS;
    }

    _wirePlaygroundResultClicks(compiled, input.length);
    _renderCollapsibleTrace(result, input.length);
    _renderDiagnose(compiled, result, input);
    _renderProfile(result);
    _renderBacktrack(result, input);
    _renderProgress(result, input.length);
    _syncPlaygroundRuleHighlight();
  }

  void _renderCollapsibleTrace(PlaygroundResult result, int inputLength) {
    if (result.traceTree.isEmpty) {
      _pgTrace.innerHTML =
          '<span class="wb-muted">No trace events captured.</span>'.toJS;
      return;
    }

    final out = StringBuffer()
      ..writeln(
        '<div class="wb-trace-toolbar">'
        '<button type="button" class="button button-outline button-sm" id="trace-expand-all">Expand all</button>'
        '<button type="button" class="button button-outline button-sm" id="trace-collapse-all">Collapse all</button>'
        '<span class="wb-muted">${result.traceEntries.length} event(s)</span>'
        '</div>',
      )
      ..writeln('<ul class="wb-trace-tree">');

    void writeNode(TraceNode node) {
      final hasChildren = node.children.isNotEmpty;
      final cls = node.succeeded ? 'wb-trace-ok' : 'wb-trace-fail';
      final detail = node.succeeded
          ? (node.valuePreview ?? '')
          : (node.message ?? 'failed');
      final isRuleMatch = node.isRule && node.label == _selectedRule;
      final ruleAttr = node.isRule
          ? ' data-rule="${escapeHtml(node.label)}"'
          : '';
      final toggleHtml = hasChildren
          ? '<button type="button" class="wb-trace-toggle" aria-expanded="true" title="Toggle subtree">▾</button>'
          : '<span class="wb-trace-leaf-pad"></span>';
      out.writeln('<li class="wb-trace-node">');
      out.writeln(
        '<div class="wb-trace-row${isRuleMatch ? ' wb-trace-row-match' : ''}" '
        'data-start="${node.start}" data-stop="${node.stop}" '
        'data-ok="${node.succeeded ? '1' : '0'}"$ruleAttr>$toggleHtml'
        '<span class="$cls">${node.succeeded ? '✓' : '✗'} ${escapeHtml(node.label)}</span> '
        '<span class="wb-trace-span">[${node.start}..${node.stop}]</span> '
        '${escapeHtml(detail)}</div>',
      );
      if (hasChildren) {
        out.writeln('<ul class="wb-trace-children">');
        for (final child in node.children) {
          writeNode(child);
        }
        out.writeln('</ul>');
      }
      out.writeln('</li>');
    }

    for (final root in result.traceTree) {
      writeNode(root);
    }
    out.writeln('</ul>');
    if (result.traceTruncated) {
      out.writeln(
        '<div class="wb-muted">Trace truncated to protect browser responsiveness.</div>',
      );
    }
    _pgTrace.innerHTML = out.toString().toJS;

    final toggles = _pgTrace.querySelectorAll('.wb-trace-toggle');
    for (var i = 0; i < toggles.length; i++) {
      final btn = toggles.item(i) as HTMLElement;
      btn.onClick.listen((event) {
        event.stopPropagation();
        final li = btn.closest('.wb-trace-node');
        if (li == null) return;
        final collapsed = li.classList.toggle('collapsed');
        btn.textContent = collapsed ? '▸' : '▾';
        btn.setAttribute('aria-expanded', collapsed ? 'false' : 'true');
      });
    }

    _pgTrace
        .querySelector('#trace-expand-all')
        ?.addEventListener(
          'click',
          ((Event _) {
            final nodes = _pgTrace.querySelectorAll('.wb-trace-node');
            for (var i = 0; i < nodes.length; i++) {
              final li = nodes.item(i) as HTMLElement;
              li.classList.remove('collapsed');
              final btn = li.querySelector(
                ':scope > .wb-trace-row > .wb-trace-toggle',
              );
              if (btn != null) {
                btn.textContent = '▾';
                btn.setAttribute('aria-expanded', 'true');
              }
            }
          }).toJS,
        );

    _pgTrace
        .querySelector('#trace-collapse-all')
        ?.addEventListener(
          'click',
          ((Event _) {
            final nodes = _pgTrace.querySelectorAll('.wb-trace-node');
            for (var i = 0; i < nodes.length; i++) {
              final li = nodes.item(i) as HTMLElement;
              if (li.querySelector(':scope > .wb-trace-children') == null) {
                continue;
              }
              li.classList.add('collapsed');
              final btn = li.querySelector(
                ':scope > .wb-trace-row > .wb-trace-toggle',
              );
              if (btn != null) {
                btn.textContent = '▸';
                btn.setAttribute('aria-expanded', 'false');
              }
            }
          }).toJS,
        );

    _wireTraceRowClicks(inputLength);
  }

  void _renderDiagnose(
    CompiledGrammar compiled,
    PlaygroundResult result,
    String input,
  ) {
    if (result.succeeded) {
      _pgDiagnose.innerHTML =
          '<span class="wb-trace-ok">No failure — input parsed cleanly.</span>'
              .toJS;
    } else if (result.diagnoseEntries.isEmpty) {
      _pgDiagnose.innerHTML =
          '<span class="wb-muted">${escapeHtml(result.failureMessage ?? 'No detailed diagnostics available.')}</span>'
              .toJS;
    } else {
      final out = StringBuffer();
      final pos = result.diagnoseEntries.first.position.clamp(0, input.length);
      final before = escapeHtml(input.substring(0, pos));
      final after = escapeHtml(input.substring(pos));
      out.write(
        '<div class="wb-diag-card wb-diag-card-clickable" data-pos="$pos" '
        'title="Jump to input position $pos">'
        '<strong>Farthest failure position ($pos):</strong>'
        '<pre>$before<span class="wb-diag-caret">▲</span>$after</pre></div>',
      );
      for (final d in result.diagnoseEntries) {
        final stackHtml = d.stack
            .map((frame) {
              if (compiled.model.ruleByName(frame) != null) {
                final activeCls = frame == _selectedRule ? ' active' : '';
                return '<button type="button" class="wb-rule-link$activeCls" '
                    'data-rule="${escapeHtml(frame)}" '
                    'data-pos="${d.position}">${escapeHtml(frame)}</button>';
              }
              return '<span class="wb-muted">${escapeHtml(frame)}</span>';
            })
            .join('<span class="wb-muted">›</span>');
        out.write(
          '<div class="wb-diag-card">'
          '<div class="wb-diag-header" data-pos="${d.position}" '
          'title="Jump to input position ${d.position}">'
          '<strong>${d.line}:${d.column}: ${escapeHtml(d.message)}</strong>'
          '</div>'
          '<div class="wb-diag-stack">$stackHtml</div>'
          '</div>',
        );
      }
      _pgDiagnose.innerHTML = out.toString().toJS;
      _wireDiagnoseClicks(input.length);
    }
  }

  void _renderProfile(PlaygroundResult result) {
    if (result.profileEntries.isEmpty) {
      _pgProfile.innerHTML =
          '<span class="wb-muted">No profile data captured.</span>'.toJS;
      return;
    }
    final sorted = List<ProfileEntry>.of(result.profileEntries);
    if (_profileSortBy == 'calls') {
      sorted.sort((a, b) => b.count.compareTo(a.count));
    } else {
      sorted.sort(
        (a, b) => b.elapsedMicroseconds.compareTo(a.elapsedMicroseconds),
      );
    }
    final maxMetric = sorted.fold<int>(
      1,
      (best, e) => math.max(
        best,
        _profileSortBy == 'calls' ? e.count : e.elapsedMicroseconds,
      ),
    );

    final out = StringBuffer()
      ..writeln(
        '<div class="wb-diag-toolbar">'
        '<label class="wb-inline-label" for="prof-sort">Sort by</label>'
        '<select id="prof-sort" class="wb-select">'
        '<option value="time"${_profileSortBy == 'time' ? ' selected' : ''}>Elapsed (µs)</option>'
        '<option value="calls"${_profileSortBy == 'calls' ? ' selected' : ''}>Activations</option>'
        '</select>'
        '<label class="checkbox-label wb-checkbox"><input id="prof-badges" type="checkbox"${_showProfileBadges ? ' checked' : ''}> '
        'Show hit badges in Productions</label>'
        '</div>'
        '<table class="wb-diag-table table-interactive">'
        '<thead><tr>'
        '<th>Rule / Parser</th>'
        '<th class="wb-num">Calls</th>'
        '<th class="wb-num">OK</th>'
        '<th class="wb-num">Fail</th>'
        '<th class="wb-num">Time (µs)</th>'
        '<th>Hotspot</th>'
        '</tr></thead><tbody>',
      );

    for (final entry in sorted) {
      final metric = _profileSortBy == 'calls'
          ? entry.count
          : entry.elapsedMicroseconds;
      final totalPct = (metric * 100 / maxMetric).clamp(0, 100);
      final okFrac = entry.count > 0 ? entry.successCount / entry.count : 1.0;
      final okPct = (totalPct * okFrac).toStringAsFixed(1);
      final failPct = (totalPct * (1 - okFrac)).toStringAsFixed(1);
      final nameHtml = entry.isRule
          ? '<button type="button" class="wb-rule-link" data-rule="${escapeHtml(entry.label)}">${escapeHtml(entry.label)}</button>'
          : escapeHtml(entry.label);
      out.writeln(
        '<tr${entry.isRule ? ' data-rule="${escapeHtml(entry.label)}"' : ''}>'
        '<td>$nameHtml</td>'
        '<td class="wb-num">${entry.count}</td>'
        '<td class="wb-num wb-trace-ok">${entry.successCount}</td>'
        '<td class="wb-num wb-trace-fail">${entry.failureCount}</td>'
        '<td class="wb-num">${entry.elapsedMicroseconds}</td>'
        '<td><div class="wb-bar-wrap" title="$okPct% ok / $failPct% fail">'
        '<div class="wb-bar-ok" style="width:$okPct%"></div>'
        '<div class="wb-bar-fail" style="width:$failPct%"></div>'
        '</div></td>'
        '</tr>',
      );
    }
    out.writeln('</tbody></table>');
    _pgProfile.innerHTML = out.toString().toJS;

    final sortSelect =
        _pgProfile.querySelector('#prof-sort') as HTMLSelectElement?;
    sortSelect?.onChange.listen((_) {
      _profileSortBy = sortSelect.value;
      _renderProfile(result);
    });
    final badgeToggle =
        _pgProfile.querySelector('#prof-badges') as HTMLInputElement?;
    badgeToggle?.onChange.listen((_) {
      _showProfileBadges = badgeToggle.checked;
      _dirtyRuleList = true;
      _flushLeftPane();
    });

    final ruleTargets = _pgProfile.querySelectorAll('[data-rule]');
    for (var i = 0; i < ruleTargets.length; i++) {
      final el = ruleTargets.item(i) as HTMLElement;
      final rule = el.getAttribute('data-rule');
      if (rule != null) {
        el.onClick.listen((event) {
          event.stopPropagation();
          _selectRule(rule);
        });
      }
    }
  }

  void _renderBacktrack(PlaygroundResult result, String input) {
    final totalDuplicates = result.backtrackEntries.fold<int>(
      0,
      (sum, e) => sum + e.duplicateCount,
    );
    var maxPosHits = 0;
    var hottestPos = 0;
    for (var i = 0; i < result.positionHits.length; i++) {
      if (result.positionHits[i] > maxPosHits) {
        maxPosHits = result.positionHits[i];
        hottestPos = i;
      }
    }

    final peakReparses = maxPosHits > 1 ? maxPosHits - 1 : 0;
    final out = StringBuffer()
      ..writeln(
        '<div class="wb-diag-toolbar">'
        '<span><strong>$totalDuplicates</strong> redundant activation(s) · '
        '${peakReparses > 0 ? 'Peak re-parses: <strong>$peakReparses</strong> at offset <strong>$hottestPos</strong>' : 'No redundant re-parses'}</span>'
        '</div>',
      );

    // Interactive character heatmap strip
    if (input.isNotEmpty && result.positionHits.isNotEmpty) {
      out.writeln('<div class="wb-heat-strip">');
      final denom = math.max(1, maxPosHits - 1);
      for (var i = 0; i < input.length; i++) {
        final hits = i < result.positionHits.length
            ? result.positionHits[i]
            : 0;
        final heatCls = hits <= 1 || maxPosHits <= 1
            ? ''
            : ' wb-heat-${(((hits - 1) / denom) * 4).round().clamp(0, 4) + 1}';
        final ch = switch (input[i]) {
          '\n' => '↵',
          '\r' => '␍',
          '\t' => '⇥',
          ' ' => '·',
          final c => c,
        };
        final hitDesc = hits > 1
            ? '${hits - 1} redundant re-parse(s)'
            : (hits == 1 ? 'visited once' : 'unvisited');
        out.write(
          '<button type="button" class="wb-heat-cell$heatCls" data-pos="$i" '
          'title="Offset $i (${escapeHtml(ch)}): $hitDesc">'
          '${escapeHtml(ch)}</button>',
        );
      }
      out.writeln('</div>');
    }

    if (result.backtrackEntries.isEmpty) {
      out.writeln(
        '<p class="wb-trace-ok"><strong>No redundant backtracking detected</strong> — '
        'every rule visited each input position at most once.</p>',
      );
    } else {
      out.writeln(
        '<table class="wb-diag-table table-interactive">'
        '<thead><tr>'
        '<th>Rule / Parser</th>'
        '<th class="wb-num">Calls</th>'
        '<th class="wb-num">Unique Pos</th>'
        '<th class="wb-num">Duplicates</th>'
        '<th class="wb-num">Worst @ Pos</th>'
        '</tr></thead><tbody>',
      );
      for (final entry in result.backtrackEntries) {
        final nameHtml = entry.isRule
            ? '<button type="button" class="wb-rule-link" data-rule="${escapeHtml(entry.label)}">${escapeHtml(entry.label)}</button>'
            : escapeHtml(entry.label);
        out.writeln(
          '<tr data-pos="${entry.worstPosition}"'
          '${entry.isRule ? ' data-rule="${escapeHtml(entry.label)}"' : ''}>'
          '<td>$nameHtml</td>'
          '<td class="wb-num">${entry.count}</td>'
          '<td class="wb-num">${entry.uniquePositions}</td>'
          '<td class="wb-num wb-trace-fail"><strong>${entry.duplicateCount}</strong></td>'
          '<td class="wb-num">${entry.maxHits}× @ ${entry.worstPosition}</td>'
          '</tr>',
        );
      }
      out.writeln('</tbody></table>');
    }

    _pgBacktrack.innerHTML = out.toString().toJS;

    final cells = _pgBacktrack.querySelectorAll('[data-pos]');
    for (var i = 0; i < cells.length; i++) {
      final el = cells.item(i) as HTMLElement;
      final pos = int.tryParse(el.getAttribute('data-pos') ?? '');
      final rule = el.getAttribute('data-rule');
      el.onClick.listen((_) {
        if (pos != null) {
          _highlightInputRange(pos, (pos + 1).clamp(0, input.length));
        }
        if (rule != null) {
          _selectRule(rule);
        }
      });
    }
  }

  void _renderProgress(PlaygroundResult result, int inputLength) {
    if (result.progressEntries.isEmpty) {
      _pgProgress.innerHTML =
          '<span class="wb-muted">No progress events captured.</span>'.toJS;
      return;
    }
    var backtracks = 0;
    var peak = 0;
    for (var i = 0; i < result.progressEntries.length; i++) {
      final pos = result.progressEntries[i].position;
      if (pos > peak) peak = pos;
      if (i > 0 && pos < result.progressEntries[i - 1].position) {
        backtracks++;
      }
    }
    final svg = renderProgressChartSvg(
      result.progressEntries,
      inputLength: inputLength,
    );
    _pgProgress.innerHTML =
        '<div class="wb-diag-toolbar">'
                '<span><strong>${result.progressEntries.length}</strong> activations · '
                'Peak pos: <strong>$peak/$inputLength</strong> · '
                'Backtrack drops: <strong class="${backtracks > 0 ? 'wb-trace-fail' : 'wb-trace-ok'}">$backtracks</strong></span>'
                '</div>'
                '<div class="wb-progress-chart">$svg</div>'
            .toJS;

    final dots = _pgProgress.querySelectorAll('circle[data-pos]');
    for (var i = 0; i < dots.length; i++) {
      final dot = dots.item(i) as Element;
      final pos = int.tryParse(dot.getAttribute('data-pos') ?? '');
      final rule = dot.getAttribute('data-rule');
      dot.addEventListener(
        'click',
        ((Event _) {
          if (pos != null) {
            _highlightInputRange(pos, (pos + 1).clamp(0, inputLength));
          }
          if (rule != null) {
            _selectRule(rule);
          }
        }).toJS,
      );
    }
  }

  void _wirePlaygroundResultClicks(CompiledGrammar compiled, int inputLength) {
    final ruleButtons = _pgResult.querySelectorAll('[data-rule]');
    for (var i = 0; i < ruleButtons.length; i++) {
      final btn = ruleButtons.item(i) as HTMLElement;
      final rule = btn.getAttribute('data-rule');
      if (rule != null) {
        btn.onClick.listen((_) => _selectRule(rule));
      }
    }
    final rangeButtons = _pgResult.querySelectorAll('[data-start][data-stop]');
    for (var i = 0; i < rangeButtons.length; i++) {
      final btn = rangeButtons.item(i) as HTMLElement;
      final start = int.tryParse(btn.getAttribute('data-start') ?? '');
      final stop = int.tryParse(btn.getAttribute('data-stop') ?? '');
      if (start != null && stop != null) {
        btn.onClick.listen((_) => _highlightInputRange(start, stop));
      }
    }
    final posButtons = _pgResult.querySelectorAll('[data-pos]');
    for (var i = 0; i < posButtons.length; i++) {
      final btn = posButtons.item(i) as HTMLElement;
      final pos = int.tryParse(btn.getAttribute('data-pos') ?? '');
      if (pos != null) {
        btn.onClick.listen(
          (_) => _highlightInputRange(pos, (pos + 1).clamp(0, inputLength)),
        );
      }
    }
    final tabButtons = _pgResult.querySelectorAll('[data-open-tab]');
    for (var i = 0; i < tabButtons.length; i++) {
      final btn = tabButtons.item(i) as HTMLElement;
      final tab = btn.getAttribute('data-open-tab');
      if (tab != null) {
        btn.onClick.listen((_) {
          _activateInspectorTab(tab);
          if (tab == 'linter') {
            for (final issue in compiled.lintIssues) {
              if (issue.type == LinterType.error) {
                final owner = compiled.owningRuleOf(issue.parser);
                if (owner != null) {
                  _selectRule(owner);
                }
                break;
              }
            }
          }
        });
      }
    }
    final subtabButtons = _pgResult.querySelectorAll('[data-open-subtab]');
    for (var i = 0; i < subtabButtons.length; i++) {
      final btn = subtabButtons.item(i) as HTMLElement;
      final subtab = btn.getAttribute('data-open-subtab');
      if (subtab != null) {
        btn.onClick.listen((_) => _activatePlaygroundTab(subtab));
      }
    }
  }

  void _wireTraceRowClicks(int inputLength) {
    final rows = _pgTrace.querySelectorAll('.wb-trace-row');
    for (var i = 0; i < rows.length; i++) {
      final row = rows.item(i) as HTMLElement;
      row.onClick.listen((_) {
        for (var j = 0; j < rows.length; j++) {
          final other = rows.item(j) as HTMLElement;
          other.classList.toggle('active', other == row);
        }
        final start = int.tryParse(row.getAttribute('data-start') ?? '');
        final stop = int.tryParse(row.getAttribute('data-stop') ?? '');
        final succeeded = row.getAttribute('data-ok') == '1';
        if (start != null && stop != null) {
          final end = stop == start && !succeeded
              ? (start + 1).clamp(0, inputLength)
              : stop;
          _highlightInputRange(start, end);
        }
        final rule = row.getAttribute('data-rule');
        if (rule != null) {
          _selectRule(rule);
        }
      });
    }
  }

  void _wireDiagnoseClicks(int inputLength) {
    final posNodes = _pgDiagnose.querySelectorAll('[data-pos]');
    for (var i = 0; i < posNodes.length; i++) {
      final node = posNodes.item(i) as HTMLElement;
      if (node.classList.contains('wb-rule-link')) continue;
      final pos = int.tryParse(node.getAttribute('data-pos') ?? '');
      if (pos != null) {
        node.onClick.listen(
          (_) => _highlightInputRange(pos, (pos + 1).clamp(0, inputLength)),
        );
      }
    }
    final ruleButtons = _pgDiagnose.querySelectorAll(
      '.wb-rule-link[data-rule]',
    );
    for (var i = 0; i < ruleButtons.length; i++) {
      final btn = ruleButtons.item(i) as HTMLElement;
      final rule = btn.getAttribute('data-rule');
      final pos = int.tryParse(btn.getAttribute('data-pos') ?? '');
      if (rule != null) {
        btn.onClick.listen((event) {
          event.stopPropagation();
          if (pos != null) {
            _highlightInputRange(pos, (pos + 1).clamp(0, inputLength));
          }
          _selectRule(rule);
        });
      }
    }
  }

  void _refreshExportModal() {
    final model = _model;
    final dg = _depGraph;
    if (model == null || dg == null) return;
    _exportDownloadBtn.hidden = (_exportKind == 'share').toJS;
    final isCodeExport =
        _exportKind == 'dart' ||
        _exportKind == 'java' ||
        _exportKind == 'kotlin' ||
        _exportKind == 'peg';
    _exportOptionsBar.hidden = (!isCodeExport).toJS;
    final useOptimized = isCodeExport && _exportOptimized.checked;
    final includeActions = _exportIncludeActions.checked;

    if (_exportKind == 'share') {
      _exportTextarea.value = _buildUncompressedShareUrl();
      unawaited(_updateCompressedShareUrl());
      return;
    }

    final targetModel = useOptimized
        ? (_ensureOptimization()?.optimizedModel ?? model)
        : model;

    _exportTextarea.value = switch (_exportKind) {
      'dart' => exportDartGrammar(targetModel, includeActions: includeActions),
      'java' => exportJavaGrammar(targetModel, includeActions: includeActions),
      'kotlin' => exportKotlinGrammar(
        targetModel,
        includeActions: includeActions,
      ),
      'peg' => printPeg(targetModel, includeActions: includeActions),
      'json' => encodeGrammarJson(model),
      'svg' => _currentRailroadSvg(),
      'dot' => exportDependencyDot(dg),
      'mermaid' => exportDependencyMermaid(dg),
      _ => '',
    };
  }

  String _sharePayloadJson() => jsonEncode({
    'n': _currentGrammarName,
    'g': _grammarEditor.value,
    'i': _pgInput.value,
  });

  String _buildUncompressedShareUrl() {
    final encoded = base64Url.encode(utf8.encode(_sharePayloadJson()));
    final base = window.location.href.split('#').first;
    final url = '$base#g=$encoded';
    window.history.replaceState(null, '', '#g=$encoded');
    return url;
  }

  Future<void> _updateCompressedShareUrl() async {
    final payloadBytes = Uint8List.fromList(utf8.encode(_sharePayloadJson()));
    final uncompressed = base64Url.encode(payloadBytes);
    try {
      final compressed = await _compressDeflateRaw(payloadBytes);
      final encoded = base64Url.encode(compressed);
      if (encoded.length < uncompressed.length) {
        final base = window.location.href.split('#').first;
        final hash = '#gz=$encoded';
        window.history.replaceState(null, '', hash);
        if (_exportKind == 'share') {
          _exportTextarea.value = '$base$hash';
        }
      }
    } catch (_) {
      // Keep uncompressed #g= fallback when CompressionStream is unavailable.
    }
  }

  Future<Uint8List> _compressDeflateRaw(Uint8List data) async {
    final blob = Blob([data.toJS].toJS);
    final cs = CompressionStream('deflate-raw');
    final stream = blob.stream().pipeThrough(
      ReadableWritablePair(readable: cs.readable, writable: cs.writable),
    );
    final buffer = await Response(stream).arrayBuffer().toDart;
    return buffer.toDart.asUint8List();
  }

  Future<Uint8List> _decompressDeflateRaw(Uint8List data) async {
    final blob = Blob([data.toJS].toJS);
    final ds = DecompressionStream('deflate-raw');
    final stream = blob.stream().pipeThrough(
      ReadableWritablePair(readable: ds.readable, writable: ds.writable),
    );
    final buffer = await Response(stream).arrayBuffer().toDart;
    return buffer.toDart.asUint8List();
  }

  Future<bool> _tryLoadFromHash() async {
    final hash = window.location.hash;
    if (!hash.startsWith('#g=') && !hash.startsWith('#gz=')) return false;
    try {
      final String raw;
      if (hash.startsWith('#gz=')) {
        final compressed = Uint8List.fromList(
          base64Url.decode(base64Url.normalize(hash.substring(4))),
        );
        final decompressed = await _decompressDeflateRaw(compressed);
        raw = utf8.decode(decompressed);
      } else {
        raw = utf8.decode(
          base64Url.decode(base64Url.normalize(hash.substring(3))),
        );
      }
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, Object?>) {
        final g = decoded['g'];
        final i = decoded['i'];
        final n = decoded['n'];
        if (g is String && g.trim().isNotEmpty) {
          _setGrammarIdentity(null);
          if (n is String && n.trim().isNotEmpty) {
            _currentGrammarName = n.trim();
          }
          _grammarEditor.value = g;
          _pgInput.value = i is String ? i : '';
          _compileFromEditor(name: _currentGrammarName);
          return true;
        }
      }
    } catch (_) {
      // Ignore malformed URL hash and fall back to default preset.
    }
    return false;
  }

  void _copyText(String text, String toastMessage) {
    window.navigator.clipboard.writeText(text);
    _showToast(toastMessage);
  }

  void _downloadText(String filename, String content, String mimeType) {
    final blob = Blob([content.toJS].toJS, BlobPropertyBag(type: mimeType));
    final url = URL.createObjectURL(blob);
    final anchor = document.createElement('a') as HTMLAnchorElement;
    anchor.href = url;
    anchor.download = filename;
    anchor.click();
    URL.revokeObjectURL(url);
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
