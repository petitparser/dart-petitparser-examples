import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';
import 'package:petitparser_examples/src/workbench/compiler.dart';
import 'package:petitparser_examples/src/workbench/diagnostics.dart';
import 'package:petitparser_examples/src/workbench/escaping.dart';
import 'package:web/web.dart';

import 'helpers.dart';
import 'icons.dart';

/// Manages lazy rendering and delegated events for the 6 Playground subtabs
/// (`result`, `trace`, `diagnose`, `profile`, `backtrack`, `progress`).
final class PlaygroundViews {
  new({
    required this.pgResult,
    required this.pgTrace,
    required this.pgDiagnose,
    required this.pgProfile,
    required this.pgBacktrack,
    required this.pgProgress,
    required this.onSelectRule,
    required this.onHighlightInputRange,
    required this.onActivateInspectorTab,
    required this.onActivateSubtab,
    required this.onToggleProfileBadges,
    this.onAddTestFromInput,
    required this.selectedRuleGetter,
  });

  final HTMLElement pgResult;
  final HTMLElement pgTrace;
  final HTMLElement pgDiagnose;
  final HTMLElement pgProfile;
  final HTMLElement pgBacktrack;
  final HTMLElement pgProgress;

  final void Function(String ruleName) onSelectRule;
  final void Function(int start, int stop) onHighlightInputRange;
  final void Function(String tabName) onActivateInspectorTab;
  final void Function(String subtabName) onActivateSubtab;
  final void Function(bool show) onToggleProfileBadges;
  final void Function()? onAddTestFromInput;
  final String? Function() selectedRuleGetter;

  CompiledGrammar? _compiled;
  PlaygroundResult? _result;
  String _input = '';
  String _effectiveRule = '';
  String _profileSortBy = 'time';
  bool showProfileBadges = true;
  bool _astTreeMode = true;
  String _traceFilterQuery = '';
  bool _traceFailuresOnly = false;
  Timer? _traceFilterTimer;

  final Set<String> _dirtySubtabs = {
    'result',
    'trace',
    'diagnose',
    'profile',
    'backtrack',
    'progress',
  };

  HTMLElement? _activeTraceRow;

  /// Wires container-level delegated event listeners once for all 6 subpanels.
  void wireDelegatedEvents() {
    pgResult.onClick.listen(_handleResultClick);
    pgTrace.onClick.listen(_handleTraceClick);
    pgTrace.onInput.listen(_handleTraceFilterInput);
    pgTrace.onChange.listen(_handleTraceFilterChange);
    pgDiagnose.onClick.listen(_handleDiagnoseClick);
    pgProfile.onClick.listen(_handleProfileClick);
    pgProfile.onChange.listen(_handleProfileChange);
    pgBacktrack.onClick.listen(_handleBacktrackClick);
    pgProgress.onClick.listen(_handleProgressClick);
  }

  /// Stores a fresh playground execution result, marks all subtabs dirty, and
  /// renders ONLY the currently active subtab.
  void setResult({
    required CompiledGrammar compiled,
    required PlaygroundResult result,
    required String input,
    required String effectiveRule,
    required String activeSubtab,
  }) {
    _compiled = compiled;
    _result = result;
    _input = input;
    _effectiveRule = effectiveRule;
    _activeTraceRow = null;
    _dirtySubtabs.addAll(const [
      'result',
      'trace',
      'diagnose',
      'profile',
      'backtrack',
      'progress',
    ]);
    renderSubtabIfDirty(activeSubtab);
  }

  /// Lazily renders [subtab] if it is marked dirty.
  void renderSubtabIfDirty(String subtab) {
    if (!_dirtySubtabs.remove(subtab)) return;
    final compiled = _compiled;
    final result = _result;
    if (compiled == null || result == null) return;
    switch (subtab) {
      case 'result':
        _renderResult(result, _input, _effectiveRule);
      case 'trace':
        _renderCollapsibleTrace(result);
      case 'diagnose':
        _renderDiagnose(compiled, result, _input);
      case 'profile':
        _renderProfile(result);
      case 'backtrack':
        _renderBacktrack(result, _input);
      case 'progress':
        _renderProgress(result, _input.length);
    }
    syncRuleHighlight();
  }

