import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';
import 'package:petitparser_examples/src/workbench/compiler.dart';
import 'package:petitparser_examples/src/workbench/dependency_graph.dart';
import 'package:petitparser_examples/src/workbench/diagnostics.dart';
import 'package:petitparser_examples/src/workbench/escaping.dart';
import 'package:petitparser_examples/src/workbench/generator.dart';
import 'package:petitparser_examples/src/workbench/model.dart';
import 'package:petitparser_examples/src/workbench/optimizer.dart';
import 'package:petitparser_examples/src/workbench/peg/peg_grammar.dart';
import 'package:petitparser_examples/src/workbench/peg/peg_highlighter.dart';
import 'package:petitparser_examples/src/workbench/peg/peg_lexer.dart';
import 'package:petitparser_examples/src/workbench/peg/peg_navigation.dart';
import 'package:petitparser_examples/src/workbench/peg/peg_printer.dart';
import 'package:petitparser_examples/src/workbench/railroad.dart';
import 'package:petitparser_examples/src/workbench/refactorings.dart';
import 'package:web/web.dart';

import 'formats.dart';
import 'playground_views.dart';
import 'presets.dart';
import 'storage.dart';

const _maxUndoEntries = 200;

final class _UndoSnapshot {
  const new({
    required this.grammar,
    required this.input,
    required this.grammarName,
    required this.savedName,
    required this.selectedRule,
    required this.selectionStart,
    required this.selectionEnd,
  });

  final String grammar;
  final String input;
  final String grammarName;
  final String? savedName;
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

bool _supportsAnchorPositioning() {
  try {
    return _cssSupports('position-area: block-end');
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
  final _railroadOutput =
      document.getElementById('railroad-output') as HTMLElement;

  final _dgLayout = document.getElementById('dg-layout') as HTMLSelectElement;
  final _dgCopyDotBtn =
      document.getElementById('dg-copy-dot-btn') as HTMLButtonElement;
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
  final _pgStats = document.getElementById('pg-stats') as HTMLElement;
  final _pgInputHighlight =
      document.getElementById('pg-input-highlight') as HTMLElement;
  final _pgInput = document.getElementById('pg-input') as HTMLTextAreaElement;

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
  final _exportTextarea =
      document.getElementById('export-textarea') as HTMLTextAreaElement;
  final _exportCopyBtn =
      document.getElementById('export-copy-btn') as HTMLButtonElement;
  final _exportDownloadBtn =
      document.getElementById('export-download-btn') as HTMLButtonElement;

  late final PlaygroundViews _playgroundViews;

  GrammarModel? _model;
  CompiledGrammar? _compiled;
  DependencyGraphModel? _depGraph;
  OptimizationResult? _optimization;
  PlaygroundResult? _lastPlayground;
  List<GeneratedExample> _lastExamples = const [];
  String _lastExamplesRule = '';
  List<String>? _importedFileContents;
  String? _selectedRule;
  String? _lastRulePropsName;
  String _activePropsTab = 'deps';
  String _currentGrammarName = 'Arithmetic';
  String? _savedName;
  String _exportKind = 'dart';
  int _exportRequestToken = 0;

  // Cached rule definitions for O(log N) cursor-to-rule lookups.
  String? _cachedDefsSource;
  List<PegRuleDefinition> _cachedRuleDefs = const [];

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
      selectedRuleGetter: () => _selectedRule,
    );
    _playgroundViews.wireDelegatedEvents();

    _restoreLayout();
    _applyLayout();
    _renderExamplesMenu();
    _wireMenus();
    _wireTabs();
    _wirePaneControls();
    _wireDialogLightDismiss();
    _wireDelegatedContainers();
    _wireEvents();
    _renderSavedList();
    if (!await _tryLoadFromHash() && !_tryRestoreLastSaved()) {
      await _loadExample(defaultExampleId);
    }
    _resetHistory();
  }

  bool _isPopoverOpen(HTMLElement popover) {
    try {
      return popover.matches(':popover-open');
    } on Object {
      return false;
    }
  }

  void _hidePopoverSafe(HTMLElement popover) {
    if (!_isPopoverOpen(popover)) return;
    try {
      popover.hidePopover();
    } on Object {
      // Ignore if already closed.
    }
  }

  void _showPopoverSafe(
    HTMLButtonElement trigger,
    HTMLElement popover, {
    required bool isSubmenu,
  }) {
    try {
      if (!_isPopoverOpen(popover)) {
        popover.showPopover();
      }
      if (!_supportsAnchorPositioning()) {
        _positionPopoverFallback(trigger, popover, isSubmenu: isSubmenu);
      }
    } on Object {
      // Ignore unsupported popover state transitions.
    }
  }

  void _positionPopoverFallback(
    HTMLButtonElement trigger,
    HTMLElement popover, {
    required bool isSubmenu,
  }) {
    final trigRect = trigger.getBoundingClientRect();
    final popRect = popover.getBoundingClientRect();
    final vw = window.innerWidth.toDouble();
    final vh = window.innerHeight.toDouble();
    const pad = 8.0;

    double left;
    double top;
    if (isSubmenu) {
      left = trigRect.right + 4;
      top = trigRect.top - 4;
      if (left + popRect.width > vw - pad) {
        final leftAlt = trigRect.left - popRect.width - 4;
        if (leftAlt >= pad) {
          left = leftAlt;
        } else {
          left = math.min(trigRect.left + 16, vw - popRect.width - pad);
          top = trigRect.bottom + 2;
        }
      }
      if (top + popRect.height > vh - pad) {
        top = math.max(pad, vh - popRect.height - pad);
      }
    } else {
      left = trigRect.left;
      top = trigRect.bottom + 4;
      if (left + popRect.width > vw - pad) {
        left = math.max(pad, vw - popRect.width - pad);
      }
      if (top + popRect.height > vh - pad) {
        top = math.max(pad, trigRect.top - popRect.height - 4);
      }
    }
    popover.style.left = '${math.max(pad, left)}px';
    popover.style.top = '${math.max(pad, top)}px';
  }

  void _closeMenus() {
    _submenuTimer?.cancel();
    _hidePopoverSafe(_menuOpenPanel);
    _hidePopoverSafe(_menuExamplesPanel);
    _hidePopoverSafe(_menuFilePanel);
    _hidePopoverSafe(_menuEditPanel);
  }

  void _renderExamplesMenu() {
    final html = StringBuffer();
    for (final category in ExampleCategory.values) {
      final items = workbenchExamples
          .where((e) => e.category == category)
          .toList();
      if (items.isEmpty) continue;
      if (html.isNotEmpty) {
        html.writeln('<hr class="wb-menu-divider" aria-hidden="true">');
      }
      html.writeln(
        '<div class="wb-menu-section">${escapeHtmlText(category.label)}</div>',
      );
      for (final ex in items) {
        html.writeln(
          '<button type="button" class="wb-menu-item" role="menuitem" '
          'data-example="${escapeHtmlAttr(ex.id)}">'
          '<span>${escapeHtmlText(ex.title)}</span>'
          '<span class="wb-menu-meta">${ex.ruleCount}</span>'
          '</button>',
        );
      }
    }
    _examplesMenuList.innerHTML = html.toString().toJS;
  }

  List<HTMLButtonElement> _menuItemsIn(HTMLElement popover) {
    final list = popover.querySelector('.wb-menu-list');
    if (list == null) return const [];
    final result = <HTMLButtonElement>[];
    final buttons = list.querySelectorAll('button.wb-menu-item');
    for (var i = 0; i < buttons.length; i++) {
      final btn = buttons.item(i) as HTMLButtonElement;
      if (btn.closest('.wb-menu-popover') != popover) continue;
      if (!btn.disabled) result.add(btn);
    }
    return result;
  }

  void _focusFirstMenuItem(HTMLElement popover) {
    final items = _menuItemsIn(popover);
    if (items.isNotEmpty) items.first.focus();
  }

  void _wireMenuKeyboard(
    HTMLElement popover,
    HTMLButtonElement trigger, {
    required bool isSubmenu,
    void Function()? beforeOpen,
  }) {
    popover.addEventListener(
      'beforetoggle',
      ((Event raw) {
        final e = raw as ToggleEvent;
        if (e.newState == 'open') {
          if (!isSubmenu) _submenuTimer?.cancel();
          beforeOpen?.call();
        }
      }).toJS,
    );

    popover.addEventListener(
      'toggle',
      ((Event _) {
        final open = _isPopoverOpen(popover);
        trigger.setAttribute('aria-expanded', open ? 'true' : 'false');
        if (open) {
          if (!_supportsAnchorPositioning()) {
            _positionPopoverFallback(trigger, popover, isSubmenu: isSubmenu);
          }
        } else {
          _submenuTimer?.cancel();
        }
      }).toJS,
    );

    popover.addEventListener(
      'keydown',
      ((Event raw) {
        final e = raw as KeyboardEvent;
        final items = _menuItemsIn(popover);
        if (items.isEmpty) return;
        final active = document.activeElement;
        final idx = items.indexWhere((b) => b == active);

        if (e.key == 'ArrowDown') {
          e.preventDefault();
          e.stopPropagation();
          items[(idx + 1) % items.length].focus();
        } else if (e.key == 'ArrowUp') {
          e.preventDefault();
          e.stopPropagation();
          items[idx <= 0 ? items.length - 1 : idx - 1].focus();
        } else if (e.key == 'Home') {
          e.preventDefault();
          e.stopPropagation();
          items.first.focus();
        } else if (e.key == 'End') {
          e.preventDefault();
          e.stopPropagation();
          items.last.focus();
        } else if (e.key == 'ArrowRight' &&
            active != null &&
            active.isA<HTMLButtonElement>() &&
            active.hasAttribute('data-submenu')) {
          e.preventDefault();
          e.stopPropagation();
          final triggerBtn = active as HTMLButtonElement;
          final subId = triggerBtn.getAttribute('data-submenu');
          final sub = subId == null
              ? null
              : document.getElementById(subId) as HTMLElement?;
          if (sub != null) {
            if (sub == _menuOpenPanel) _renderSavedList();
            _showPopoverSafe(triggerBtn, sub, isSubmenu: true);
            _focusFirstMenuItem(sub);
          }
        } else if (isSubmenu && (e.key == 'ArrowLeft' || e.key == 'Escape')) {
          e.preventDefault();
          e.stopPropagation();
          _hidePopoverSafe(popover);
          trigger.focus();
        } else if (!isSubmenu && e.key == 'Escape') {
          e.preventDefault();
          e.stopPropagation();
          _hidePopoverSafe(popover);
          trigger.focus();
        }
      }).toJS,
    );
  }

