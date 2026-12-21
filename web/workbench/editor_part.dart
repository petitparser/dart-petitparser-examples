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
      _cachedRuleDefs = scanPegRuleDefinitions(text);
    }
    return _cachedRuleDefs;
  }

  void _updateGutter() {
    final text = _grammarEditor.value;
    var lines = 1;
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x0A) lines++;
    }
    if (lines != _lastGutterLineCount) {
      _lastGutterLineCount = lines;
      final buf = StringBuffer();
      for (var i = 1; i <= lines; i++) {
        if (i > 1) buf.write('\n');
        buf.write(i);
      }
      _grammarGutter.textContent = buf.toString();
    }
    _grammarGutter.scrollTop = _grammarEditor.scrollTop;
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
    final text = _grammarEditor.value;
    if (text != _lastHighlightedSource ||
        _selectedRule != _lastHighlightedRule) {
      _lastHighlightedSource = text;
      _lastHighlightedRule = _selectedRule;
      final tokens = _tokensForEditor();
      _grammarHighlight.innerHTML =
          '${highlightPegHtml(text, selectedRule: _selectedRule, tokens: tokens)}\n'
              .toJS;
    }
    _updateGutter();
    _grammarHighlight.scrollTop = _grammarEditor.scrollTop;
    _grammarHighlight.scrollLeft = _grammarEditor.scrollLeft;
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

  void _revealRuleInEditor(String name, {bool focusRule = false}) {
    for (final def in _ruleDefinitionsForEditor()) {
      if (def.name == name) {
        const lineHeight = 20.0;
        final target = (def.line * lineHeight - _grammarEditor.clientHeight / 3)
            .clamp(0.0, double.infinity);
        _grammarEditor.scrollTop = target;
        _grammarHighlight.scrollTop = target;
        _grammarGutter.scrollTop = target;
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
    _grammarGutter.scrollTop = targetY;
    _grammarEditor.focus();
    final maxLen = _grammarEditor.value.length;
    final s = start.clamp(0, maxLen);
    final e = end.clamp(s, maxLen);
    _grammarEditor.setSelectionRange(s, e);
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
    grammarName: _currentGrammarName,
    savedName: _savedName,
    sourceKind: _sourceKind,
    selectedRule: _selectedRule,
    selectionStart: _grammarEditor.selectionStart,
    selectionEnd: _grammarEditor.selectionEnd,
    testCases: List<GrammarTestCase>.of(_testCases),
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
        _undoStack.last.input == current.input &&
        _undoStack.last.savedName == current.savedName &&
        _undoStack.last.grammarName == current.grammarName) {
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
    _setGrammarIdentity(
      snap.savedName,
      displayName: snap.grammarName,
      sourceKind: snap.sourceKind,
    );
    _grammarEditor.value = snap.grammar;
    _pgInput.value = snap.input;
    _testCases = List<GrammarTestCase>.of(snap.testCases);
    _testResults = {};
    _selectedRule = snap.selectedRule;
    _updateHighlightImmediate();
    _compileFromEditor(name: snap.grammarName);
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