  /// Updates selected-rule highlight classes across already-rendered subtabs.
  void syncRuleHighlight() {
    final selected = selectedRuleGetter();
    if (!_dirtySubtabs.contains('trace')) {
      final traceRows = pgTrace.querySelectorAll('.wb-trace-row[data-rule]');
      for (var i = 0; i < traceRows.length; i++) {
        final row = traceRows.item(i) as HTMLElement;
        row.classList.toggle(
          'wb-trace-row-match',
          selected != null && row.getAttribute('data-rule') == selected,
        );
      }
    }
    final panels = [
      ('result', pgResult),
      ('diagnose', pgDiagnose),
      ('profile', pgProfile),
      ('backtrack', pgBacktrack),
    ];
    for (final (name, panel) in panels) {
      if (_dirtySubtabs.contains(name)) continue;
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

  void _handleResultClick(MouseEvent event) {
    final target = event.target as Element?;
    if (target == null) return;
    final viewBtn = target.closest('[data-result-view]');
    if (viewBtn != null) {
      final mode = viewBtn.getAttribute('data-result-view');
      final wantTree = mode == 'tree';
      if (_astTreeMode != wantTree) {
        _astTreeMode = wantTree;
        final result = _result;
        if (result != null) {
          _applyResultViewMode(result);
        }
      }
      return;
    }
    if (target.closest('#result-add-test-btn') != null) {
      onAddTestFromInput?.call();
      return;
    }
    if (target.closest('#result-expand-all') != null) {
      final nodes = pgResult.querySelectorAll('details.wb-ast-node');
      for (var i = 0; i < nodes.length; i++) {
        (nodes.item(i) as HTMLDetailsElement).open = true;
      }
      return;
    }
    if (target.closest('#result-collapse-all') != null) {
      final nodes = pgResult.querySelectorAll('details.wb-ast-node');
      for (var i = 0; i < nodes.length; i++) {
        (nodes.item(i) as HTMLDetailsElement).open = false;
      }
      return;
    }
    final ruleEl = target.closest('[data-rule]');
    if (ruleEl != null) {
      final rule = ruleEl.getAttribute('data-rule');
      if (rule != null) onSelectRule(rule);
      return;
    }
    final rangeEl = target.closest('[data-start][data-stop]');
    if (rangeEl != null) {
      final start = int.tryParse(rangeEl.getAttribute('data-start') ?? '');
      final stop = int.tryParse(rangeEl.getAttribute('data-stop') ?? '');
      if (start != null && stop != null) onHighlightInputRange(start, stop);
      return;
    }
    final posEl = target.closest('[data-pos]');
    if (posEl != null) {
      final pos = int.tryParse(posEl.getAttribute('data-pos') ?? '');
      if (pos != null) {
        onHighlightInputRange(pos, (pos + 1).clamp(0, _input.length));
      }
      return;
    }
    final tabEl = target.closest('[data-open-tab]');
    if (tabEl != null) {
      final tab = tabEl.getAttribute('data-open-tab');
      if (tab != null) {
        onActivateInspectorTab(tab);
        final compiled = _compiled;
        if (tab == 'linter' && compiled != null) {
          for (final issue in compiled.lintIssues) {
            if (issue.type == LinterType.error) {
              final owner = compiled.owningRuleOf(issue.parser);
              if (owner != null) onSelectRule(owner);
              break;
            }
          }
        }
      }
      return;
    }
    final subtabEl = target.closest('[data-open-subtab]');
    if (subtabEl != null) {
      final subtab = subtabEl.getAttribute('data-open-subtab');
      if (subtab != null) onActivateSubtab(subtab);
    }
  }

  void _handleTraceClick(MouseEvent event) {
    final target = event.target as Element?;
    if (target == null) return;

    if (target.closest('#trace-expand-all') != null) {
      final nodes = pgTrace.querySelectorAll('.wb-trace-node');
      for (var i = 0; i < nodes.length; i++) {
        final li = nodes.item(i) as HTMLElement;
        li.classList.remove('collapsed');
        final btn = li.querySelector(
          ':scope > .wb-trace-row > .wb-trace-toggle',
        );
        if (btn != null) {
          btn.setAttribute('aria-expanded', 'true');
        }
      }
      return;
    }

    if (target.closest('#trace-collapse-all') != null) {
      final nodes = pgTrace.querySelectorAll('.wb-trace-node');
      for (var i = 0; i < nodes.length; i++) {
        final li = nodes.item(i) as HTMLElement;
        if (li.querySelector(':scope > .wb-trace-children') == null) continue;
        li.classList.add('collapsed');
        final btn = li.querySelector(
          ':scope > .wb-trace-row > .wb-trace-toggle',
        );
        if (btn != null) {
          btn.setAttribute('aria-expanded', 'false');
        }
      }
      return;
    }

    final toggle = target.closest('.wb-trace-toggle');
    if (toggle != null) {
      event.stopPropagation();
      final li = toggle.closest('.wb-trace-node');
      if (li == null) return;
      final collapsed = li.classList.toggle('collapsed');
      toggle.setAttribute('aria-expanded', collapsed ? 'false' : 'true');
      return;
    }

    final row = target.closest('.wb-trace-row') as HTMLElement?;
    if (row == null) return;
    // O(1) active row switch instead of scanning every row.
    if (_activeTraceRow != row) {
      _activeTraceRow?.classList.remove('active');
      row.classList.add('active');
      _activeTraceRow = row;
    }
    final start = int.tryParse(row.getAttribute('data-start') ?? '');
    final stop = int.tryParse(row.getAttribute('data-stop') ?? '');
    final succeeded = row.getAttribute('data-ok') == '1';
    if (start != null && stop != null) {
      final end = stop == start && !succeeded
          ? (start + 1).clamp(0, _input.length)
          : stop;
      onHighlightInputRange(start, end);
    }
    final rule = row.getAttribute('data-rule');
    if (rule != null) onSelectRule(rule);
  }

  void _handleDiagnoseClick(MouseEvent event) {
    final target = event.target as Element?;
    if (target == null) return;
    final ruleLink = target.closest('.wb-rule-link[data-rule]');
    if (ruleLink != null) {
      event.stopPropagation();
      final pos = int.tryParse(ruleLink.getAttribute('data-pos') ?? '');
      if (pos != null) {
        onHighlightInputRange(pos, (pos + 1).clamp(0, _input.length));
      }
      final rule = ruleLink.getAttribute('data-rule');
      if (rule != null) onSelectRule(rule);
      return;
    }
    final posEl = target.closest('[data-pos]');
    if (posEl != null) {
      final pos = int.tryParse(posEl.getAttribute('data-pos') ?? '');
      if (pos != null) {
        onHighlightInputRange(pos, (pos + 1).clamp(0, _input.length));
      }
    }
  }

  void _handleProfileClick(MouseEvent event) {
    final target = event.target as Element?;
    if (target == null) return;
    final ruleEl = target.closest('[data-rule]');
    if (ruleEl != null) {
      final rule = ruleEl.getAttribute('data-rule');
      if (rule != null) onSelectRule(rule);
    }
  }

  void _handleProfileChange(Event event) {
    final target = event.target as Element?;
    if (target == null) return;
    if (target.id == 'prof-sort') {
      _profileSortBy = (target as HTMLSelectElement).value;
      final result = _result;
      if (result != null) _renderProfile(result);
    } else if (target.id == 'prof-badges') {
      showProfileBadges = (target as HTMLInputElement).checked;
      onToggleProfileBadges(showProfileBadges);
    }
  }

  void _handleBacktrackClick(MouseEvent event) {
    final target = event.target as Element?;
    if (target == null) return;
    final el = target.closest('[data-start][data-stop], [data-pos]');
    if (el == null) return;
    final start = int.tryParse(el.getAttribute('data-start') ?? '');
    final stop = int.tryParse(el.getAttribute('data-stop') ?? '');
    final pos = int.tryParse(el.getAttribute('data-pos') ?? '');
    final rule = el.getAttribute('data-rule');
    if (start != null && stop != null) {
      onHighlightInputRange(start, stop);
    } else if (pos != null) {
      onHighlightInputRange(pos, (pos + 1).clamp(0, _input.length));
    }
    if (rule != null) onSelectRule(rule);
  }

  void _handleProgressClick(MouseEvent event) {
    final target = event.target as Element?;
    if (target == null) return;
    final dot = target.closest('circle[data-pos]');
    if (dot == null) return;
    final pos = int.tryParse(dot.getAttribute('data-pos') ?? '');
    final rule = dot.getAttribute('data-rule');
    if (pos != null) {
      onHighlightInputRange(pos, (pos + 1).clamp(0, _input.length));
    }
    if (rule != null) onSelectRule(rule);
  }

  static const _maxResultDepth = 12;
  static const _maxResultNodes = 500;

  String _formatResultValueHtml(Object? value) {
    var nodes = 0;
    String format(Object? v, int depth) {
      if (nodes >= _maxResultNodes) {
        return '<span class="wb-muted">…</span>';
      }
      nodes++;
      if (v is Token) {
        return '<button type="button" class="wb-result-token" '
            'data-start="${v.start}" data-stop="${v.stop}" '
            'title="Select input [${v.start}..${v.stop}]">'
            '${escapeHtmlText(v.toString())}</button>';
      }
      if (v is SeparatedList || v is List) {
        final items = v is SeparatedList ? v.sequential.toList() : v as List;
        if (depth >= _maxResultDepth) {
          return '<span class="wb-muted">[… ${items.length} item(s)]</span>';
        }
        final parts = <String>[];
        for (var i = 0; i < items.length; i++) {
          if (nodes >= _maxResultNodes) {
            final remaining = items.length - i;
            parts.add('<span class="wb-muted">… (+$remaining more)</span>');
            break;
          }
          parts.add(format(items[i], depth + 1));
        }
        return '[${parts.join(', ')}]';
      }
      return escapeHtmlText(v.toString());
    }

    return format(value, 0);
  }

  String _formatResultTreeHtml(Object? value) {
    var nodes = 0;
    String renderLeaf(Object? v) {
      if (v is Token) {
        return '<button type="button" class="wb-result-token" '
            'data-start="${v.start}" data-stop="${v.stop}" '
            'title="Select input [${v.start}..${v.stop}]">'
            '${escapeHtmlText(v.toString())}</button>';
      }
      return escapeHtmlText(v.toString());
    }

    String format(Object? v, int depth, String? indexPrefix) {
      final idxHtml = indexPrefix == null
          ? ''
          : '<span class="wb-ast-index">$indexPrefix</span>';
      if (nodes >= _maxResultNodes) {
        return '<div class="wb-ast-leaf">$idxHtml'
            '<span class="wb-muted">…</span></div>';
      }
      nodes++;
      if (v is SeparatedList || v is List) {
        final items = v is SeparatedList ? v.sequential.toList() : v as List;
        final kind = v is SeparatedList ? 'SeparatedList' : 'List';
        if (items.isEmpty) {
          return '<div class="wb-ast-leaf">$idxHtml'
              '<span class="wb-ast-type">$kind (0)</span> []</div>';
        }
        if (depth >= _maxResultDepth) {
          return '<div class="wb-ast-leaf">$idxHtml'
              '<span class="wb-ast-type">$kind (${items.length})</span> '
              '<span class="wb-muted">[…]</span></div>';
        }
        final openAttr = depth < 2 ? ' open' : '';
        final buf = StringBuffer()
          ..write('<details class="wb-ast-node"$openAttr>')
          ..write(
            '<summary class="wb-ast-summary">'
            '<span class="wb-tree-chevron" aria-hidden="true">$treeChevronSvg</span>'
            '$idxHtml'
            '<span class="wb-ast-type">$kind (${items.length})</span>'
            '</summary>',
          )
          ..write('<div class="wb-ast-children">');
        for (var i = 0; i < items.length; i++) {
          if (nodes >= _maxResultNodes) {
            final remaining = items.length - i;
            buf.write(
              '<div class="wb-ast-leaf"><span class="wb-muted">'
              '… (+$remaining more)</span></div>',
            );
            break;
          }
          buf.write(format(items[i], depth + 1, '[$i]'));
        }
        buf.write('</div></details>');
        return buf.toString();
      }
      return '<div class="wb-ast-leaf">$idxHtml${renderLeaf(v)}</div>';
    }

    return '<div class="wb-ast-tree">${format(value, 0, null)}</div>';
  }

  void _renderResult(
    PlaygroundResult result,
    String input,
    String effectiveRule,
  ) {
    if (result.succeeded) {
      final endPos = result.matchedPosition ?? input.length;
      final trailing = endPos < input.length
          ? ' <span class="wb-muted">(${input.length - endPos} trailing)</span>'
          : '';
      final isTreeCapable =
          result.value is List || result.value is SeparatedList;
      final hasExpandableNodes = switch (result.value) {
        final List list => list.isNotEmpty,
        final SeparatedList list => list.elements.isNotEmpty,
        _ => false,
      };
      final expandDisabledAttr = hasExpandableNodes ? '' : ' disabled';
      final treeActionsHtml =
          '<span class="wb-result-tree-actions"${_astTreeMode ? '' : ' hidden'}>'
          '<button type="button" class="wb-icon-action wb-icon-sm" '
          'id="result-expand-all" title="Expand all" aria-label="Expand all"'
          '$expandDisabledAttr>$expandAllIconSvg</button>'
          '<button type="button" class="wb-icon-action wb-icon-sm" '
          'id="result-collapse-all" title="Collapse all" aria-label="Collapse all"'
          '$expandDisabledAttr>$collapseAllIconSvg</button>'
          '<span class="wb-toolbar-sep" aria-hidden="true"></span>'
          '</span>';
      final addTestBtn = onAddTestFromInput == null
          ? ''
          : '<button type="button" class="wb-icon-action wb-icon-sm" '
                'id="result-add-test-btn" title="Save input as a test case" '
                'aria-label="Save input as a test case">$addTestIconSvg</button>';
      final toolbarHtml = isTreeCapable
          ? '<span class="wb-result-toolbar">'
                '$treeActionsHtml'
                '<span class="wb-icon-segmented" role="group" aria-label="Result view">'
                '<button type="button" class="wb-icon-action wb-icon-sm" '
                'id="result-view-tree" data-result-view="tree" '
                'aria-pressed="${_astTreeMode ? 'true' : 'false'}" '
                'title="Tree view" aria-label="Tree view">'
                '$treeViewIconSvg</button>'
                '<button type="button" class="wb-icon-action wb-icon-sm" '
                'id="result-view-raw" data-result-view="raw" '
                'aria-pressed="${_astTreeMode ? 'false' : 'true'}" '
                'title="Raw view" aria-label="Raw view">'
                '$rawViewIconSvg</button>'
                '</span>'
                '${addTestBtn.isEmpty ? '' : '<span class="wb-toolbar-sep" aria-hidden="true"></span>$addTestBtn'}'
                '</span>'
          : (addTestBtn.isEmpty
                ? ''
                : '<span class="wb-result-toolbar">$addTestBtn</span>');
      final bodyHtml = isTreeCapable && _astTreeMode
          ? _formatResultTreeHtml(result.value)
          : '<pre>${_formatResultValueHtml(result.value)}</pre>';
      pgResult.innerHTML =
          '<div class="wb-pg-toolbar wb-pg-header">'
                  '<span class="wb-trace-ok"><strong>Success</strong></span>'
                  '<button type="button" class="wb-rule-link" '
                  'data-rule="${escapeHtmlAttr(effectiveRule)}">'
                  '${escapeHtmlText(effectiveRule)}</button>'
                  '<button type="button" class="wb-span-link" '
                  'data-start="0" data-stop="$endPos" '
                  'title="Select matched input">[0..$endPos]</button>'
                  '$trailing'
                  '$toolbarHtml'
                  '</div>'
                  '<div class="wb-pg-scroll">$bodyHtml</div>'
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
          'Inspect in Problems</button>',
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
      final addTestBtn = onAddTestFromInput == null
          ? ''
          : '<span class="wb-result-toolbar">'
                '<button type="button" class="wb-icon-action wb-icon-sm" '
                'id="result-add-test-btn" title="Save input as a test case" '
                'aria-label="Save input as a test case">$addTestIconSvg</button>'
                '</span>';
      pgResult.innerHTML =
          '<div class="wb-pg-toolbar wb-pg-header">'
                  '<span class="wb-trace-fail"><strong>$kindLabel</strong></span>'
                  '<button type="button" class="wb-rule-link" '
                  'data-rule="${escapeHtmlAttr(effectiveRule)}">'
                  '${escapeHtmlText(effectiveRule)}</button>'
                  '$locBtn'
                  '$actions'
                  '$addTestBtn'
                  '</div>'
                  '<div class="wb-pg-scroll"><pre>${escapeHtmlText(result.failureMessage ?? '')}</pre></div>'
              .toJS;
    }
  }

  /// Switches the Result pane between Tree and Raw views in place so the
  /// toolbar buttons retain DOM identity, focus, and tab order.
  void _applyResultViewMode(PlaygroundResult result) {
    final scroll = pgResult.querySelector('.wb-pg-scroll');
    final treeBtn = pgResult.querySelector('#result-view-tree');
    final rawBtn = pgResult.querySelector('#result-view-raw');
    if (scroll == null || treeBtn == null || rawBtn == null) {
      _renderResult(result, _input, _effectiveRule);
      syncRuleHighlight();
      return;
    }
    treeBtn.setAttribute('aria-pressed', _astTreeMode ? 'true' : 'false');
    rawBtn.setAttribute('aria-pressed', _astTreeMode ? 'false' : 'true');
    final treeActions =
        pgResult.querySelector('.wb-result-tree-actions') as HTMLElement?;
    if (treeActions != null) {
      treeActions.hidden = (!_astTreeMode).toJS;
    }
    scroll.innerHTML =
        (_astTreeMode
                ? _formatResultTreeHtml(result.value)
                : '<pre>${_formatResultValueHtml(result.value)}</pre>')
            .toJS;
    scroll.scrollTop = 0;
  }

  void _handleTraceFilterInput(Event event) {
    final target = event.target as Element?;
    if (target?.id == 'trace-filter-input') {
      _traceFilterQuery = (target as HTMLInputElement).value
          .trim()
          .toLowerCase();
      _traceFilterTimer?.cancel();
      _traceFilterTimer = Timer(
        const Duration(milliseconds: 100),
        _applyTraceFilter,
      );
    }
  }

  void _handleTraceFilterChange(Event event) {
    final target = event.target as Element?;
    if (target?.id == 'trace-failures-only') {
      _traceFailuresOnly = (target as HTMLInputElement).checked;
      _applyTraceFilter();
    }
  }

  void _applyTraceFilter() {
    final filtering = _traceFilterQuery.isNotEmpty || _traceFailuresOnly;
    final total = _result?.traceEntries.length ?? 0;
    var matchedCount = 0;

    bool visit(HTMLElement li) {
      final row = li.querySelector(':scope > .wb-trace-row') as HTMLElement?;
      final ok = row?.getAttribute('data-ok') == '1';
      final rowText = (row?.textContent ?? '').toLowerCase();
      final matchesSelf =
          (!_traceFailuresOnly || !ok) &&
          (_traceFilterQuery.isEmpty || rowText.contains(_traceFilterQuery));

      final childList = li.querySelector(':scope > .wb-trace-children');
      var anyChildVisible = false;
      if (childList != null) {
        final children = childList.querySelectorAll(':scope > .wb-trace-node');
        for (var i = 0; i < children.length; i++) {
          if (visit(children.item(i) as HTMLElement)) {
            anyChildVisible = true;
          }
        }
      }

      final visible = !filtering || matchesSelf || anyChildVisible;
      li.classList.toggle('wb-trace-hidden', !visible);
      li.classList.toggle('wb-trace-match-highlight', filtering && matchesSelf);
      if (filtering && anyChildVisible) {
        li.classList.remove('collapsed');
        final toggle = li.querySelector(
          ':scope > .wb-trace-row > .wb-trace-toggle',
        );
        if (toggle != null) {
          toggle.setAttribute('aria-expanded', 'true');
        }
      }
      if (matchesSelf) matchedCount++;
      return visible;
    }

    final tree = pgTrace.querySelector('.wb-trace-tree');
    if (tree != null) {
      final roots = tree.querySelectorAll(':scope > .wb-trace-node');
      for (var i = 0; i < roots.length; i++) {
        visit(roots.item(i) as HTMLElement);
      }
    }
    final countEl = pgTrace.querySelector('#trace-count');
    if (countEl != null) {
      countEl.textContent = filtering
          ? '$matchedCount / $total event(s)'
          : '$total event(s)';
    }
  }

  void _renderCollapsibleTrace(PlaygroundResult result) {
    _activeTraceRow = null;
    if (result.traceTree.isEmpty) {
      pgTrace.innerHTML = '<div class="wb-pg-scroll"><span class="wb-muted">No trace events captured.</span></div>'
          .toJS;
      return;
    }

    final selected = selectedRuleGetter();
    final hasBranches = result.traceTree.any((n) => n.children.isNotEmpty);
    final branchDisabledAttr = hasBranches ? '' : ' disabled';
    final out = StringBuffer()
      ..writeln(
        '<div class="wb-pg-toolbar wb-trace-toolbar">'
        '<input id="trace-filter-input" type="search" class="wb-trace-filter" '
        'placeholder="Filter trace…" value="${escapeHtmlAttr(_traceFilterQuery)}" '
        'aria-label="Filter trace events">'
        '<label class="checkbox-label wb-checkbox">'
        '<input id="trace-failures-only" type="checkbox"'
        '${_traceFailuresOnly ? ' checked' : ''}> Failures only</label>'
        '<span id="trace-count" class="wb-muted">${result.traceEntries.length} event(s)</span>'
        '<span class="wb-trace-actions">'
        '<button type="button" class="wb-icon-action wb-icon-sm" '
        'id="trace-expand-all" title="Expand all" aria-label="Expand all"'
        '$branchDisabledAttr>$expandAllIconSvg</button>'
        '<button type="button" class="wb-icon-action wb-icon-sm" '
        'id="trace-collapse-all" title="Collapse all" aria-label="Collapse all"'
        '$branchDisabledAttr>$collapseAllIconSvg</button>'
        '</span>'
        '</div>'
        '<div class="wb-pg-scroll wb-pg-scroll-tight">',
      )
      ..writeln('<ul class="wb-trace-tree">');

    void writeNode(TraceNode node) {
      final hasChildren = node.children.isNotEmpty;
      final cls = node.succeeded ? 'wb-trace-ok' : 'wb-trace-fail';
      final detail = node.succeeded
          ? (node.valuePreview ?? '')
          : (node.message ?? 'failed');
      final isRuleMatch = node.isRule && node.label == selected;
      final ruleAttr = node.isRule
          ? ' data-rule="${escapeHtmlAttr(node.label)}"'
          : '';
      final toggleHtml = hasChildren
          ? '<button type="button" class="wb-trace-toggle" aria-expanded="true" title="Toggle subtree">'
                '<span class="wb-tree-chevron" aria-hidden="true">$treeChevronSvg</span></button>'
          : '<span class="wb-trace-leaf-pad"></span>';
      out.writeln('<li class="wb-trace-node">');
      out.writeln(
        '<div class="wb-trace-row${isRuleMatch ? ' wb-trace-row-match' : ''}" '
        'data-start="${node.start}" data-stop="${node.stop}" '
        'data-ok="${node.succeeded ? '1' : '0'}"$ruleAttr>$toggleHtml'
        '<span class="wb-trace-text">'
        '<span class="$cls">${node.succeeded ? '✓' : '✗'} ${escapeHtmlText(node.label)}</span> '
        '<span class="wb-trace-span">[${node.start}..${node.stop}]</span> '
        '${escapeHtmlText(detail)}</span></div>',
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
    out.writeln('</div>');
    pgTrace.innerHTML = out.toString().toJS;
    if (_traceFilterQuery.isNotEmpty || _traceFailuresOnly) {
      _applyTraceFilter();
    }
  }

  void _renderDiagnose(
    CompiledGrammar compiled,
    PlaygroundResult result,
    String input,
  ) {
    if (result.succeeded) {
      pgDiagnose.innerHTML =
          '<div class="wb-pg-toolbar">'
                  '<span class="wb-trace-ok"><strong>No failure</strong></span>'
                  '</div>'
                  '<div class="wb-pg-scroll">'
                  '<span class="wb-trace-ok">Input parsed cleanly.</span>'
                  '</div>'
              .toJS;
    } else if (result.diagnoseEntries.isEmpty) {
      pgDiagnose.innerHTML =
          '<div class="wb-pg-toolbar">'
                  '<span class="wb-trace-fail"><strong>Failure</strong></span>'
                  '</div>'
                  '<div class="wb-pg-scroll">'
                  '<span class="wb-muted">${escapeHtmlText(result.failureMessage ?? 'No detailed diagnostics available.')}</span>'
                  '</div>'
              .toJS;
    } else {
      final selected = selectedRuleGetter();
      final pos = result.diagnoseEntries.first.position.clamp(0, input.length);
      final out = StringBuffer()
        ..write(
          '<div class="wb-pg-toolbar">'
          '<span><strong>${result.diagnoseEntries.length}</strong> failure(s) · '
          'Farthest at offset <strong>$pos</strong></span>'
          '</div>'
          '<div class="wb-pg-scroll">',
        );
      final before = escapeHtmlText(input.substring(0, pos));
      final after = escapeHtmlText(input.substring(pos));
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
                final activeCls = frame == selected ? ' active' : '';
                return '<button type="button" class="wb-rule-link$activeCls" '
                    'data-rule="${escapeHtmlAttr(frame)}" '
                    'data-pos="${d.position}">${escapeHtmlText(frame)}</button>';
              }
              return '<span class="wb-muted">${escapeHtmlText(frame)}</span>';
            })
            .join('<span class="wb-muted">›</span>');
        out.write(
          '<div class="wb-diag-card">'
          '<div class="wb-diag-header" data-pos="${d.position}" '
          'title="Jump to input position ${d.position}">'
          '<strong>${d.line}:${d.column}: ${escapeHtmlText(d.message)}</strong>'
          '</div>'
          '<div class="wb-diag-stack">$stackHtml</div>'
          '</div>',
        );
      }
      out.write('</div>');
      pgDiagnose.innerHTML = out.toString().toJS;
    }
  }