  void _wireMenus() {
    _wireMenuKeyboard(
      _menuFilePanel,
      _menuFileBtn,
      isSubmenu: false,
      beforeOpen: _renderSavedList,
    );
    _wireMenuKeyboard(
      _menuEditPanel,
      _menuEditBtn,
      isSubmenu: false,
      beforeOpen: _updateUndoRedoButtons,
    );
    _wireMenuKeyboard(
      _menuOpenPanel,
      _menuOpenBtn,
      isSubmenu: true,
      beforeOpen: _renderSavedList,
    );
    _wireMenuKeyboard(_menuExamplesPanel, _menuExamplesBtn, isSubmenu: true);

    void openRootMenuAndFocusFirst(
      HTMLButtonElement btn,
      HTMLElement panel,
      void Function()? beforeOpen,
    ) {
      if (!_isPopoverOpen(panel)) {
        _closeMenus();
        beforeOpen?.call();
        _showPopoverSafe(btn, panel, isSubmenu: false);
      }
      _focusFirstMenuItem(panel);
    }

    _menuFileBtn.addEventListener(
      'keydown',
      ((Event raw) {
        final e = raw as KeyboardEvent;
        if (e.key == 'ArrowDown') {
          e.preventDefault();
          openRootMenuAndFocusFirst(
            _menuFileBtn,
            _menuFilePanel,
            _renderSavedList,
          );
        }
      }).toJS,
    );

    _menuEditBtn.addEventListener(
      'keydown',
      ((Event raw) {
        final e = raw as KeyboardEvent;
        if (e.key == 'ArrowDown') {
          e.preventDefault();
          openRootMenuAndFocusFirst(
            _menuEditBtn,
            _menuEditPanel,
            _updateUndoRedoButtons,
          );
        }
      }).toJS,
    );

    HTMLElement? hoverOpenedSubmenu;
    var hoverOpenedAtMs = 0;

    void openSubmenu(
      HTMLButtonElement trigger,
      HTMLElement panel, {
      bool focusFirst = false,
      bool fromHover = false,
    }) {
      _submenuTimer?.cancel();
      if (panel == _menuOpenPanel) {
        _hidePopoverSafe(_menuExamplesPanel);
        _renderSavedList();
      } else {
        _hidePopoverSafe(_menuOpenPanel);
      }
      if (fromHover) {
        hoverOpenedSubmenu = panel;
        hoverOpenedAtMs = DateTime.now().millisecondsSinceEpoch;
      } else if (hoverOpenedSubmenu == panel) {
        hoverOpenedSubmenu = null;
      }
      _showPopoverSafe(trigger, panel, isSubmenu: true);
      if (focusFirst) _focusFirstMenuItem(panel);
    }

    // Track submenu open state on pointerdown BEFORE native popover="auto"
    // light-dismiss closes it on pointerup, so clicking an open submenu
    // trigger cleanly toggles it closed instead of immediately reopening it.
    void wireSubmenuTrigger(HTMLButtonElement trigger, HTMLElement panel) {
      var wasOpenOnPointerDown = false;
      trigger.addEventListener(
        'pointerdown',
        ((Event _) {
          wasOpenOnPointerDown = _isPopoverOpen(panel);
        }).toJS,
      );
      trigger.onClick.listen((event) {
        event.stopPropagation();
        final isKeyboardClick = event.detail == 0;
        final wasOpen = isKeyboardClick
            ? _isPopoverOpen(panel)
            : wasOpenOnPointerDown;
        wasOpenOnPointerDown = false;
        final recentlyOpenedByHover =
            !isKeyboardClick &&
            hoverOpenedSubmenu == panel &&
            DateTime.now().millisecondsSinceEpoch - hoverOpenedAtMs < 350;
        if (wasOpen && !recentlyOpenedByHover) {
          _hidePopoverSafe(panel);
        } else {
          openSubmenu(trigger, panel, focusFirst: isKeyboardClick);
        }
      });
    }

    wireSubmenuTrigger(_menuOpenBtn, _menuOpenPanel);
    wireSubmenuTrigger(_menuExamplesBtn, _menuExamplesPanel);

    // Hover preview for submenus on fine-pointer devices.
    final canHover = window.matchMedia('(hover: hover)');
    void wireSubmenuHover(HTMLButtonElement trigger, HTMLElement panel) {
      trigger.addEventListener(
        'pointerenter',
        ((Event raw) {
          if (!canHover.matches) return;
          final pe = raw as PointerEvent;
          if (pe.pointerType != 'mouse') return;
          _submenuTimer?.cancel();
          _submenuTimer = Timer(const Duration(milliseconds: 90), () {
            if (_isPopoverOpen(_menuFilePanel)) {
              openSubmenu(trigger, panel, fromHover: true);
            }
          });
        }).toJS,
      );
      panel.addEventListener(
        'pointerenter',
        ((Event _) => _submenuTimer?.cancel()).toJS,
      );
    }

    wireSubmenuHover(_menuOpenBtn, _menuOpenPanel);
    wireSubmenuHover(_menuExamplesBtn, _menuExamplesPanel);

    for (final plainItem in [_menuNewBtn, _menuImportBtn, _menuExportBtn]) {
      plainItem.addEventListener(
        'pointerenter',
        ((Event raw) {
          if (!canHover.matches) return;
          final pe = raw as PointerEvent;
          if (pe.pointerType != 'mouse') return;
          _submenuTimer?.cancel();
          _submenuTimer = Timer(const Duration(milliseconds: 140), () {
            _hidePopoverSafe(_menuOpenPanel);
            _hidePopoverSafe(_menuExamplesPanel);
          });
        }).toJS,
      );
    }

    _menuNewBtn.onClick.listen((_) {
      _closeMenus();
      _exampleLoadToken++;
      _pushHistoryBeforeEdit();
      _setGrammarIdentity(null);
      _grammarEditor.value = newStarterGrammar;
      _pgInput.value = '42';
      _compileFromEditor(name: _currentGrammarName);
      _pushHistorySnapshot();
      _grammarNameInput.focus();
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

    // Delegated clicks for saved grammars inside File → Open submenu.
    _menuOpenPanel.onClick.listen((event) {
      final target = event.target as Element?;
      if (target == null) return;

      final delBtn = target.closest('[data-saved-del]');
      if (delBtn != null) {
        event.stopPropagation();
        final name = delBtn.getAttribute('data-saved-del');
        if (name == null) return;
        final current = readSavedEntries();
        current.remove(name);
        writeSavedEntries(current);
        if (_savedName == name) {
          writeActiveSavedName(null);
          _setGrammarIdentity(null);
        }
        final hadFocus = document.activeElement == delBtn;
        _renderSavedList();
        if (hadFocus) {
          final remaining = _menuItemsIn(_menuOpenPanel);
          if (remaining.isNotEmpty) {
            remaining.first.focus();
          } else {
            _menuOpenBtn.focus();
          }
        }
        _showToast('Deleted "$name"');
        return;
      }

      final openBtn = target.closest('[data-saved-open]');
      if (openBtn != null) {
        final name = openBtn.getAttribute('data-saved-open');
        if (name == null) return;
        final entry = readSavedEntries()[name];
        if (entry == null) return;
        _closeMenus();
        _exampleLoadToken++;
        _pushHistoryBeforeEdit();
        writeActiveSavedName(name);
        _setGrammarIdentity(name);
        _grammarEditor.value = entry.grammar;
        _pgInput.value = entry.input;
        _compileFromEditor(name: name);
        _pushHistorySnapshot();
        _showToast('Opened "$name"');
      }
    });

    // Delegated clicks for curated JSON examples inside File → Examples submenu.
    _menuExamplesPanel.onClick.listen((event) {
      final target = event.target as Element?;
      final btn = target?.closest('[data-example]');
      if (btn == null) return;
      final id = btn.getAttribute('data-example');
      if (id == null || id.isEmpty) return;
      _closeMenus();
      _pushHistoryBeforeEdit();
      unawaited(_loadExampleAndPushHistory(id));
    });

    _menuImportBtn.onClick.listen((_) {
      _closeMenus();
      _importError.hidden = true.toJS;
      _importTextarea.value = '';
      _importFile.value = '';
      _importedFileContents = null;
      _importFileName.textContent = 'No file chosen';
      _importDialog.showModal();
    });

    _menuExportBtn.onClick.listen((_) {
      _closeMenus();
      unawaited(_refreshExportModal());
      _exportDialog.showModal();
    });

    document.addEventListener(
      'keydown',
      ((Event event) {
        final keyEvent = event as KeyboardEvent;
        if (keyEvent.key == 'Escape' && _mobileDrawer != null) {
          _closeMobileDrawer();
        }
      }).toJS,
    );
  }

  Future<void> _loadExampleAndPushHistory(String id) async {
    if (await _loadExample(id)) {
      _pushHistorySnapshot();
    }
  }

  bool _isMobileViewport() => window.matchMedia('(max-width: 900px)').matches;

  bool _isLeftPaneVisible() =>
      _isMobileViewport() ? _mobileDrawer == 'left' : _leftVisible;

  bool _isRightPaneVisible() =>
      _isMobileViewport() ? _mobileDrawer == 'right' : _rightVisible;

  bool _isBottomPaneVisible() =>
      _isMobileViewport() ? _mobileDrawer == 'bottom' : _bottomVisible;

  void _restoreLayout() {
    final prefs = readLayoutPreferences();
    if (prefs == null) return;
    _leftVisible = prefs.leftVisible;
    _rightVisible = prefs.rightVisible;
    _bottomVisible = prefs.bottomVisible;
    _leftWidthPx = prefs.leftWidthPx;
    _rightWidthPx = prefs.rightWidthPx;
    _bottomHeightPx = prefs.bottomHeightPx;
    _pgInputHeightPx = prefs.playgroundInputHeightPx;
  }

  void _saveLayout() {
    writeLayoutPreferences(
      LayoutPreferences(
        leftVisible: _leftVisible,
        rightVisible: _rightVisible,
        bottomVisible: _bottomVisible,
        leftWidthPx: _leftWidthPx,
        rightWidthPx: _rightWidthPx,
        bottomHeightPx: _bottomHeightPx,
        playgroundInputHeightPx: _pgInputHeightPx,
      ),
    );
  }

  double _maxBottomHeight() => math.max(140.0, window.innerHeight * 0.55);

  double _maxPlaygroundInputHeight() {
    final panelH = _playgroundPanel.getBoundingClientRect().height;
    if (panelH > 0) {
      final controls =
          _playgroundPanel.querySelector('.wb-panel-controls') as HTMLElement?;
      final controlsH = controls?.getBoundingClientRect().height ?? 36.0;
      final resizerH = _resizerPlayground.getBoundingClientRect().height;
      final splitH = math.max(0.0, panelH - controlsH - resizerH);
      // Keep enough height for the Playground subtab bar and output area.
      final minLowerH = math.min(120.0, splitH * 0.55);
      return math.max(36.0, splitH - minLowerH);
    }
    return math.max(140.0, window.innerHeight * 0.45);
  }

  void _applyPlaygroundInputHeight() {
    final maxH = _maxPlaygroundInputHeight();
    final minH = math.min(64.0, maxH);
    final clamped = _pgInputHeightPx.clamp(minH, maxH);
    _pgInputWrap.style.setProperty('--wb-pg-input-height', '${clamped}px');
  }

  void _applyLayout() {
    final mobile = _isMobileViewport();
    final maxRight = math.max(320.0, window.innerWidth - 320.0);
    final clampedLeft = _leftWidthPx.clamp(160.0, 480.0);
    final clampedRight = _rightWidthPx.clamp(280.0, maxRight);
    final clampedBottom = _bottomHeightPx.clamp(96.0, _maxBottomHeight());
    _workspace.style.setProperty('--wb-left-width', '${clampedLeft}px');
    _workspace.style.setProperty('--wb-right-width', '${clampedRight}px');
    _app.style.setProperty('--wb-bottom-height', '${clampedBottom}px');
    _applyPlaygroundInputHeight();

    if (mobile) {
      _workspace.classList.remove('wb-left-hidden');
      _workspace.classList.remove('wb-right-hidden');
      _app.classList.remove('wb-bottom-hidden');
      final leftOpen = _mobileDrawer == 'left';
      final rightOpen = _mobileDrawer == 'right';
      final bottomOpen = _mobileDrawer == 'bottom';
      _sidebar.classList.toggle('wb-drawer-open', leftOpen);
      _inspector.classList.toggle('wb-drawer-open', rightOpen);
      _propertiesPane.classList.toggle('wb-drawer-open', bottomOpen);
      _drawerBackdrop.hidden = (!leftOpen && !rightOpen && !bottomOpen).toJS;
      _toggleLeftBtn.setAttribute('aria-pressed', leftOpen ? 'true' : 'false');
      _toggleBottomBtn.setAttribute(
        'aria-pressed',
        bottomOpen ? 'true' : 'false',
      );
      _toggleRightBtn.setAttribute(
        'aria-pressed',
        rightOpen ? 'true' : 'false',
      );
    } else {
      _mobileDrawer = null;
      _sidebar.classList.remove('wb-drawer-open');
      _inspector.classList.remove('wb-drawer-open');
      _propertiesPane.classList.remove('wb-drawer-open');
      _drawerBackdrop.hidden = true.toJS;
      _workspace.classList.toggle('wb-left-hidden', !_leftVisible);
      _workspace.classList.toggle('wb-right-hidden', !_rightVisible);
      _app.classList.toggle('wb-bottom-hidden', !_bottomVisible);
      _toggleLeftBtn.setAttribute(
        'aria-pressed',
        _leftVisible ? 'true' : 'false',
      );
      _toggleBottomBtn.setAttribute(
        'aria-pressed',
        _bottomVisible ? 'true' : 'false',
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
      _saveLayout();
    }
    _applyLayout();
    if (_isLeftPaneVisible()) _flushLeftPane();
  }

  void _toggleBottomPane() {
    if (_isMobileViewport()) {
      _mobileDrawer = _mobileDrawer == 'bottom' ? null : 'bottom';
    } else {
      _bottomVisible = !_bottomVisible;
      _saveLayout();
    }
    _applyLayout();
    if (_isBottomPaneVisible()) _flushRuleProperties();
  }

  void _toggleRightPane() {
    if (_isMobileViewport()) {
      _mobileDrawer = _mobileDrawer == 'right' ? null : 'right';
    } else {
      _rightVisible = !_rightVisible;
      _saveLayout();
    }
    _applyLayout();
    if (_isRightPaneVisible()) _flushActiveInspectorTab();
  }

  void _wirePaneControls() {
    _toggleLeftBtn.onClick.listen((_) => _toggleLeftPane());
    _toggleBottomBtn.onClick.listen((_) => _toggleBottomPane());
    _toggleRightBtn.onClick.listen((_) => _toggleRightPane());
    _closeLeftBtn.onClick.listen((_) {
      if (_isMobileViewport()) {
        _closeMobileDrawer();
      } else {
        _leftVisible = false;
        _saveLayout();
        _applyLayout();
      }
    });
    _closeBottomBtn.onClick.listen((_) {
      if (_isMobileViewport()) {
        _closeMobileDrawer();
      } else {
        _bottomVisible = false;
        _saveLayout();
        _applyLayout();
      }
    });
    _closeRightBtn.onClick.listen((_) {
      if (_isMobileViewport()) {
        _closeMobileDrawer();
      } else {
        _rightVisible = false;
        _saveLayout();
        _applyLayout();
      }
    });
    _drawerBackdrop.onClick.listen((_) => _closeMobileDrawer());

    window.addEventListener(
      'resize',
      ((Event _) {
        _applyLayout();
        if (_isLeftPaneVisible()) _flushLeftPane();
        if (_isBottomPaneVisible()) _flushRuleProperties();
        if (_isRightPaneVisible()) _flushActiveInspectorTab();
      }).toJS,
    );

    _wireResizer(_resizerLeft, isLeft: true);
    _wireResizer(_resizerRight, isLeft: false);
    _wireVerticalResizer(
      _resizerBottom,
      measureHeight: () => _propertiesPane.getBoundingClientRect().height,
      onDelta: (startHeight, dy) {
        _bottomHeightPx = (startHeight - dy).clamp(96.0, _maxBottomHeight());
        _applyLayout();
      },
      onKeyStep: (step) {
        _bottomHeightPx = (_bottomHeightPx + step).clamp(
          96.0,
          _maxBottomHeight(),
        );
        _applyLayout();
        _saveLayout();
      },
    );
    _wireVerticalResizer(
      _resizerPlayground,
      measureHeight: () => _pgInputWrap.getBoundingClientRect().height,
      onDelta: (startHeight, dy) {
        final maxH = _maxPlaygroundInputHeight();
        final minH = math.min(64.0, maxH);
        _pgInputHeightPx = (startHeight + dy).clamp(minH, maxH);
        _applyPlaygroundInputHeight();
      },
      onKeyStep: (step) {
        // ArrowUp shrinks input (negative), ArrowDown grows input (positive).
        final maxH = _maxPlaygroundInputHeight();
        final minH = math.min(64.0, maxH);
        _pgInputHeightPx = (_pgInputHeightPx - step).clamp(minH, maxH);
        _applyPlaygroundInputHeight();
        _saveLayout();
      },
    );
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
        } on Object {
          // Ignore unsupported pointer capture.
        }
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
      } on Object {
        // Ignore release errors.
      }
      pointerId = -1;
      _saveLayout();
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
          _saveLayout();
        } else if (event.key == 'ArrowRight') {
          event.preventDefault();
          if (isLeft) {
            _leftWidthPx = (_leftWidthPx + step).clamp(160.0, 480.0);
          } else {
            final maxRight = math.max(320.0, window.innerWidth - 320.0);
            _rightWidthPx = (_rightWidthPx - step).clamp(280.0, maxRight);
          }
          _applyLayout();
          _saveLayout();
        }
      }).toJS,
    );
  }

  void _wireVerticalResizer(
    HTMLElement handle, {
    required double Function() measureHeight,
    required void Function(double startHeight, double dy) onDelta,
    required void Function(double step) onKeyStep,
  }) {
    var dragging = false;
    var pointerId = -1;
    var startY = 0.0;
    var startHeight = 0.0;

    handle.addEventListener(
      'pointerdown',
      ((Event raw) {
        final event = raw as PointerEvent;
        if (event.button != 0) return;
        event.preventDefault();
        dragging = true;
        pointerId = event.pointerId;
        startY = event.clientYDouble;
        startHeight = measureHeight();
        handle.classList.add('wb-resizing');
        try {
          handle.setPointerCapture(pointerId);
        } on Object {
          // Ignore unsupported pointer capture.
        }
      }).toJS,
    );

    handle.addEventListener(
      'pointermove',
      ((Event raw) {
        if (!dragging) return;
        final event = raw as PointerEvent;
        onDelta(startHeight, event.clientYDouble - startY);
      }).toJS,
    );

    void finishDrag(Event _) {
      if (!dragging) return;
      dragging = false;
      handle.classList.remove('wb-resizing');
      try {
        if (pointerId >= 0) handle.releasePointerCapture(pointerId);
      } on Object {
        // Ignore release errors.
      }
      pointerId = -1;
      _saveLayout();
    }

    handle.addEventListener('pointerup', finishDrag.toJS);
    handle.addEventListener('pointercancel', finishDrag.toJS);

    handle.addEventListener(
      'keydown',
      ((Event raw) {
        final event = raw as KeyboardEvent;
        final step = event.shiftKey ? 40.0 : 16.0;
        if (event.key == 'ArrowUp') {
          event.preventDefault();
          onKeyStep(step);
        } else if (event.key == 'ArrowDown') {
          event.preventDefault();
          onKeyStep(-step);
        }
      }).toJS,
    );
  }

  /// Light-dismisses modal dialogs ONLY when clicking directly on the dialog
  /// backdrop (`event.target == dlg`), preventing native `<select>` popups
  /// extending past the dialog bounds from accidentally closing the dialog.
  void _wireDialogLightDismiss() {
    final dialogs = document.querySelectorAll('dialog[closedby="any"]');
    for (var i = 0; i < dialogs.length; i++) {
      final dlg = dialogs.item(i) as HTMLDialogElement;
      var pressedBackdrop = false;
      dlg.addEventListener(
        'pointerdown',
        ((Event e) {
          pressedBackdrop = e.target == dlg;
        }).toJS,
      );
      dlg.addEventListener(
        'pointerup',
        ((Event e) {
          if (pressedBackdrop && e.target == dlg) {
            dlg.close();
          }
          pressedBackdrop = false;
        }).toJS,
      );
    }
  }

  /// Wires container-level delegated click/dblclick listeners once for dynamic
  /// lists and SVG canvases instead of binding per-element closures on render.
  void _wireDelegatedContainers() {
    // Productions sidebar: select on click, inline-rename on double-click.
    _ruleList.onClick.listen((event) {
      final target = event.target as Element?;
      final item = target?.closest('.wb-rule-item') as HTMLElement?;
      if (item == null || item.querySelector('input.wb-rename-input') != null) {
        return;
      }
      final name = item.getAttribute('data-rule');
      if (name == null) return;
      _selectRule(name);
      if (_isMobileViewport() && event.detail == 1) {
        _closeMobileDrawer();
      }
    });
    _ruleList.onDoubleClick.listen((event) {
      final target = event.target as Element?;
      final item = target?.closest('.wb-rule-item') as HTMLElement?;
      if (item == null) return;
      final name = item.getAttribute('data-rule');
      if (name == null) return;
      event.stopPropagation();
      _startInlineRename(item, name);
    });

    // Bottom Properties panel links (apply optimization, location chips,
    // FIRST/FOLLOW terminals, rule jumps, and problems shortcut in header).
    _propertiesPane.onClick.listen((event) {
      final target = event.target as Element?;
      if (target == null) return;

      final applyBtn = target.closest('[data-opt-apply]');
      if (applyBtn != null) {
        final ruleName = applyBtn.getAttribute('data-opt-apply');
        if (ruleName != null) _applyRuleOptimization(ruleName);
        return;
      }

      final locEl = target.closest('[data-editor-start]');
      if (locEl != null) {
        final start = int.tryParse(
          locEl.getAttribute('data-editor-start') ?? '',
        );
        final end = int.tryParse(locEl.getAttribute('data-editor-end') ?? '');
        final line = int.tryParse(locEl.getAttribute('data-editor-line') ?? '');
        if (start != null && end != null && line != null) {
          final jumpRule = locEl.getAttribute('data-jump-rule');
          _jumpToEditorSpan(
            start,
            end,
            line,
            selectRuleName: jumpRule != null && jumpRule.isNotEmpty
                ? jumpRule
                : null,
          );
        }
        return;
      }

      final termEl = target.closest('[data-term-rules]');
      if (termEl != null) {
        final rawRules = termEl.getAttribute('data-term-rules') ?? '';
        final rules = [
          for (final r in rawRules.split(','))
            if (r.isNotEmpty && _model?.ruleByName(r) != null) r,
        ];
        if (rules.isEmpty) return;
        final label = termEl.getAttribute('data-term-label') ?? '';
        var chosen = rules.first;
        if (rules.length > 1 && _selectedRule != null) {
          final currentIdx = rules.indexOf(_selectedRule!);
          if (currentIdx >= 0) {
            chosen = rules[(currentIdx + 1) % rules.length];
          }
        }
        _selectRule(chosen, revealInEditor: true, focusEditorRule: false);
        _highlightTerminalInEditor(chosen, label);
        if (rules.length > 1) {
          _showToast('Jumped to $chosen (${rules.join(', ')})');
        }
        return;
      }

      final ruleEl = target.closest('[data-rule]');
      if (ruleEl != null) {
        final name = ruleEl.getAttribute('data-rule');
        if (name != null) _selectRule(name);
        return;
      }

      final propTabEl = target.closest('[data-open-prop-tab]');
      if (propTabEl != null) {
        final tab = propTabEl.getAttribute('data-open-prop-tab');
        if (tab != null) _activatePropsTab(tab);
        return;
      }

      final tabEl = target.closest('[data-open-tab]');
      if (tabEl != null) {
        final tab = tabEl.getAttribute('data-open-tab');
        if (tab != null) {
          if (tab == 'linter') {
            var filtersChanged = false;
            if (tabEl.getAttribute('data-lint-errors') == 'true' &&
                !_lintFilterError.checked) {
              _lintFilterError.checked = true;
              filtersChanged = true;
            }
            if (tabEl.getAttribute('data-lint-warnings') == 'true' &&
                !_lintFilterWarning.checked) {
              _lintFilterWarning.checked = true;
              filtersChanged = true;
            }
            if (filtersChanged) _dirtyLinter = true;
          }
          if (!_isRightPaneVisible()) {
            _toggleRightPane();
          }
          _activateInspectorTab(tab);
          if (tab == 'linter' && _selectedRule != null) {
            final cards = _linterOutput.querySelectorAll('.wb-lint-item');
            for (var i = 0; i < cards.length; i++) {
              final card = cards.item(i) as HTMLElement;
              if (card.getAttribute('data-owner') == _selectedRule) {
                card.scrollIntoView();
                break;
              }
            }
          }
        }
      }
    });

    // Railroad & Dependency SVG canvases.
    for (final canvas in [_railroadOutput, _depsOutput]) {
      canvas.onClick.listen((event) {
        final target = event.target as Element?;
        final node = target?.closest('[data-rule]');
        final name = node?.getAttribute('data-rule');
        if (name != null) _selectRule(name);
      });
    }

    // Linter cards.
    _linterOutput.onClick.listen((event) {
      final target = event.target as Element?;
      final card = target?.closest('[data-owner]');
      final owner = card?.getAttribute('data-owner');
      if (owner != null) _selectRule(owner);
    });

    // Optimizer cards.
    _optimizerOutput.onClick.listen((event) {
      final target = event.target as Element?;
      if (target == null) return;
      final applyBtn = target.closest('[data-opt-apply]');
      if (applyBtn != null) {
        final ruleName = applyBtn.getAttribute('data-opt-apply');
        if (ruleName != null) _applyRuleOptimization(ruleName);
        return;
      }
      final link = target.closest('[data-rule]');
      final rule = link?.getAttribute('data-rule');
      if (rule != null) _selectRule(rule);
    });

    // Examples cards.
    _examplesOutput.onClick.listen((event) {
      final target = event.target as Element?;
      if (target == null) return;
      final copyBtn = target.closest('[data-ex-copy]');
      if (copyBtn != null) {
        final idx = int.tryParse(copyBtn.getAttribute('data-ex-copy') ?? '');
        if (idx != null && idx < _lastExamples.length) {
          unawaited(_copyText(_lastExamples[idx].text, 'Example copied'));
        }
        return;
      }
      final sendBtn = target.closest('[data-ex-send]');
      if (sendBtn != null) {
        final idx = int.tryParse(sendBtn.getAttribute('data-ex-send') ?? '');
        if (idx != null && idx < _lastExamples.length) {
          _pgRuleSelect.value = _lastExamplesRule;
          _pgInput.value = _lastExamples[idx].text;
          _dirtyPlayground = true;
          _activateInspectorTab('playground');
          _showToast('Sent example to Playground ($_lastExamplesRule)');
        }
      }
    });

    // Dialog close buttons via document delegation.
    document.addEventListener(
      'click',
      ((Event event) {
        final target = event.target as Element?;
        final closeBtn = target?.closest('[data-close]');
        if (closeBtn == null) return;
        final targetId = closeBtn.getAttribute('data-close') ?? '';
        final dlg = document.getElementById(targetId) as HTMLDialogElement?;
        dlg?.close();
      }).toJS,
    );
  }

  _UndoSnapshot _captureSnapshot() => _UndoSnapshot(
    grammar: _grammarEditor.value,
    input: _pgInput.value,
    grammarName: _currentGrammarName,
    savedName: _savedName,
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
    _pgInput.value = snap.input;
    _savedName = snap.savedName;
    _currentGrammarName = snap.grammarName;
    _grammarNameInput.value = snap.savedName ?? '';
    _syncNameInputSize();
    _updateSavePill();
    final len = snap.grammar.length;
    final s = snap.selectionStart.clamp(0, len);
    final e = snap.selectionEnd.clamp(s, len);
    _grammarEditor.setSelectionRange(s, e);
    if (snap.selectedRule != null) {
      _selectedRule = snap.selectedRule;
    }
    _compileFromEditor(name: _currentGrammarName);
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
    final active = _inspectorTabs.querySelector('.tab-button.active');
    return active?.getAttribute('data-tab') ?? 'railroad';
  }

  String _activePlaygroundSubtabName() {
    final active = _playgroundTabs.querySelector('.tab-button.active');
    return active?.getAttribute('data-subtab') ?? 'result';
  }

  void _flushLeftPane() {
    if (!_isLeftPaneVisible()) return;
    if (_dirtyRuleList) {
      _dirtyRuleList = false;
      _renderRuleList();
    }
  }

  void _flushRuleProperties() {
    if (!_isBottomPaneVisible() || !_dirtyRuleProps) return;
    _dirtyRuleProps = false;
    _renderRuleProperties();
  }

  void _flushActiveInspectorTab() {
    if (!_isRightPaneVisible()) return;
    switch (_activeInspectorTabName()) {
      case 'railroad':
        if (_dirtyRailroad) {
          _dirtyRailroad = false;
          _renderRailroad(scrollToSelected: true);
        } else if (_railroadNeedsScroll && _selectedRule != null) {
          _syncRailroadSelection(_selectedRule!, scrollToSelected: true);
        }
      case 'deps':
        if (_dirtyDeps) {
          _dirtyDeps = false;
          _scheduleDependencyGraphRender();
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
        _applyPlaygroundInputHeight();
        if (_dirtyPlayground) {
          _dirtyPlayground = false;
          _dirtyPlaygroundSelection = false;
          _runPlayground();
        } else if (_dirtyPlaygroundSelection) {
          _dirtyPlaygroundSelection = false;
          _playgroundViews.syncRuleHighlight();
        }
    }
  }

  void _activateInspectorTab(String name) {
    final tabs = _inspectorTabs.querySelectorAll('.tab-button');
    final panels = document.querySelectorAll(
      '.wb-inspector-pane > .tab-bodies > .tab-body',
    );
    for (var j = 0; j < tabs.length; j++) {
      final t = tabs.item(j) as HTMLElement;
      final active = t.getAttribute('data-tab') == name;
      t.classList.toggle('active', active);
      t.setAttribute('aria-selected', active ? 'true' : 'false');
    }
    for (var j = 0; j < panels.length; j++) {
      final p = panels.item(j) as HTMLElement;
      p.classList.toggle('active', p.getAttribute('data-panel') == name);
    }
    _flushActiveInspectorTab();
  }

  void _activatePlaygroundTab(String name) {
    final subtabs = _playgroundTabs.querySelectorAll('.tab-button');
    final subpanels = document.querySelectorAll(
      '.wb-pg-tabs > .tab-bodies > .tab-body',
    );
    for (var j = 0; j < subtabs.length; j++) {
      final other = subtabs.item(j) as HTMLElement;
      final active = other.getAttribute('data-subtab') == name;
      other.classList.toggle('active', active);
      other.setAttribute('aria-selected', active ? 'true' : 'false');
    }
    for (var j = 0; j < subpanels.length; j++) {
      final sp = subpanels.item(j) as HTMLElement;
      sp.classList.toggle('active', sp.getAttribute('data-subpanel') == name);
    }
    _playgroundViews.renderSubtabIfDirty(name);
  }

  void _openExportTab(String kind, {bool? optimized}) {
    _exportKind = kind;
    if (optimized != null) {
      _exportOptimized.checked = optimized;
    }
    final exportTabs = _exportTabs.querySelectorAll('.tab-button');
    for (var j = 0; j < exportTabs.length; j++) {
      final other = exportTabs.item(j) as HTMLElement;
      final active = other.getAttribute('data-export') == kind;
      other.classList.toggle('active', active);
      other.setAttribute('aria-selected', active ? 'true' : 'false');
    }
    unawaited(_refreshExportModal());
    if (!_exportDialog.open) {
      _exportDialog.showModal();
    }
  }

  void _wireTabs() {
    _inspectorTabs.onClick.listen((event) {
      final btn = (event.target as Element?)?.closest('[data-tab]');
      final name = btn?.getAttribute('data-tab');
      if (name != null) _activateInspectorTab(name);
    });

    _playgroundTabs.onClick.listen((event) {
      final btn = (event.target as Element?)?.closest('[data-subtab]');
      final name = btn?.getAttribute('data-subtab');
      if (name != null) _activatePlaygroundTab(name);
    });

    _exportTabs.onClick.listen((event) {
      final btn = (event.target as Element?)?.closest('[data-export]');
      final kind = btn?.getAttribute('data-export');
      if (kind != null) _openExportTab(kind);
    });

    _propsTabs.onClick.listen((event) {
      final btn = (event.target as Element?)?.closest('[data-prop-tab]');
      final tab = btn?.getAttribute('data-prop-tab');
      if (tab != null) _activatePropsTab(tab);
    });
  }

  void _activatePropsTab(String tab) {
    _activePropsTab = tab;
    _syncPropsTabButtons();
    _renderRuleProperties(preserveScroll: false);
  }

  void _syncPropsTabButtons() {
    final tabs = _propsTabs.querySelectorAll('[data-prop-tab]');
    for (var i = 0; i < tabs.length; i++) {
      final el = tabs.item(i) as HTMLElement;
      final active = el.getAttribute('data-prop-tab') == _activePropsTab;
      el.classList.toggle('active', active);
      el.setAttribute('aria-selected', active ? 'true' : 'false');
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
    window.addEventListener(
      'hashchange',
      ((Event _) => unawaited(_tryLoadFromHash())).toJS,
    );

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
        final target = pegProductionRefAt(
          _grammarEditor.value,
          _grammarEditor.selectionStart,
        );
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
      unawaited(_copyText(exportDependencyDot(dg), 'DOT graph copied'));
    });

    for (final filterBox in [
      _lintFilterError,
      _lintFilterWarning,
      _lintFilterInfo,
    ]) {
      filterBox.onChange.listen((_) {
        _dirtyLinter = false;
        _renderLinter();
      });
    }

    _enableDragPan(_railroadOutput);
    _enableDragPan(_depsOutput);

    _optApplyBtn.onClick.listen((_) {
      final opt = _ensureOptimization();
      if (opt == null) return;
      _pushHistoryBeforeEdit();
      _applyModel(opt.optimizedModel);
      _pushHistorySnapshot();
      _autoSave();
      _showToast('Applied all optimizations to editor');
    });

    void randomizeSeedAndGenerate() {
      final current = int.tryParse(_exSeed.value.trim()) ?? 42;
      final rng = math.Random();
      var next = rng.nextInt(1000000);
      if (next == current) next = (next + 1) % 1000000;
      _exSeed.value = '$next';
      _dirtyExamples = false;
      _renderExamples();
    }

    for (final el in [_exRuleSelect, _exSeed, _exDepth, _exRepeat, _exCount]) {
      el.onChange.listen((_) {
        _dirtyExamples = false;
        _renderExamples();
      });
    }
    _exSeed.addEventListener(
      'keydown',
      ((Event raw) {
        if ((raw as KeyboardEvent).key == 'Enter') {
          _dirtyExamples = false;
          _renderExamples();
        }
      }).toJS,
    );
    _exRandomSeedBtn.onClick.listen((_) => randomizeSeedAndGenerate());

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
    // Render plain escaped text immediately on keystroke so stale heatmap
    // spans never misalign with newly typed text during the 160ms debounce.
    _pgInput.onInput.listen((_) {
      _renderPlainPlaygroundInput();
      _pgTimer?.cancel();
      _pgTimer = Timer(const Duration(milliseconds: 160), () {
        _dirtyPlayground = false;
        _runPlayground();
        _autoSave();
      });
    });

    _importTextarea.onInput.listen((_) {
      // Editing textarea manually invalidates multi-file contents snapshot.
      _importedFileContents = null;
    });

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
      _importedFileContents = contents;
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

    _importApplyBtn.onClick.listen((_) => unawaited(_applyImport()));

    _exportOptimized.onChange.listen((_) => unawaited(_refreshExportModal()));
    _exportIncludeActions.onChange.listen(
      (_) => unawaited(_refreshExportModal()),
    );
    _exportCopyBtn.onClick.listen((_) {
      unawaited(_copyText(_exportTextarea.value, 'Export copied'));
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
        'java' || 'kotlin' => _model?.resolveClassName() ?? _currentGrammarName,
        _ => _currentGrammarName,
      };
      final safeBase = sanitizeDownloadFilename(baseName);
      _downloadText('$safeBase.$ext', _exportTextarea.value, mime);
    });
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
        el.classList.remove('hl-rule-selected');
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

  void _renderPlainPlaygroundInput() {
    _pgInputHighlight.innerHTML = '${escapeHtmlText(_pgInput.value)}\n'.toJS;
    _pgInputHighlight.scrollTop = _pgInput.scrollTop;
    _pgInputHighlight.scrollLeft = _pgInput.scrollLeft;
  }

  void _updatePlaygroundHeatmap() {
    final text = _pgInput.value;
    final hits = _lastPlayground?.positionHits;
    if (_pgHeatmapToggle.checked && hits != null && hits.isNotEmpty) {
      _pgInputHighlight.innerHTML =
          '${renderBacktrackHeatmapHtml(text, hits)}\n'.toJS;
    } else {
      _pgInputHighlight.innerHTML = '${escapeHtmlText(text)}\n'.toJS;
    }
    _pgInputHighlight.scrollTop = _pgInput.scrollTop;
    _pgInputHighlight.scrollLeft = _pgInput.scrollLeft;
  }

  List<PegRuleDefinition> _ruleDefinitionsForEditor() {
    final text = _grammarEditor.value;
    if (_cachedDefsSource != text) {
      _cachedDefsSource = text;
      _cachedRuleDefs = scanPegRuleDefinitions(text);
    }
    return _cachedRuleDefs;
  }

  /// Binary search over cached rule definition offsets to find the rule
  /// containing the editor caret in O(log N) time.
  String? _ruleAtEditorCursor() {
    final defs = _ruleDefinitionsForEditor();
    if (defs.isEmpty) return null;
    final caret = _grammarEditor.selectionStart;
    if (caret < defs.first.offset) return null;
    var lo = 0;
    var hi = defs.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (defs[mid].offset <= caret) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return defs[lo].name;
  }

  void _revealRuleInEditor(String name, {bool focusRule = false}) {
    for (final def in _ruleDefinitionsForEditor()) {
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

  void _jumpToEditorSpan(
    int start,
    int end,
    int line, {
    String? selectRuleName,
  }) {
    if (selectRuleName != null &&
        selectRuleName != _selectedRule &&
        _model?.ruleByName(selectRuleName) != null) {
      _selectRule(selectRuleName, revealInEditor: true, focusEditorRule: false);
    }
    const lineHeight = 20.0;
    final targetY = (line * lineHeight - _grammarEditor.clientHeight / 3).clamp(
      0.0,
      double.infinity,
    );
    _grammarEditor.scrollTop = targetY;
    _grammarHighlight.scrollTop = targetY;
    _grammarEditor.focus();
    final maxLen = _grammarEditor.value.length;
    final s = start.clamp(0, maxLen);
    final e = end.clamp(s, maxLen);
    _grammarEditor.setSelectionRange(s, e);
  }

  /// Selects the first occurrence of [terminalLabel] inside [ruleName]'s body
  /// in the grammar editor, falling back to focusing the rule name itself.
  void _highlightTerminalInEditor(String ruleName, String terminalLabel) {
    final match = findTerminalTokensInRule(
      _grammarEditor.value,
      ruleName,
      terminalLabel,
      definitions: _ruleDefinitionsForEditor(),
    ).firstOrNull;
    if (match != null) {
      _jumpToEditorSpan(match.start, match.end, match.line);
      return;
    }
    _revealRuleInEditor(ruleName, focusRule: true);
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

    final entries = readSavedEntries();
    if (entries.containsKey(newName) &&
        !window.confirm('Overwrite existing saved grammar "$newName"?')) {
      _grammarNameInput.value = oldSaved ?? '';
      _syncNameInputSize();
      return;
    }
    if (oldSaved != null) {
      entries.remove(oldSaved);
    }
    entries[newName] = SavedEntry(
      grammar: _grammarEditor.value,
      input: _pgInput.value,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    if (!writeSavedEntries(entries)) {
      _showToast('Could not save to Local Storage');
      return;
    }
    writeActiveSavedName(newName);
    _setGrammarIdentity(newName);
    _renderSavedList();
    _showToast('Auto-saving as "$newName"');
  }

  void _autoSave() {
    final name = _savedName;
    if (name == null) return;
    final entries = readSavedEntries();
    entries[name] = SavedEntry(
      grammar: _grammarEditor.value,
      input: _pgInput.value,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    if (writeSavedEntries(entries)) {
      writeActiveSavedName(name);
      _updateSavePill();
    }
  }

  bool _tryRestoreLastSaved() {
    final name = readActiveSavedName();
    if (name == null) return false;
    final entry = readSavedEntries()[name];
    if (entry == null) return false;
    _setGrammarIdentity(name);
    _grammarEditor.value = entry.grammar;
    _pgInput.value = entry.input;
    _compileFromEditor(name: name);
    return true;
  }

  void _renderSavedList() {
    final entries = readSavedEntries();
    if (entries.isEmpty) {
      _savedList.innerHTML =
          '<div class="wb-menu-empty">No saved grammars yet</div>'.toJS;
      return;
    }
    final sorted = entries.entries.toList()
      ..sort((a, b) => b.value.updatedAt.compareTo(a.value.updatedAt));
    final html = StringBuffer();
    for (final e in sorted) {
      final attr = escapeHtmlAttr(e.key);
      final text = escapeHtmlText(e.key);
      html.writeln(
        '<div class="wb-saved-row">'
        '<button type="button" class="wb-menu-item" role="menuitem" '
        'data-saved-open="$attr">$text</button>'
        '<button type="button" class="wb-saved-delete" '
        'title="Delete $attr" aria-label="Delete $attr" '
        'data-saved-del="$attr">&times;</button>'
        '</div>',
      );
    }
    _savedList.innerHTML = html.toString().toJS;
  }

  Future<bool> _loadExample(String id) async {
    final token = ++_exampleLoadToken;
    final meta = exampleById(id);
    if (meta == null) return false;
    try {
      final loaded = await loadWorkbenchExample(id);
      if (token != _exampleLoadToken) return false;
      _setGrammarIdentity(null);
      _currentGrammarName = loaded.name;
      _grammarEditor.value = loaded.grammar;
      _pgInput.value = loaded.input;
      _compileFromEditor(name: _currentGrammarName);
      _showToast('Loaded ${meta.title}');
      return true;
    } on Object catch (error) {
      if (token == _exampleLoadToken) {
        _showToast('Could not load ${meta.title}: $error');
      }
      return false;
    }
  }

  Future<void> _applyImport() async {
    final rawSource = _importTextarea.value;
    final source = rawSource.trim();
    if (source.isEmpty) {
      _importError.hidden = false.toJS;
      _importError.textContent = 'Paste a grammar before importing.';
      return;
    }
    var format = _importFormat.value;
    if (format == 'auto') {
      format = detectImportFormat(source);
    }
    try {
      final model = await importGrammarAsync(
        rawSource: rawSource,
        format: format,
        multiFileContents: _importedFileContents,
      );
      if (model.rules.isEmpty) {
        _importError.hidden = false.toJS;
        _importError.textContent = model.diagnostics.isEmpty
            ? 'No grammar rules found.'
            : model.diagnostics.first.message;
        return;
      }
      _importError.hidden = true.toJS;
      _importedFileContents = null;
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
    } on Object catch (error) {
      _importError.hidden = false.toJS;
      _importError.textContent = 'Import failed: $error';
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
      _compileStats.textContent =
          'Syntax error at ${error.failure.toPositionString()}';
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

    // Do NOT run optimizeGrammar() eagerly on edits just for the tab badge.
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
  }

  OptimizationResult? _ensureOptimization() {
    final compiled = _compiled;
    if (compiled == null) return null;
    final opt = _optimization ??= optimizeGrammar(compiled);
    final diffCount = opt.ruleDiffs.where((d) => d.changed).length;
    final delta = opt.beforeNodeCount - opt.afterNodeCount;
    _optBadge.textContent = '$diffCount';
    _optBadge.className = 'wb-pill ${delta > 0 ? 'wb-pill-ok' : ''}';
    return opt;
  }

  void _applyRuleOptimization(String ruleName) {
    final currentModel = _model;
    final opt = _ensureOptimization();
    if (currentModel == null || opt == null) return;
    final updated = applyRuleOptimization(currentModel, opt, ruleName);
    if (updated == currentModel) return;
    _pushHistoryBeforeEdit();
    _applyModel(updated);
    _pushHistorySnapshot();
    _autoSave();
    _showToast('Applied optimization to "$ruleName"');
  }

  void _renderDiagnostics(List<GrammarDiagnostic> diagnostics) {
    if (diagnostics.isEmpty) {
      _diagnosticsBanner.hidden = true.toJS;
      return;
    }
    _diagnosticsBanner.hidden = false.toJS;
    _diagnosticsSummary.textContent =
        '${diagnostics.length} import/compile diagnostic(s)';
    _diagnosticsList.innerHTML = [
      for (final d in diagnostics)
        '<li><strong>[${escapeHtmlText(d.severity.name)}]</strong> '
            '${d.ruleName != null ? '<code>${escapeHtmlText(d.ruleName!)}</code>: ' : ''}'
            '${escapeHtmlText(d.message)}</li>',
    ].join().toJS;
  }

  Map<String, int> _currentRuleHitCounts() {
    final hitCounts = <String, int>{};
    if (_playgroundViews.showProfileBadges && _lastPlayground != null) {
      for (final p in _lastPlayground!.profileEntries) {
        if (p.isRule && p.count > 0) {
          hitCounts[p.label] = p.count;
        }
      }
    }
    return hitCounts;
  }

  /// Patches Productions hit-count pills in place without rebuilding the list.
  void _patchRuleHitBadges() {
    if (_dirtyRuleList) {
      _flushLeftPane();
      return;
    }
    final hitCounts = _currentRuleHitCounts();
    final items = _ruleList.querySelectorAll('.wb-rule-item');
    for (var i = 0; i < items.length; i++) {
      final item = items.item(i) as HTMLElement;
      final name = item.getAttribute('data-rule');
      if (name == null) continue;
      final badges = item.querySelector('.wb-rule-badges') as HTMLElement?;
      if (badges == null) continue;
      final existing = badges.querySelector('.wb-pill-hits') as HTMLElement?;
      final hits = hitCounts[name];
      if (hits != null) {
        if (existing != null) {
          existing.textContent = '$hits×';
        } else {
          final pill = document.createElement('span') as HTMLElement;
          pill.className = 'wb-pill wb-pill-hits';
          pill.title = 'Profile activations';
          pill.textContent = '$hits×';
          badges.prepend(pill);
        }
      } else {
        existing?.remove();
      }
    }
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

    final hitCounts = _currentRuleHitCounts();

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
        'data-rule="${escapeHtmlAttr(rule.name)}" '
        'title="Click to select · Double-click to rename">'
        '<span class="wb-rule-label">${escapeHtmlText(rule.name)}'
        '${rule.parameters.isNotEmpty ? '(${escapeHtmlText(rule.parameterNames.join(','))})' : ''}</span>'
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
  }

  void _startRenameSelectedRule() {
    final name = _selectedRule;
    final model = _model;
    if (name == null || model == null || model.ruleByName(name) == null) {
      _showToast('Select a production to rename');
      return;
    }
    if (!_isLeftPaneVisible()) _toggleLeftPane();
    _flushLeftPane();
    HTMLElement? findItem() {
      final items = _ruleList.querySelectorAll('.wb-rule-item');
      for (var i = 0; i < items.length; i++) {
        final item = items.item(i) as HTMLElement;
        if (item.getAttribute('data-rule') == name) return item;
      }
      return null;
    }

    var item = findItem();
    if (item == null) {
      _ruleFilter.value = '';
      _renderRuleList();
      item = findItem();
    }
    if (item != null) {
      item.scrollIntoView();
      _startInlineRename(item, name);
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
    _updateRulePropsHeader(name);

    if (previous != name) {
      _syncHighlightSelectedRule(previous, name);
      _syncRuleListSelection(name);
      _syncRailroadSelection(name, scrollToSelected: true);
      _syncDependencyGraphSelection(name);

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
          _isRightPaneVisible() && (tab == 'examples' || tab == 'playground');
      if (needsRuleProps || needsInspector) {
        _lazyAnalysisTimer = Timer(const Duration(milliseconds: 60), () {
          _flushRuleProperties();
          if (_isRightPaneVisible()) _flushActiveInspectorTab();
        });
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
    _ruleList.querySelector('.wb-rule-item.active')?.classList.remove('active');
    final items = _ruleList.querySelectorAll('.wb-rule-item');
    for (var i = 0; i < items.length; i++) {
      final item = items.item(i) as HTMLElement;
      if (item.getAttribute('data-rule') == name) {
        item.classList.add('active');
        if (_isLeftPaneVisible()) item.scrollIntoView();
        break;
      }
    }
  }

  void _syncRailroadSelection(String name, {bool scrollToSelected = false}) {
    if (_dirtyRailroad) {
      if (scrollToSelected) _railroadNeedsScroll = true;
      return;
    }
    _railroadOutput
        .querySelector('.rr-rule-selected')
        ?.classList
        .remove('rr-rule-selected');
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
    if (!scrollToSelected || targetSection == null) return;
    if (_isRightPaneVisible() && _activeInspectorTabName() == 'railroad') {
      if (_scrollRailroadSectionIntoView(targetSection)) {
        _railroadNeedsScroll = false;
      } else {
        _railroadNeedsScroll = true;
      }
    } else {
      _railroadNeedsScroll = true;
    }
  }

  bool _scrollRailroadSectionIntoView(Element targetSection) {
    final canvasRect = _railroadOutput.getBoundingClientRect();
    if (canvasRect.height <= 0 || canvasRect.width <= 0) return false;
    final box = targetSection.querySelector('rect.rr-rule-bg') ?? targetSection;
    final sectionRect = box.getBoundingClientRect();
    if (sectionRect.height <= 0 && sectionRect.width <= 0) return false;
    const margin = 16.0;

    if (sectionRect.top < canvasRect.top + margin ||
        sectionRect.bottom > canvasRect.bottom - margin) {
      final relTop =
          sectionRect.top - canvasRect.top + _railroadOutput.scrollTop;
      final desiredTop = sectionRect.height < canvasRect.height
          ? relTop - (canvasRect.height - sectionRect.height) / 3.0
          : relTop - margin;
      _railroadOutput.scrollTop = desiredTop.clamp(0.0, double.infinity);
    }

    final relLeft =
        sectionRect.left - canvasRect.left + _railroadOutput.scrollLeft;
    if (_railroadOutput.scrollLeft > relLeft - margin ||
        _railroadOutput.scrollLeft + canvasRect.width < relLeft + 120.0) {
      _railroadOutput.scrollLeft = (relLeft - margin).clamp(
        0.0,
        double.infinity,
      );
    }
    return true;
  }

  void _syncDependencyGraphSelection(String name) {
    if (_dirtyDeps) return;
    _depsOutput
        .querySelector('.dg-node-selected')
        ?.classList
        .remove('dg-node-selected');
    final nodes = _depsOutput.querySelectorAll('.dg-node[data-rule]');
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes.item(i) as Element;
      if (node.getAttribute('data-rule') == name) {
        node.classList.add('dg-node-selected');
        break;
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
    _railroadOutput.innerHTML = _currentRailroadSvg().toJS;
    _railroadOutput.scrollLeft = prevLeft;
    _railroadOutput.scrollTop = prevTop;
    final selected = _selectedRule;
    if (scrollToSelected && selected != null) {
      _syncRailroadSelection(selected, scrollToSelected: true);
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
    _depsOutput.scrollLeft = prevLeft;
    _depsOutput.scrollTop = prevTop;
  }

  void _updateRulePropsHeader(String? name) {
    final valid =
        name != null && name.isNotEmpty && (_model?.ruleByName(name) != null);
    final label = valid ? name : '';
    _rulePropsName.textContent = label;
    _rulePropsName.title = label;
  }

  void _setPropsTabHidden(String tabName, bool hidden) {
    final btn =
        _propsTabs.querySelector('[data-prop-tab="$tabName"]') as HTMLElement?;
    if (btn != null) {
      btn.hidden = hidden.toJS;
    }
  }

  void _renderRuleProperties({bool preserveScroll = true}) {
    final compiled = _compiled;
    final depGraph = _depGraph;
    final name = _selectedRule;
    final rule = name == null ? null : compiled?.model.ruleByName(name);
    if (compiled == null || name == null || rule == null) {
      _lastRulePropsName = null;
      _updateRulePropsHeader(null);
      _rulePropsMeta.innerHTML = ''.toJS;
      _propsCountDeps.textContent = '0';
      _propsCountRefs.textContent = '0';
      _propsCountFirst.textContent = '0';
      _propsCountFollow.textContent = '0';
      _propsCountProblems.textContent = '0';
      _propsCountProblems.className = 'wb-pill';
      _propsCountOpt.textContent = '–';
      _propsCountOpt.className = 'wb-pill';
      _propsCountParams.textContent = '0';
      _propsCountCycle.textContent = '0';
      _setPropsTabHidden('params', true);
      _setPropsTabHidden('cycle', true);
      if (_activePropsTab == 'params' || _activePropsTab == 'cycle') {
        _activePropsTab = 'deps';
      }
      _syncPropsTabButtons();
      _rulePropsBody.innerHTML =
          '<p class="wb-muted wb-rule-props-empty">Select a production.</p>'
              .toJS;
      _rulePropsBody.scrollTop = 0;
      return;
    }

    final switchedRule = _lastRulePropsName != name;
    _lastRulePropsName = name;
    _updateRulePropsHeader(name);
    final analysis = compiled.analyzeRule(name);
    final isStart = name == compiled.startRule;
    final isParameterized = rule.parameters.isNotEmpty;
    final isUnreachable = depGraph?.unreachableRules.contains(name) == true;
    final isCycle = depGraph?.cycleRules.contains(name) == true;

    // Collect per-rule lint counts in one pass for header, tabs, and rows.
    final errorsByRule = <String, int>{};
    final warningsByRule = <String, int>{};
    final ruleProblems = <LinterIssue>[];
    final includeInfo =
        _lintFilterInfo.checked || compiled.hasComputedInfoLints;
    final issueSource = includeInfo
        ? compiled.allLintIssues
        : compiled.lintIssues;
    for (final issue in issueSource) {
      final owner = compiled.owningRuleOf(issue.parser);
      if (owner == null) continue;
      if (owner == name &&
          (issue.type != LinterType.info || _lintFilterInfo.checked)) {
        ruleProblems.add(issue);
      }
      if (issue.type == LinterType.info) continue;
      if (issue.type == LinterType.error) {
        errorsByRule[owner] = (errorsByRule[owner] ?? 0) + 1;
      } else {
        warningsByRule[owner] = (warningsByRule[owner] ?? 0) + 1;
      }
    }
    int severityRank(LinterType type) => switch (type) {
      LinterType.error => 0,
      LinterType.warning => 1,
      LinterType.info => 2,
    };
    ruleProblems.sort(
      (a, b) => severityRank(a.type).compareTo(severityRank(b.type)),
    );
    final ruleErrorCount = errorsByRule[name] ?? 0;
    final ruleWarnCount = warningsByRule[name] ?? 0;
    final lintCount = ruleErrorCount + ruleWarnCount;

    // Header metadata badges (status flags, generic, return type).
    final meta = StringBuffer();
    final generic = rule.generic;
    if (generic != null && generic.isNotEmpty) {
      final genericLabel = '<$generic>';
      meta.write(
        '<code class="wb-prop-type" title="Generic type parameter ${escapeHtmlAttr(genericLabel)}">'
        '${escapeHtmlText(genericLabel)}</code>',
      );
    }
    final returnType = rule.type;
    if (returnType != null && returnType.isNotEmpty) {
      meta.write(
        '<code class="wb-prop-type" title="Return type ${escapeHtmlAttr(returnType)}">'
        '${escapeHtmlText(returnType)}</code>',
      );
    }
    if (isStart) {
      meta.write(
        '<span class="wb-pill wb-pill-start" title="Start production">start</span>',
      );
    }
    if (analysis != null) {
      meta.write(
        analysis.isNullable
            ? '<span class="wb-pill wb-pill-null" title="Can match empty input (ε)">nullable (ε)</span>'
            : '<span class="wb-pill" title="Always consumes input">non-nullable</span>',
      );
    }
    if (isParameterized) {
      meta.write(
        '<span class="wb-pill" title="Parameterized macro production">parameterized</span>',
      );
    }
    if (isUnreachable) {
      meta.write(
        '<span class="wb-pill" title="Not reachable from the start rule">unreachable</span>',
      );
    }
    if (isCycle) {
      meta.write(
        '<span class="wb-pill wb-pill-cycle" title="Participates in a recursion cycle">cyclic ↺</span>',
      );
    }
    if (lintCount > 0) {
      final severityCls = ruleErrorCount > 0 ? 'wb-pill-error' : 'wb-pill-warn';
      final titleParts = <String>[
        if (ruleErrorCount > 0) '$ruleErrorCount error(s)',
        if (ruleWarnCount > 0) '$ruleWarnCount warning(s)',
      ];
      meta.write(
        '<button type="button" class="wb-pill $severityCls wb-pill-btn" '
        'data-open-prop-tab="problems" '
        'title="${escapeHtmlAttr(titleParts.join(', '))} — Open Problems tab">'
        '$lintCount lint</button>',
      );
    }
    _rulePropsMeta.innerHTML = meta.toString().toJS;

    final hasVertex =
        depGraph != null && depGraph.graph.vertices.contains(name);
    final outgoing = [
      if (hasVertex)
        for (final edge in depGraph.graph.outgoingEdgesOf(name))
          (target: edge.target, count: edge.value),
    ];
    final incoming = [
      if (hasVertex)
        for (final edge in depGraph.graph.incomingEdgesOf(name))
          (source: edge.source, count: edge.value),
    ];
    final firstEntries = analysis?.firstEntries ?? const <TerminalSetEntry>[];
    final followEntries = analysis?.followEntries ?? const <TerminalSetEntry>[];
    final cycleItems = analysis?.cycleSet ?? const <String>[];

    _propsCountDeps.textContent = '${outgoing.length}';
    _propsCountRefs.textContent = '${incoming.length}';
    _propsCountFirst.textContent = analysis == null
        ? '–'
        : '${firstEntries.length}';
    _propsCountFollow.textContent = analysis == null
        ? '–'
        : '${followEntries.length}';
    _propsCountProblems.textContent = '${ruleProblems.length}';
    _propsCountProblems.className = ruleErrorCount > 0
        ? 'wb-pill wb-pill-error'
        : (ruleWarnCount > 0 ? 'wb-pill wb-pill-warn' : 'wb-pill');
    final opt =
        _activePropsTab == 'opt' ||
            _optimization != null ||
            (_isRightPaneVisible() && _activeInspectorTabName() == 'optimizer')
        ? _ensureOptimization()
        : null;
    RuleOptimizationDiff? ruleDiff;
    final ruleChanges = <OptimizationChange>[];
    if (opt != null) {
      for (final d in opt.ruleDiffs) {
        if (d.ruleName == name && d.changed) {
          ruleDiff = d;
          break;
        }
      }
      for (final c in opt.changes) {
        if (c.ruleName == name) {
          ruleChanges.add(c);
        }
      }
      final optCount = ruleChanges.isNotEmpty
          ? ruleChanges.length
          : (ruleDiff != null
                ? (ruleDiff.reasons.isNotEmpty ? ruleDiff.reasons.length : 1)
                : 0);
      _propsCountOpt.textContent = '$optCount';
      _propsCountOpt.className = optCount > 0
          ? 'wb-pill wb-pill-ok'
          : 'wb-pill';
    } else {
      _propsCountOpt.textContent = '–';
      _propsCountOpt.className = 'wb-pill';
    }
    _propsCountParams.textContent = '${rule.parameters.length}';
    _propsCountCycle.textContent = '${cycleItems.length}';
    _setPropsTabHidden('params', !isParameterized);
    _setPropsTabHidden('cycle', cycleItems.isEmpty);
    if ((_activePropsTab == 'params' && !isParameterized) ||
        (_activePropsTab == 'cycle' && cycleItems.isEmpty)) {
      _activePropsTab = 'deps';
    }
    _syncPropsTabButtons();

    final editorText = _grammarEditor.value;
    final defs = _ruleDefinitionsForEditor();
    final defByName = <String, PegRuleDefinition>{
      for (final d in defs) d.name: d,
    };

    String ruleStatusPills(String ruleName, {bool isUndefined = false}) {
      if (isUndefined) {
        return '<span class="wb-pill wb-pill-warn" title="Undefined production">undefined</span>';
      }
      final targetRule = compiled.model.ruleByName(ruleName);
      if (targetRule == null) return '<span class="wb-muted">–</span>';
      final badges = <String>[];
      if (ruleName == compiled.startRule) {
        badges.add('<span class="wb-pill wb-pill-start">start</span>');
      }
      if (targetRule.parameters.isNotEmpty) {
        badges.add('<span class="wb-pill">param</span>');
      } else if (compiled.isRuleNullable(ruleName)) {
        badges.add('<span class="wb-pill wb-pill-null">ε</span>');
      }
      if (depGraph?.cycleRules.contains(ruleName) == true) {
        badges.add('<span class="wb-pill wb-pill-cycle">cyclic ↺</span>');
      }
      final errs = errorsByRule[ruleName] ?? 0;
      final warns = warningsByRule[ruleName] ?? 0;
      final totalLint = errs + warns;
      if (totalLint > 0) {
        final cls = errs > 0 ? 'wb-pill-error' : 'wb-pill-warn';
        badges.add('<span class="wb-pill $cls">$totalLint lint</span>');
      }
      if (badges.isEmpty) return '<span class="wb-muted">–</span>';
      return '<span class="wb-props-badges">${badges.join()}</span>';
    }

    String locationChips(
      List<PegSourceLocation> locs, {
      String? jumpRule,
      int maxShown = 4,
    }) {
      if (locs.isEmpty) return '<span class="wb-muted">–</span>';
      final buf = StringBuffer('<div class="wb-props-locs">');
      final shown = locs.length <= maxShown ? locs : locs.take(maxShown);
      for (final loc in shown) {
        final jumpAttr = jumpRule == null
            ? ''
            : ' data-jump-rule="${escapeHtmlAttr(jumpRule)}"';
        final label = 'L${loc.line + 1}:${loc.column + 1}';
        buf.write(
          '<button type="button" class="wb-loc-btn" '
          'data-editor-start="${loc.start}" '
          'data-editor-end="${loc.end}" '
          'data-editor-line="${loc.line}"$jumpAttr '
          'title="${escapeHtmlAttr('Jump to $label: ${loc.snippet}')}">'
          '$label</button>',
        );
      }
      if (locs.length > maxShown) {
        buf.write('<span class="wb-muted">+${locs.length - maxShown}</span>');
      }
      buf.write('</div>');
      return buf.toString();
    }

    String typeCell(String? type) => type != null && type.isNotEmpty
        ? '<code class="wb-prop-type" title="${escapeHtmlAttr(type)}">'
              '${escapeHtmlText(type)}</code>'
        : '<span class="wb-muted">–</span>';

    String snippetCell(String? snippet) => snippet != null && snippet.isNotEmpty
        ? '<div class="wb-props-snippet" title="${escapeHtmlAttr(snippet)}">'
              '${escapeHtmlText(snippet)}</div>'
        : '<span class="wb-muted">–</span>';

    final out = StringBuffer();
    switch (_activePropsTab) {
      case 'deps':
        if (outgoing.isEmpty) {
          out.writeln(
            '<p class="wb-muted wb-rule-props-empty">'
            'No direct production dependencies.</p>',
          );
        } else {
          out.writeln(
            '<table class="wb-props-table"><thead><tr>'
            '<th>Production</th><th>Type</th><th>Status</th>'
            '<th class="wb-num">Refs</th>'
            '<th>Locations in ${escapeHtmlText(name)}</th>'
            '<th>Context</th>'
            '</tr></thead><tbody>',
          );
          for (final dep in outgoing) {
            final target = dep.target;
            final isUndefined = depGraph!.undefinedRules.contains(target);
            final targetRule = compiled.model.ruleByName(target);
            final locs = findRuleReferencesInRule(
              editorText,
              name,
              target,
              definitions: defs,
            );
            final prodCell = isUndefined
                ? '<span class="wb-term-pill wb-term-pill-undef" '
                      'title="Undefined production">${escapeHtmlText(target)}</span>'
                : '<button type="button" class="wb-props-rule-btn'
                      '${target == name ? ' wb-term-pill-self' : ''}" '
                      'data-rule="${escapeHtmlAttr(target)}" '
                      'title="${escapeHtmlAttr(target == name ? 'Direct self-recursion' : 'Jump to $target')}">'
                      '${escapeHtmlText(target)}</button>';
            out.writeln(
              '<tr>'
              '<td>$prodCell</td>'
              '<td>${typeCell(targetRule?.type)}</td>'
              '<td>${ruleStatusPills(target, isUndefined: isUndefined)}</td>'
              '<td class="wb-num">${dep.count}</td>'
              '<td>${locationChips(locs)}</td>'
              '<td>${snippetCell(locs.firstOrNull?.snippet)}</td>'
              '</tr>',
            );
          }
          out.writeln('</tbody></table>');
        }

      case 'refs':
        if (incoming.isEmpty) {
          out.writeln(
            '<p class="wb-muted wb-rule-props-empty">'
            '${isStart ? 'Entry point — not referenced by other productions.' : 'Not referenced by any production.'}</p>',
          );
        } else {
          out.writeln(
            '<table class="wb-props-table"><thead><tr>'
            '<th>Production</th><th>Type</th><th>Status</th>'
            '<th class="wb-num">Refs</th>'
            '<th>Locations</th>'
            '<th>Context</th>'
            '</tr></thead><tbody>',
          );
          for (final caller in incoming) {
            final source = caller.source;
            final sourceRule = compiled.model.ruleByName(source);
            final locs = findRuleReferencesInRule(
              editorText,
              source,
              name,
              definitions: defs,
            );
            out.writeln(
              '<tr>'
              '<td><button type="button" class="wb-props-rule-btn'
              '${source == name ? ' wb-term-pill-self' : ''}" '
              'data-rule="${escapeHtmlAttr(source)}" '
              'title="${escapeHtmlAttr(source == name ? 'Direct self-recursion' : 'Jump to $source')}">'
              '${escapeHtmlText(source)}</button></td>'
              '<td>${typeCell(sourceRule?.type)}</td>'
              '<td>${ruleStatusPills(source)}</td>'
              '<td class="wb-num">${caller.count}</td>'
              '<td>${locationChips(locs, jumpRule: source)}</td>'
              '<td>${snippetCell(locs.firstOrNull?.snippet)}</td>'
              '</tr>',
            );
          }
          out.writeln('</tbody></table>');
        }

      case 'first':
      case 'follow':
        final isFirst = _activePropsTab == 'first';
        if (analysis == null) {
          out.writeln(
            '<p class="wb-muted wb-rule-props-note">'
            '${isParameterized ? 'FIRST / FOLLOW sets are computed at call sites.' : 'No compiled analysis for <code>${escapeHtmlText(name)}</code>.'}</p>',
          );
        } else {
          final entries = isFirst ? firstEntries : followEntries;
          if (entries.isEmpty) {
            out.writeln(
              '<p class="wb-muted wb-rule-props-empty">'
              '${isFirst ? 'FIRST set is empty.' : (isUnreachable ? 'FOLLOW set is empty (unreachable).' : 'FOLLOW set is empty (or EOF).')}</p>',
            );
          } else {
            out.writeln(
              '<table class="wb-props-table"><thead><tr>'
              '<th>Terminal</th><th>Rule</th><th>Location</th><th>Context</th>'
              '</tr></thead><tbody>',
            );
            for (final entry in entries) {
              final owners = [
                for (final r in entry.rules)
                  if (compiled.model.ruleByName(r) != null) r,
              ];
              final shownOwners = owners.length <= 4
                  ? owners
                  : owners.take(4).toList();
              final ownerBtns = <String>[];
              final locChips = <String>[];
              String? firstSnippet;
              for (final owner in shownOwners) {
                ownerBtns.add(
                  '<button type="button" class="wb-props-rule-btn" '
                  'data-rule="${escapeHtmlAttr(owner)}" '
                  'title="Jump to ${escapeHtmlAttr(owner)}">'
                  '${escapeHtmlText(owner)}</button>',
                );
                final locs = findTerminalTokensInRule(
                  editorText,
                  owner,
                  entry.label,
                  definitions: defs,
                );
                if (locs.isNotEmpty) {
                  firstSnippet ??= locs.first.snippet;
                  final loc = locs.first;
                  final label = 'L${loc.line + 1}:${loc.column + 1}';
                  locChips.add(
                    '<button type="button" class="wb-loc-btn" '
                    'data-editor-start="${loc.start}" '
                    'data-editor-end="${loc.end}" '
                    'data-editor-line="${loc.line}" '
                    'data-jump-rule="${escapeHtmlAttr(owner)}" '
                    'title="${escapeHtmlAttr('Jump to $owner $label: ${loc.snippet}')}">'
                    '$label</button>',
                  );
                }
              }
              if (owners.length > 4) {
                ownerBtns.add(
                  '<span class="wb-muted">+${owners.length - 4}</span>',
                );
              }
              final termCell = owners.isEmpty
                  ? '<span class="wb-term-pill">${escapeHtmlText(entry.label)}</span>'
                  : '<button type="button" class="wb-term-pill-btn" '
                        'data-term-rules="${escapeHtmlAttr(owners.join(','))}" '
                        'data-term-label="${escapeHtmlAttr(entry.label)}" '
                        'title="${escapeHtmlAttr('From ${shownOwners.join(', ')} — click to jump')}">'
                        '${escapeHtmlText(entry.label)}</button>';
              out.writeln(
                '<tr>'
                '<td>$termCell</td>'
                '<td>${ownerBtns.isEmpty ? '<span class="wb-muted">–</span>' : '<div class="wb-props-locs">${ownerBtns.join()}</div>'}</td>'
                '<td>${locChips.isEmpty ? '<span class="wb-muted">–</span>' : '<div class="wb-props-locs">${locChips.join()}</div>'}</td>'
                '<td>${snippetCell(firstSnippet)}</td>'
                '</tr>',
              );
            }
            out.writeln('</tbody></table>');
          }
        }

      case 'problems':
        if (ruleProblems.isEmpty) {
          out.writeln(
            '<p class="wb-muted wb-rule-props-empty">'
            'No problems for <code>${escapeHtmlText(name)}</code>.</p>',
          );
        } else {
          out.writeln(
            '<table class="wb-props-table"><thead><tr>'
            '<th>Severity</th><th>Problem</th><th>Details</th><th>Location</th>'
            '</tr></thead><tbody>',
          );
          for (final issue in ruleProblems) {
            final severityCls = switch (issue.type) {
              LinterType.error => 'wb-pill-error',
              LinterType.warning => 'wb-pill-warn',
              LinterType.info => 'wb-pill-start',
            };
            final desc = describeParser(issue.parser);
            final locs = findTerminalTokensInRule(
              editorText,
              name,
              desc,
              definitions: defs,
            );
            final locCell = locs.isNotEmpty
                ? locationChips(locs)
                : '<code class="wb-props-opt-code">${escapeHtmlText(desc)}</code>';
            out.writeln(
              '<tr>'
              '<td><span class="wb-pill $severityCls">'
              '${escapeHtmlText(issue.type.name)}</span></td>'
              '<td><strong>${escapeHtmlText(issue.title)}</strong></td>'
              '<td class="wb-props-desc">${escapeHtmlText(issue.description)}</td>'
              '<td>$locCell</td>'
              '</tr>',
            );
          }
          out.writeln('</tbody></table>');
        }

      case 'opt':
        if (opt == null || (ruleDiff == null && ruleChanges.isEmpty)) {
          out.writeln(
            '<p class="wb-muted wb-rule-props-empty">'
            'No optimizations for <code>${escapeHtmlText(name)}</code> — '
            'rule is already optimal.</p>',
          );
        } else {
          if (ruleDiff != null) {
            final status = ruleDiff.beforeRule == null
                ? 'deduplicated'
                : ruleDiff.afterRule == null
                ? 'inlined / removed'
                : 'simplified';
            final beforeText = ruleDiff.beforePeg.isEmpty
                ? '—'
                : ruleDiff.beforePeg.replaceAll('\n', ' ');
            final afterText = ruleDiff.afterPeg.isEmpty
                ? '—'
                : ruleDiff.afterPeg.replaceAll('\n', ' ');
            out.writeln(
              '<div class="wb-props-opt-bar">'
              '<span class="wb-pill wb-pill-ok">$status</span>'
              '<span class="wb-props-opt-summary" '
              'title="${escapeHtmlAttr('$beforeText → $afterText')}">'
              '${escapeHtmlText('$beforeText → $afterText')}</span>'
              '<button type="button" class="button button-outline button-sm" '
              'data-opt-apply="${escapeHtmlAttr(name)}">'
              'Apply to ${escapeHtmlText(name)}</button>'
              '</div>',
            );
          }
          out.writeln(
            '<table class="wb-props-table"><thead><tr>'
            '<th>Before</th><th>After</th><th>Optimization</th>'
            '</tr></thead><tbody>',
          );
          if (ruleChanges.isNotEmpty) {
            for (final change in ruleChanges) {
              out.writeln(
                '<tr>'
                '<td><code class="wb-props-opt-code">'
                '${escapeHtmlText(change.beforeDescription)}</code></td>'
                '<td><code class="wb-props-opt-code">'
                '${escapeHtmlText(change.afterDescription)}</code></td>'
                '<td class="wb-props-desc">${escapeHtmlText(change.reason)}</td>'
                '</tr>',
              );
            }
          } else if (ruleDiff != null) {
            final reason = ruleDiff.reasons.isNotEmpty
                ? ruleDiff.reasons.join('; ')
                : 'Rule simplified by optimize()';
            out.writeln(
              '<tr>'
              '<td><code class="wb-props-opt-code">'
              '${escapeHtmlText(ruleDiff.beforePeg.isEmpty ? '—' : ruleDiff.beforePeg)}</code></td>'
              '<td><code class="wb-props-opt-code">'
              '${escapeHtmlText(ruleDiff.afterPeg.isEmpty ? '—' : ruleDiff.afterPeg)}</code></td>'
              '<td class="wb-props-desc">${escapeHtmlText(reason)}</td>'
              '</tr>',
            );
          }
          out.writeln('</tbody></table>');
        }

      case 'params':
        out.writeln(
          '<table class="wb-props-table"><thead><tr>'
          '<th class="wb-num">#</th><th>Parameter</th><th>Type</th>'
          '<th>Uses in ${escapeHtmlText(name)}</th><th>Context</th>'
          '</tr></thead><tbody>',
        );
        for (var i = 0; i < rule.parameters.length; i++) {
          final param = rule.parameters[i];
          final locs = findRuleReferencesInRule(
            editorText,
            name,
            param.name,
            definitions: defs,
          );
          out.writeln(
            '<tr>'
            '<td class="wb-num">${i + 1}</td>'
            '<td><span class="wb-term-pill">${escapeHtmlText(param.name)}</span></td>'
            '<td>${typeCell(param.type)}</td>'
            '<td>${locationChips(locs)}</td>'
            '<td>${snippetCell(locs.firstOrNull?.snippet)}</td>'
            '</tr>',
          );
        }
        out.writeln('</tbody></table>');

      case 'cycle':
        out.writeln(
          '<table class="wb-props-table"><thead><tr>'
          '<th>Production</th><th>Role</th><th>Definition</th><th>Context</th>'
          '</tr></thead><tbody>',
        );
        for (final item in cycleItems) {
          final exists = compiled.model.ruleByName(item) != null;
          final def = defByName[item];
          final prodCell = exists
              ? '<button type="button" class="wb-props-rule-btn'
                    '${item == name ? ' wb-term-pill-self' : ''}" '
                    'data-rule="${escapeHtmlAttr(item)}" '
                    'title="Jump to ${escapeHtmlAttr(item)}">'
                    '${escapeHtmlText(item)}</button>'
              : '<span class="wb-term-pill wb-term-pill-undef">'
                    '${escapeHtmlText(item)}</span>';
          final roleCell = item == name
              ? '<span class="wb-pill wb-pill-cycle">current</span>'
              : '<span class="wb-pill wb-pill-cycle">cycle member</span>';
          var defCell = '<span class="wb-muted">–</span>';
          String? defSnippet;
          if (def != null) {
            final lineStart = def.offset <= 0
                ? 0
                : editorText.lastIndexOf('\n', def.offset - 1) + 1;
            final rawEnd = editorText.indexOf('\n', def.offset);
            var lineEnd = rawEnd < 0 ? editorText.length : rawEnd;
            if (lineEnd > lineStart &&
                editorText.codeUnitAt(lineEnd - 1) == 13) {
              lineEnd--;
            }
            defSnippet = editorText.substring(lineStart, lineEnd).trim();
            final label = 'L${def.line + 1}';
            defCell =
                '<button type="button" class="wb-loc-btn" '
                'data-editor-start="${def.offset}" '
                'data-editor-end="${def.offset + item.length}" '
                'data-editor-line="${def.line}" '
                'data-jump-rule="${escapeHtmlAttr(item)}" '
                'title="${escapeHtmlAttr('Jump to $item $label')}">'
                '$label</button>';
          }
          out.writeln(
            '<tr>'
            '<td>$prodCell</td>'
            '<td>$roleCell</td>'
            '<td>$defCell</td>'
            '<td>${snippetCell(defSnippet)}</td>'
            '</tr>',
          );
        }
        out.writeln('</tbody></table>');
    }

    _rulePropsBody.innerHTML = out.toString().toJS;
    if (switchedRule || !preserveScroll) _rulePropsBody.scrollTop = 0;
  }

  void _renderLinter() {
    final compiled = _compiled;
    if (compiled == null) return;
    final errors = compiled.lintIssues
        .where((i) => i.type == LinterType.error)
        .length;
    final warnings = compiled.lintIssues
        .where((i) => i.type == LinterType.warning)
        .length;
    final includeInfo =
        _lintFilterInfo.checked || compiled.hasComputedInfoLints;
    final allIssues = includeInfo
        ? compiled.allLintIssues
        : compiled.lintIssues;
    final infos = includeInfo ? compiled.infoLintIssues.length : 0;
    final infoSummary = includeInfo ? ', $infos info' : ' (info lazy)';
    _lintSummary.textContent = '$errors error, $warnings warn$infoSummary';

    final visible = [
      for (final issue in allIssues)
        if ((issue.type == LinterType.error && _lintFilterError.checked) ||
            (issue.type == LinterType.warning && _lintFilterWarning.checked) ||
            (issue.type == LinterType.info && _lintFilterInfo.checked))
          issue,
    ];
    if (visible.isEmpty) {
      final totalHidden = allIssues.length;
      final msg = totalHidden == 0
          ? '<p class="wb-trace-ok"><strong>No problems found.</strong></p>'
          : '<p class="wb-muted">No problems match the active severity filter '
                '($totalHidden hidden).</p>';
      _linterOutput.innerHTML = msg.toJS;
      return;
    }
    final out = StringBuffer();
    for (final issue in visible) {
      final cls = switch (issue.type) {
        LinterType.error => 'wb-lint-error',
        LinterType.warning => 'wb-lint-warning',
        LinterType.info => 'wb-lint-info',
      };
      final owner = compiled.owningRuleOf(issue.parser);
      out.writeln(
        '<div class="wb-lint-item $cls"${owner != null ? ' data-owner="${escapeHtmlAttr(owner)}"' : ''}>'
        '<div class="wb-lint-title">[${escapeHtmlText(issue.type.name.toUpperCase())}] '
        '${escapeHtmlText(issue.title)}'
        '${owner != null ? ' — <code>${escapeHtmlText(owner)}</code>' : ''}</div>'
        '<div class="wb-lint-desc">${escapeHtmlText(issue.description)}</div>'
        '</div>',
      );
    }
    _linterOutput.innerHTML = out.toString().toJS;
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
    _optBadge.className = 'wb-pill ${delta > 0 ? 'wb-pill-ok' : ''}';
    _optApplyBtn.disabled = diffs.isEmpty;

    if (diffs.isEmpty) {
      _optimizerOutput.innerHTML =
          '<p class="wb-trace-ok"><strong>Grammar is already optimal!</strong> '
                  'No rule bodies changed (${opt.beforeNodeCount} → ${opt.afterNodeCount} nodes).</p>'
              .toJS;
      return;
    }

    // Emit the shared railroad SVG <style> once instead of duplicating it per card.
    final out = StringBuffer()..writeln('<style>$railroadSvgStyles</style>');
    for (final diff in diffs) {
      final status = diff.beforeRule == null
          ? 'deduplicated'
          : diff.afterRule == null
          ? 'inlined / removed'
          : 'simplified';
      final beforeRr = diff.beforeRule == null
          ? '<span class="wb-muted">—</span>'
          : renderRuleRailroadSvg(diff.beforeRule!, includeStyles: false);
      final afterRr = diff.afterRule == null
          ? '<span class="wb-muted">—</span>'
          : renderRuleRailroadSvg(diff.afterRule!, includeStyles: false);
      final reasonsHtml = diff.reasons.isEmpty
          ? ''
          : '<ul class="wb-opt-reasons">'
                '${diff.reasons.map((r) => '<li>${escapeHtmlText(r)}</li>').join()}'
                '</ul>';
      out.writeln(
        '<div class="wb-opt-card wb-opt-card-changed">'
        '<div class="wb-opt-card-header">'
        '<button type="button" class="wb-rule-link" data-rule="${escapeHtmlAttr(diff.ruleName)}">'
        '${escapeHtmlText(diff.ruleName)}</button>'
        '<span class="wb-opt-card-actions">'
        '<span class="wb-pill wb-pill-ok">$status</span>'
        '<button type="button" class="button button-outline button-sm" '
        'data-opt-apply="${escapeHtmlAttr(diff.ruleName)}">Apply</button>'
        '</span>'
        '</div>'
        '$reasonsHtml'
        '<div class="wb-opt-grid">'
        '<div class="wb-opt-col wb-opt-before">'
        '<h4>Before</h4>'
        '<pre>${escapeHtmlText(diff.beforePeg.isEmpty ? '—' : diff.beforePeg)}</pre>'
        '<div class="wb-opt-rr">$beforeRr</div>'
        '</div>'
        '<div class="wb-opt-col wb-opt-after">'
        '<h4>After</h4>'
        '<pre>${escapeHtmlText(diff.afterPeg.isEmpty ? '—' : diff.afterPeg)}</pre>'
        '<div class="wb-opt-rr">$afterRr</div>'
        '</div>'
        '</div>'
        '</div>',
      );
    }
    _optimizerOutput.innerHTML = out.toString().toJS;
  }

  void _renderExamples() {
    final compiled = _compiled;
    if (compiled == null) {
      _lastExamples = const [];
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
    _lastExamples = examples;
    _lastExamplesRule = ruleName;

    if (examples.isEmpty) {
      _examplesOutput.innerHTML =
          '<p class="wb-muted">Could not synthesize finite examples for '
                  '<code>${escapeHtmlText(ruleName)}</code> (rule may be uninhabited or blocked by lookahead).</p>'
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
        '<pre class="wb-example-pre">${escapeHtmlText(display)}</pre>'
        '</div>',
      );
    }
    _examplesOutput.innerHTML = out.toString().toJS;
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
          '<option value="${escapeHtmlAttr(rule.name)}">${escapeHtmlText(rule.name)}</option>',
    ].join().toJS;
    if (previous.isNotEmpty &&
        model.ruleByName(previous)?.parameters.isEmpty == true) {
      select.value = previous;
    } else {
      select.value = fallbackRule;
    }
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
    _patchRuleHitBadges();

    _pgStats.textContent =
        '${result.steps} steps · ${result.elapsedMicroseconds} µs';

    _playgroundViews.setResult(
      compiled: compiled,
      result: result,
      input: input,
      effectiveRule: effectiveRule,
      activeSubtab: _activePlaygroundSubtabName(),
    );
  }

  Future<void> _refreshExportModal() async {
    final model = _model;
    final dg = _depGraph;
    if (model == null || dg == null) return;
    final token = ++_exportRequestToken;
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
      _exportTextarea.value = 'Generating share URL…';
      try {
        final url = await buildShareUrl(
          name: _currentGrammarName,
          grammar: _grammarEditor.value,
          input: _pgInput.value,
        );
        if (token == _exportRequestToken && _exportKind == 'share') {
          _exportTextarea.value = url;
        }
      } on Object catch (e) {
        if (token == _exportRequestToken) {
          _exportTextarea.value = 'Failed to build share URL: $e';
        }
      }
      return;
    }

    final targetModel = useOptimized
        ? (_ensureOptimization()?.optimizedModel ?? model)
        : model;

    try {
      final output = await exportGrammarAsync(
        kind: _exportKind,
        model: model,
        targetModel: targetModel,
        depGraph: dg,
        includeActions: includeActions,
        useOptimized: useOptimized,
        currentRailroadSvg: _currentRailroadSvg,
      );
      if (token == _exportRequestToken) {
        _exportTextarea.value = output;
      }
    } on Object catch (error) {
      if (token == _exportRequestToken) {
        _exportTextarea.value = 'Export failed: $error';
      }
    }
  }

  Future<bool> _tryLoadFromHash() async {
    final payload = await decodeShareHash(window.location.hash);
    if (payload == null) return false;
    _setGrammarIdentity(null);
    if (payload.name != null) {
      _currentGrammarName = payload.name!;
    }
    _grammarEditor.value = payload.grammar;
    _pgInput.value = payload.input;
    _compileFromEditor(name: _currentGrammarName);
    return true;
  }

  Future<void> _copyText(String text, String toastMessage) async {
    try {
      await window.navigator.clipboard.writeText(text).toDart;
      _showToast(toastMessage);
    } on Object {
      _showToast('Clipboard write blocked by browser');
    }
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
