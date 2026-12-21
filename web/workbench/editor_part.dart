part of 'workbench.dart';

extension _WorkbenchEditor on _WorkbenchApp {
  List<PegToken> _tokensForEditor() {
    final text = _grammarEditor.value;
    if (_cachedTokensSource != text) {
      _cachedTokensSource = text;
      _cachedTokens = lexPeg(text);
    }
    return _cachedTokens;
  }

  List<PegRuleDefinition> _ruleDefinitionsForEditor() {
    final text = _grammarEditor.value;
    if (_cachedDefsSource != text) {
      _cachedDefsSource = text;
      _cachedRuleDefs = scanPegRuleDefinitions(
        text,
        tokens: _tokensForEditor(),
      );
    }
    return _cachedRuleDefs;
  }

  void _updateGutter() {
    final text = _grammarEditor.value;
    var lines = 1;
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x0A) lines++;
    }
    final markers = <int, String>{};
    final errLine = _syntaxErrorLocation?.line;
    if (errLine != null && errLine >= 1 && errLine <= lines) {
      markers[errLine] = 'error';
    } else {
      final compiled = _compiled;
      if (compiled != null) {
        for (final def in _ruleDefinitionsForEditor()) {
          final counts = compiled.ruleLintCounts(def.name);
          final lineNum = def.line + 1;
          if (counts.errors > 0) {
            markers[lineNum] = 'error';
          } else if (counts.warnings > 0 && markers[lineNum] != 'error') {
            markers[lineNum] = 'warn';
          }
        }
      }
    }
    final markerKeys = markers.keys.toList()..sort();
    final sigBuf = StringBuffer('$lines:');
    for (final k in markerKeys) {
      sigBuf.write('$k=${markers[k]},');
    }
    final sig = sigBuf.toString();
    if (sig != _lastGutterSignature) {
      _lastGutterSignature = sig;
      final buf = StringBuffer();
      for (var i = 1; i <= lines; i++) {
        final sev = markers[i];
        if (sev == 'error') {
          buf.write(
            '<div class="wb-gutter-line wb-gutter-error" data-line="$i" '
            'title="Error on line $i">$i</div>',
          );
        } else if (sev == 'warn') {
          buf.write(
            '<div class="wb-gutter-line wb-gutter-warn" data-line="$i" '
            'title="Warning on line $i">$i</div>',
          );
        } else {
          buf.write('<div class="wb-gutter-line" data-line="$i">$i</div>');
        }
      }
      _grammarGutter.innerHTML = buf.toString().toJS;
    }
    _grammarGutter.scrollTop = _grammarEditor.scrollTop;
  }

  void _updateCursorPositionStatus() {
    final pos = lineColumnAt(
      _grammarEditor.value,
      _grammarEditor.selectionStart,
    );
    _cursorPosStatus.textContent = 'Ln ${pos.line}, Col ${pos.column}';
  }

  void _toggleEditorLineComment() {
    _pushHistoryBeforeEdit();
    final edit = computeToggleLineCommentEdit(
      _grammarEditor.value,
      _grammarEditor.selectionStart,
      _grammarEditor.selectionEnd,
    );
    _grammarEditor.value = edit.text;
    _grammarEditor.setSelectionRange(edit.selectionStart, edit.selectionEnd);
    _updateCursorPositionStatus();
    _scheduleEditorRecompileAfterEdit();
    _grammarEditor.focus();
  }

  void _addNewProductionRule() {
    final model = _model;
    final existing = {
      if (model != null)
        for (final r in model.rules) r.name,
    };
    var name = 'rule';
    var idx = 2;
    while (existing.contains(name)) {
      name = 'rule_$idx';
      idx++;
    }
    _pushHistoryBeforeEdit();
    final current = _grammarEditor.value;
    final sep = current.isEmpty
        ? ''
        : (current.endsWith('\n\n')
              ? ''
              : (current.endsWith('\n') ? '\n' : '\n\n'));
    _grammarEditor.value = '$current$sep$name = \'todo\'\n';
    _selectedRule = name;
    _updateHighlightImmediate();
    _compileFromEditor();
    _pushHistorySnapshot();
    _autoSave();
    _startRenameSelectedRule();
  }

  void _openFindBar({required bool showReplace}) {
    _editorFindBar.hidden = false.toJS;
    if (showReplace) {
      _editorReplaceRow.hidden = false.toJS;
      _editorReplaceToggleBtn.setAttribute('aria-pressed', 'true');
    }
    final selStart = _grammarEditor.selectionStart;
    final selEnd = _grammarEditor.selectionEnd;
    if (selEnd > selStart) {
      final selected = _grammarEditor.value.substring(selStart, selEnd);
      if (!selected.contains('\n') && selected.length <= 120) {
        _editorFindInput.value = selected;
      }
    }
    _refreshFindMatches(jumpNearest: false);
    _editorFindInput.focus();
    _editorFindInput.select();
  }

  void _closeFindBar() {
    _editorFindBar.hidden = true.toJS;
    _grammarEditor.focus();
  }

  void _refreshFindMatches({bool jumpNearest = true}) {
    final query = _editorFindInput.value;
    _findMatches = findTextMatches(
      _grammarEditor.value,
      query,
      caseSensitive: _findCaseSensitive,
    );
    if (query.isEmpty) {
      _findActiveIndex = -1;
      _editorFindCount.textContent = '';
      return;
    }
    if (_findMatches.isEmpty) {
      _findActiveIndex = -1;
      _editorFindCount.textContent = '0 results';
      return;
    }
    final caret = _grammarEditor.selectionStart;
    if (jumpNearest || _findActiveIndex < 0) {
      var idx = _findMatches.indexWhere((m) => m.start >= caret);
      if (idx < 0) idx = 0;
      _findActiveIndex = idx;
      if (jumpNearest) {
        _selectFindMatch(idx, focusEditor: false);
      }
    } else if (_findActiveIndex >= _findMatches.length) {
      _findActiveIndex = _findMatches.length - 1;
    }
    _editorFindCount.textContent =
        '${_findActiveIndex + 1}/${_findMatches.length}';
  }

  void _selectFindMatch(int index, {bool focusEditor = false}) {
    if (_findMatches.isEmpty) return;
    _findActiveIndex =
        ((index % _findMatches.length) + _findMatches.length) %
        _findMatches.length;
    final match = _findMatches[_findActiveIndex];
    _editorFindCount.textContent =
        '${_findActiveIndex + 1}/${_findMatches.length}';
    final line = lineColumnAt(_grammarEditor.value, match.start).line - 1;
    _grammarEditor.setSelectionRange(match.start, match.end);
    _scrollEditorToLine(line);
    _updateCursorPositionStatus();
    if (focusEditor) _grammarEditor.focus();
  }

  void _replaceCurrentMatch() {
    if (_findMatches.isEmpty) {
      _refreshFindMatches(jumpNearest: true);
      return;
    }
    if (_findActiveIndex < 0 || _findActiveIndex >= _findMatches.length) {
      _selectFindMatch(0);
      return;
    }
    final match = _findMatches[_findActiveIndex];
    final text = _grammarEditor.value;
    final replacement = _editorReplaceInput.value;
    final expected = text.substring(match.start, match.end);
    final query = _editorFindInput.value;
    final stillMatches = _findCaseSensitive
        ? expected == query
        : expected.toLowerCase() == query.toLowerCase();
    if (!stillMatches) {
      _refreshFindMatches(jumpNearest: true);
      return;
    }
    _pushHistoryBeforeEdit();
    _grammarEditor.value =
        '${text.substring(0, match.start)}$replacement${text.substring(match.end)}';
    _grammarEditor.setSelectionRange(
      match.start,
      match.start + replacement.length,
    );
    _updateHighlightImmediate();
    _compileFromEditor();
    _pushHistorySnapshot();
    _autoSave();
    _refreshFindMatches(jumpNearest: true);
  }

  void _replaceAllMatches() {
    final query = _editorFindInput.value;
    if (query.isEmpty) return;
    final text = _grammarEditor.value;
    final matches = findTextMatches(
      text,
      query,
      caseSensitive: _findCaseSensitive,
    );
    if (matches.isEmpty) return;
    final replacement = _editorReplaceInput.value;
    final buf = StringBuffer();
    var cursor = 0;
    for (final m in matches) {
      buf.write(text.substring(cursor, m.start));
      buf.write(replacement);
      cursor = m.end;
    }
    buf.write(text.substring(cursor));
    _pushHistoryBeforeEdit();
    _grammarEditor.value = buf.toString();
    _updateHighlightImmediate();
    _compileFromEditor();
    _pushHistorySnapshot();
    _autoSave();
    _refreshFindMatches(jumpNearest: false);
    _showToast(
      'Replaced ${matches.length} occurrence${matches.length == 1 ? '' : 's'}',
    );
  }

  void _wireFindBarEvents() {
    _editorFindInput.onInput.listen(
      (_) => _refreshFindMatches(jumpNearest: true),
    );
    _editorFindInput.addEventListener(
      'keydown',
      ((Event raw) {
        final e = raw as KeyboardEvent;
        if (e.key == 'Enter') {
          e.preventDefault();
          _selectFindMatch(_findActiveIndex + (e.shiftKey ? -1 : 1));
        } else if (e.key == 'Escape') {
          e.preventDefault();
          _closeFindBar();
        }
      }).toJS,
    );
    _editorReplaceInput.addEventListener(
      'keydown',
      ((Event raw) {
        final e = raw as KeyboardEvent;
        if (e.key == 'Enter') {
          e.preventDefault();
          if (e.shiftKey) {
            _replaceAllMatches();
          } else {
            _replaceCurrentMatch();
          }
        } else if (e.key == 'Escape') {
          e.preventDefault();
          _closeFindBar();
        }
      }).toJS,
    );
    _editorFindCaseBtn.onClick.listen((_) {
      _findCaseSensitive = !_findCaseSensitive;
      _editorFindCaseBtn.setAttribute(
        'aria-pressed',
        _findCaseSensitive ? 'true' : 'false',
      );
      _refreshFindMatches(jumpNearest: true);
    });
    _editorFindPrevBtn.onClick.listen(
      (_) => _selectFindMatch(_findActiveIndex - 1),
    );
    _editorFindNextBtn.onClick.listen(
      (_) => _selectFindMatch(_findActiveIndex + 1),
    );
    _editorReplaceToggleBtn.onClick.listen((_) {
      final show = _editorReplaceRow.hasAttribute('hidden');
      _editorReplaceRow.hidden = (!show).toJS;
      _editorReplaceToggleBtn.setAttribute(
        'aria-pressed',
        show ? 'true' : 'false',
      );
      if (show) _editorReplaceInput.focus();
    });
    _editorFindCloseBtn.onClick.listen((_) => _closeFindBar());
    _editorReplaceOneBtn.onClick.listen((_) => _replaceCurrentMatch());
    _editorReplaceAllBtn.onClick.listen((_) => _replaceAllMatches());

    _grammarGutter.onClick.listen((event) {
      final lineEl = (event.target as Element?)?.closest('[data-line]');
      final lineNum = int.tryParse(lineEl?.getAttribute('data-line') ?? '');
      if (lineNum == null) return;
      if (_syntaxErrorLocation?.line == lineNum) {
        _jumpToSyntaxError();
        return;
      }
      final def = _ruleDefinitionsForEditor()
          .where((d) => d.line + 1 == lineNum)
          .firstOrNull;
      if (def != null) {
        _selectRule(def.name, revealInEditor: true, focusEditorRule: true);
      }
    });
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

  void _syncEditorOverlay(HTMLTextAreaElement input, HTMLElement highlight) {
    final sbW = input.offsetWidth - input.clientWidth;
    final sbH = input.offsetHeight - input.clientHeight;
    highlight.style.width = sbW > 0 ? '${input.clientWidth}px' : '';
    highlight.style.height = sbH > 0 ? '${input.clientHeight}px' : '';
    highlight.scrollTop = input.scrollTop;
    highlight.scrollLeft = input.scrollLeft;
  }

  void _updateHighlightImmediate() {
    final text = _grammarEditor.value;
    if (text != _lastHighlightedSource ||
        _selectedRule != _lastHighlightedRule) {
      _lastHighlightedSource = text;
      _lastHighlightedRule = _selectedRule;
      final tokens = _tokensForEditor();
      final tail = text.endsWith('\n') ? ' ' : '';
      _grammarHighlight.innerHTML =
          '${highlightPegHtml(text, selectedRule: _selectedRule, tokens: tokens)}$tail'
              .toJS;
    }
    _updateGutter();
    _syncEditorOverlay(_grammarEditor, _grammarHighlight);
  }

  void _syncHighlightSelectedRule(String? oldRule, String? newRule) {
    if (oldRule == newRule) return;
    _lastHighlightedRule = newRule;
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

  void _handleEditorKeydown(KeyboardEvent event) {
    if (event.metaKey || event.ctrlKey || event.altKey) return;
    if (event.key == 'Tab') {
      event.preventDefault();
      _pushHistoryBeforeEdit();
      final edit = computeTabIndentEdit(
        _grammarEditor.value,
        _grammarEditor.selectionStart,
        _grammarEditor.selectionEnd,
        outdent: event.shiftKey,
      );
      _grammarEditor.value = edit.text;
      _grammarEditor.setSelectionRange(edit.selectionStart, edit.selectionEnd);
      _scheduleEditorRecompileAfterEdit();
      return;
    }
    if (event.key == 'Enter' && !event.shiftKey) {
      final start = _grammarEditor.selectionStart;
      final end = _grammarEditor.selectionEnd;
      final edit = computeEnterIndentEdit(_grammarEditor.value, start, end);
      // Only intercept if the current line actually has leading whitespace.
      if (edit.caret - start > 1) {
        event.preventDefault();
        _pushHistoryBeforeEdit();
        _grammarEditor.value = edit.text;
        _grammarEditor.setSelectionRange(edit.caret, edit.caret);
        _scheduleEditorRecompileAfterEdit();
      }
    }
  }

  void _scheduleEditorRecompileAfterEdit() {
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
  }

  void _jumpToSyntaxError() {
    final loc = _syntaxErrorLocation;
    if (loc == null) return;
    final text = _grammarEditor.value;
    var offset = 0;
    var currentLine = 1;
    while (currentLine < loc.line && offset < text.length) {
      final nl = text.indexOf('\n', offset);
      if (nl < 0) {
        offset = text.length;
        break;
      }
      offset = nl + 1;
      currentLine++;
    }
    final target = (offset + (loc.column - 1)).clamp(0, text.length);
    _jumpToEditorSpan(target, target, loc.line - 1);
  }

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

  void _scrollEditorToLine(int line) {
    const lineHeight = 20.0;
    final target = (line * lineHeight - _grammarEditor.clientHeight / 3).clamp(
      0.0,
      double.infinity,
    );
    _grammarEditor.scrollTop = target;
    _grammarHighlight.scrollTop = target;
    _grammarGutter.scrollTop = target;
  }

  void _revealRuleInEditor(String name, {bool focusRule = false}) {
    for (final def in _ruleDefinitionsForEditor()) {
      if (def.name == name) {
        _scrollEditorToLine(def.line);
        if (focusRule) {
          _grammarEditor.focus();
          _grammarEditor.setSelectionRange(
            def.offset,
            def.offset + name.length,
          );
          _updateCursorPositionStatus();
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
    _scrollEditorToLine(line);
    _grammarEditor.focus();
    final maxLen = _grammarEditor.value.length;
    final s = start.clamp(0, maxLen);
    final e = end.clamp(s, maxLen);
    _grammarEditor.setSelectionRange(s, e);
    _updateCursorPositionStatus();
  }

  void _highlightTerminalInEditor(String ruleName, String terminalLabel) {
    final match = findTerminalTokensInRule(
      _grammarEditor.value,
      ruleName,
      terminalLabel,
      definitions: _ruleDefinitionsForEditor(),
      tokens: _tokensForEditor(),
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

  _UndoSnapshot _captureSnapshot() => _UndoSnapshot(
    grammar: _grammarEditor.value,
    input: _pgInput.value,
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
    _redoStack.clear();
    _updateUndoRedoButtons();
  }

  void _pushHistorySnapshot() {
    _undoCoalesceTimer?.cancel();
    final current = _captureSnapshot();
    if (_undoStack.isNotEmpty &&
        _undoStack.last.grammar == current.grammar &&
        _undoStack.last.input == current.input) {
      return;
    }
    _undoStack.add(current);
    if (_undoStack.length > _maxUndoEntries) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
    _updateUndoRedoButtons();
  }

  void _scheduleTypingHistoryCommit() {
    _undoCoalesceTimer?.cancel();
    _undoCoalesceTimer = Timer(const Duration(milliseconds: 500), () {
      _pushHistorySnapshot();
    });
  }

  void _updateUndoRedoButtons() {
    final canUndo =
        _undoStack.length > 1 ||
        (_undoStack.isNotEmpty &&
            _undoStack.last.grammar != _grammarEditor.value);
    final canRedo = _redoStack.isNotEmpty;
    _undoBtn.disabled = !canUndo;
    _redoBtn.disabled = !canRedo;
    _editUndoBtn.disabled = !canUndo;
    _editRedoBtn.disabled = !canRedo;
  }

  void _applyHistorySnapshot(_UndoSnapshot snap) {
    _compileTimer?.cancel();
    _pgTimer?.cancel();
    _undoCoalesceTimer?.cancel();
    _grammarEditor.value = snap.grammar;
    _pgInput.value = snap.input;
    _selectedRule = snap.selectedRule;
    _updateHighlightImmediate();
    _compileFromEditor(name: _currentGrammarName);
    _autoSave();
    final maxLen = _grammarEditor.value.length;
    final start = snap.selectionStart.clamp(0, maxLen);
    final end = snap.selectionEnd.clamp(start, maxLen);
    _grammarEditor.setSelectionRange(start, end);
    _updateUndoRedoButtons();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    final current = _captureSnapshot();
    if (_undoStack.last.grammar != current.grammar) {
      _redoStack.add(current);
      _applyHistorySnapshot(_undoStack.last);
      return;
    }
    if (_undoStack.length <= 1) return;
    _redoStack.add(_undoStack.removeLast());
    _applyHistorySnapshot(_undoStack.last);
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    final current = _captureSnapshot();
    if (_undoStack.isEmpty || _undoStack.last.grammar != current.grammar) {
      _undoStack.add(current);
    }
    final next = _redoStack.removeLast();
    _undoStack.add(next);
    _applyHistorySnapshot(next);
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
    for (var i = 0; i < _testCases.length; i++) {
      final tc = _testCases[i];
      if (tc.ruleName == oldName) {
        _testCases[i] = GrammarTestCase(
          name: tc.name,
          input: tc.input,
          shouldPass: tc.shouldPass,
          ruleName: newName,
        );
      }
    }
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

  void _wireExtractDialog() {
    _extractConfirmBtn.onClick.listen((_) => _submitExtractProduction());
    _extractNameInput.addEventListener(
      'keydown',
      ((Event raw) {
        if ((raw as KeyboardEvent).key == 'Enter') {
          raw.preventDefault();
          _submitExtractProduction();
        }
      }).toJS,
    );
  }

  void _openExtractDialog() {
    final start = _grammarEditor.selectionStart;
    final end = _grammarEditor.selectionEnd;
    final selected = _grammarEditor.value.substring(start, end).trim();
    if (selected.isEmpty) {
      _showToast('Select a sub-expression in the editor to extract');
      return;
    }
    _pendingExtractRange = (start, end);
    _extractPreview.textContent = selected;
    _extractNameInput.value = '';
    _extractError.hidden = true.toJS;
    _extractDialog.showModal();
    _extractNameInput.focus();
  }

  void _submitExtractProduction() {
    final range = _pendingExtractRange;
    if (range == null) return;
    final newName = _extractNameInput.value.trim();
    try {
      final updated = extractProductionInPeg(
        _grammarEditor.value,
        range.$1,
        range.$2,
        newName,
      );
      _extractError.hidden = true.toJS;
      if (_extractDialog.open) _extractDialog.close();
      _pushHistoryBeforeEdit();
      _selectedRule = newName;
      _grammarEditor.value = updated;
      _updateHighlightImmediate();
      _compileFromEditor();
      _pushHistorySnapshot();
      _autoSave();
      _revealRuleInEditor(newName, focusRule: true);
      _showToast('Extracted production "$newName"');
    } on ArgumentError catch (e) {
      _extractError.hidden = false.toJS;
      _extractError.textContent =
          e.message?.toString() ?? 'Could not extract production.';
    }
  }
}