  void _renderProfile(PlaygroundResult result) {
    if (result.profileEntries.isEmpty) {
      pgProfile.innerHTML = '<div class="wb-pg-scroll"><span class="wb-muted">No profile data captured.</span></div>'
          .toJS;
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
        '<div class="wb-pg-toolbar">'
        '<label class="wb-inline-label" for="prof-sort">Sort by</label>'
        '<select id="prof-sort" class="wb-select">'
        '<option value="time"${_profileSortBy == 'time' ? ' selected' : ''}>Elapsed (µs)</option>'
        '<option value="calls"${_profileSortBy == 'calls' ? ' selected' : ''}>Activations</option>'
        '</select>'
        '<label class="checkbox-label wb-checkbox"><input id="prof-badges" type="checkbox"${showProfileBadges ? ' checked' : ''}> '
        'Show hit badges in Productions</label>'
        '</div>'
        '<div class="wb-pg-scroll wb-pg-scroll-flush">'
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
          ? '<button type="button" class="wb-rule-link" data-rule="${escapeHtmlAttr(entry.label)}">${escapeHtmlText(entry.label)}</button>'
          : escapeHtmlText(entry.label);
      out.writeln(
        '<tr${entry.isRule ? ' data-rule="${escapeHtmlAttr(entry.label)}"' : ''}>'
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
    out.writeln('</tbody></table></div>');
    pgProfile.innerHTML = out.toString().toJS;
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

    final runs = input.isNotEmpty && result.positionHits.isNotEmpty
        ? coalesceBacktrackRuns(
            input,
            result.positionHits,
            maxPosHits,
            maxRuns: 256,
          )
        : const <BacktrackHeatRun>[];
    final peakReparses = maxPosHits > 1 ? maxPosHits - 1 : 0;
    final groupedNote = runs.isNotEmpty && input.length > runs.length
        ? ' · <span class="wb-muted">Grouped into ${runs.length} spans</span>'
        : '';
    final out = StringBuffer()
      ..writeln(
        '<div class="wb-pg-toolbar">'
        '<span><strong>$totalDuplicates</strong> redundant activation(s) · '
        '${peakReparses > 0 ? 'Peak re-parses: <strong>$peakReparses</strong> at offset <strong>$hottestPos</strong>' : 'No redundant re-parses'}'
        '$groupedNote</span>'
        '</div>'
        '<div class="wb-pg-scroll">',
      );

    if (runs.isNotEmpty) {
      out.writeln('<div class="wb-heat-strip">');
      for (final run in runs) {
        final heatCls = run.heatLevel == 0 ? '' : ' wb-heat-${run.heatLevel}';
        final isMulti = run.stop - run.start > 1;
        final runCls = isMulti ? ' wb-heat-cell-run' : '';
        final hitDesc = run.maxHits > 1
            ? 'peak ${run.maxHits - 1} redundant re-parse(s)'
            : (run.maxHits == 1 ? 'visited once' : 'unvisited');
        final spanLabel = isMulti
            ? 'Offsets [${run.start}..${run.stop}]'
            : 'Offset ${run.start}';
        out.write(
          '<button type="button" class="wb-heat-cell$heatCls$runCls" '
          'data-start="${run.start}" data-stop="${run.stop}" '
          'data-pos="${run.start}" '
          'title="${escapeHtmlAttr('$spanLabel (${run.preview}): $hitDesc')}">'
          '${escapeHtmlText(run.preview)}</button>',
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
            ? '<button type="button" class="wb-rule-link" data-rule="${escapeHtmlAttr(entry.label)}">${escapeHtmlText(entry.label)}</button>'
            : escapeHtmlText(entry.label);
        out.writeln(
          '<tr data-pos="${entry.worstPosition}"'
          '${entry.isRule ? ' data-rule="${escapeHtmlAttr(entry.label)}"' : ''}>'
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

    out.writeln('</div>');
    pgBacktrack.innerHTML = out.toString().toJS;
  }

  void _renderProgress(PlaygroundResult result, int inputLength) {
    if (result.progressEntries.isEmpty) {
      pgProgress.innerHTML = '<div class="wb-pg-scroll"><span class="wb-muted">No progress events captured.</span></div>'
          .toJS;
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
    pgProgress.innerHTML =
        '<div class="wb-pg-toolbar">'
                '<span><strong>${result.progressEntries.length}</strong> activations · '
                'Peak pos: <strong>$peak/$inputLength</strong> · '
                'Backtrack drops: <strong class="${backtracks > 0 ? 'wb-trace-fail' : 'wb-trace-ok'}">$backtracks</strong></span>'
                '</div>'
                '<div class="wb-pg-scroll"><div class="wb-progress-chart">$svg</div></div>'
            .toJS;
  }
}
