part of 'workbench.dart';

extension _WorkbenchMenus on _WorkbenchApp {
  void _applyPlatformShortcuts() {
    final isMac = _isMacPlatform();
    final kbds = document.querySelectorAll('kbd[data-kbd-mac][data-kbd-win]');
    for (var i = 0; i < kbds.length; i++) {
      final el = kbds.item(i) as HTMLElement;
      el.textContent = isMac
          ? (el.getAttribute('data-kbd-mac') ?? el.textContent)
          : (el.getAttribute('data-kbd-win') ?? el.textContent);
    }
    _undoBtn.title = isMac ? 'Undo (⌘Z)' : 'Undo (Ctrl+Z)';
    _redoBtn.title = isMac ? 'Redo (⇧⌘Z)' : 'Redo (Ctrl+Y)';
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

  void _updateEditMenuState() {
    _updateUndoRedoButtons();
    final selected = _selectedRule;
    final model = _model;
    final rule = selected == null || model == null
        ? null
        : model.ruleByName(selected);
    _editRenameBtn.disabled = rule == null;
    final renameLabel = _editRenameBtn.querySelector('span');
    if (renameLabel != null) {
      renameLabel.textContent = rule != null
          ? 'Rename "$selected"'
          : 'Rename Production';
    }
    final canInline =
        rule != null &&
        selected != _compiled?.startRule &&
        rule.parameters.isEmpty;
    _editInlineBtn.disabled = !canInline;
    final inlineLabel = _editInlineBtn.querySelector('span');
    if (inlineLabel != null) {
      inlineLabel.textContent = canInline
          ? 'Inline "$selected"'
          : 'Inline Production';
    }
    _editExtractBtn.disabled =
        _grammarEditor.selectionEnd <= _grammarEditor.selectionStart;
    final unusedCount = _depGraph?.unreachableRules.length ?? 0;
    _editRemoveUnusedBtn.disabled = unusedCount == 0;
    _editRemoveUnusedBtn.textContent = unusedCount > 0
        ? 'Remove Unused ($unusedCount)'
        : 'Remove Unused Productions';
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
      beforeOpen: _updateEditMenuState,
    );
    _wireMenuKeyboard(
      _menuOpenPanel,
      _menuOpenBtn,
      isSubmenu: true,
      beforeOpen: _renderSavedList,
    );
    _wireMenuKeyboard(_menuExamplesPanel, _menuExamplesBtn, isSubmenu: true);
    _wireMenuKeyboard(_dgCopyMenuPanel, _dgCopyMenuBtn, isSubmenu: false);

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
            _updateEditMenuState,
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

    for (final plainItem in [
      _menuNewBtn,
      _menuDuplicateBtn,
      _menuImportBtn,
      _menuExportBtn,
    ]) {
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
      _rrScopeManualOverride = false;
      _pushHistoryBeforeEdit();
      writeActiveSavedName(null);
      _setGrammarIdentity(null, displayName: 'Untitled', sourceKind: 'new');
      _grammarEditor.value = newStarterGrammar;
      _pgInput.value = '42';
      _testCases = [
        const GrammarTestCase(name: 'Sample digits', input: '42'),
        const GrammarTestCase(
          name: 'Invalid letters',
          input: 'abc',
          shouldPass: false,
        ),
      ];
      _testResults = {};
      _compileFromEditor(name: _currentGrammarName, autoScopeRailroad: true);
      _autoSave();
      _pushHistorySnapshot();
      _grammarNameInput.focus();
    });

    _menuDuplicateBtn.onClick.listen((_) {
      _closeMenus();
      _duplicateCurrentGrammar();
    });

    _editUndoBtn.onClick.listen((_) {
      _closeMenus();
      _undo();
    });
    _editRedoBtn.onClick.listen((_) {
      _closeMenus();
      _redo();
    });
    _editFindBtn.onClick.listen((_) {
      _closeMenus();
      _openFindBar(showReplace: false);
    });
    _editCommentBtn.onClick.listen((_) {
      _closeMenus();
      _toggleEditorLineComment();
    });
    _editRenameBtn.onClick.listen((_) {
      _closeMenus();
      _startRenameSelectedRule();
    });
    _editInlineBtn.onClick.listen((_) {
      _closeMenus();
      _refactorInlineSelectedRule();
    });
    _editExtractBtn.onClick.listen((_) {
      _closeMenus();
      _openExtractDialog();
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
          _setGrammarIdentity(null, displayName: name, sourceKind: 'unsaved');
          _autoSave();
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
        _rrScopeManualOverride = false;
        clearDraft();
        writeActiveSavedName(name);
        _setGrammarIdentity(name);
        _grammarEditor.value = entry.grammar;
        _pgInput.value = entry.input;
        _testCases = List<GrammarTestCase>.of(entry.testCases);
        _testResults = {};
        _compileFromEditor(name: name, autoScopeRailroad: true);
        _resetHistory();
        _showToast('Opened "$name"');
      }
    });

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

    _menuShareBtn.onClick.listen((_) {
      _closeMenus();
      unawaited(_copyShareLinkAsync());
    });

    _pgSettingsPopover.addEventListener(
      'toggle',
      ((Event _) {
        final open = _isPopoverOpen(_pgSettingsPopover);
        _pgSettingsBtn.setAttribute('aria-expanded', open ? 'true' : 'false');
        if (open && !_supportsAnchorPositioning()) {
          _positionPopoverFallback(
            _pgSettingsBtn,
            _pgSettingsPopover,
            isSubmenu: false,
          );
        }
      }).toJS,
    );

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

  void _wireConfirmDialog() {
    void resolveConfirm(bool accepted) {
      final completer = _confirmCompleter;
      _confirmCompleter = null;
      if (_confirmDialog.open) _confirmDialog.close();
      if (completer != null && !completer.isCompleted) {
        completer.complete(accepted);
      }
    }

    _confirmOkBtn.onClick.listen((_) => resolveConfirm(true));
    _confirmCancelBtn.onClick.listen((_) => resolveConfirm(false));
    _confirmDialog.addEventListener(
      'close',
      ((Event _) {
        final completer = _confirmCompleter;
        _confirmCompleter = null;
        if (completer != null && !completer.isCompleted) {
          completer.complete(false);
        }
      }).toJS,
    );
  }

  Future<bool> _showConfirmDialog({
    required String title,
    required String message,
    String confirmLabel = 'Overwrite',
  }) {
    final prev = _confirmCompleter;
    _confirmCompleter = null;
    if (_confirmDialog.open) _confirmDialog.close();
    if (prev != null && !prev.isCompleted) prev.complete(false);
    final completer = Completer<bool>();
    _confirmCompleter = completer;
    _confirmTitle.textContent = title;
    _confirmMessage.textContent = message;
    _confirmOkBtn.textContent = confirmLabel;
    _confirmDialog.showModal();
    return completer.future;
  }

  void _duplicateCurrentGrammar() {
    final entries = readSavedEntries();
    final copyName = generateUniqueCopyName(
      _currentGrammarName,
      entries.keys.toSet(),
    );
    entries[copyName] = SavedEntry(
      grammar: _grammarEditor.value,
      input: _pgInput.value,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      testCases: _testCases,
    );
    if (!writeSavedEntries(entries)) {
      _showToast('Could not save to Local Storage');
      return;
    }
    clearDraft();
    writeActiveSavedName(copyName);
    _setGrammarIdentity(copyName);
    _renderSavedList();
    _showToast('Duplicated as "$copyName"');
    _grammarNameInput.focus();
    _grammarNameInput.select();
  }

  void _focusGrammarNameForSave() {
    _cancelNameEdit = false;
    if (_savedName == null && _grammarNameInput.value.trim().isEmpty) {
      _grammarNameInput.value = _currentGrammarName;
      _syncNameInputSize();
    }
    _grammarNameInput.focus();
    _grammarNameInput.select();
  }

  String _formatDraftPlaceholder(String effective, String sourceKind) {
    if (effective == 'Untitled') return 'Untitled';
    return switch (sourceKind) {
      'example' => '$effective (example)',
      _ => '$effective (unsaved)',
    };
  }

  void _syncDraftDisplayName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || _savedName != null) return;
    _currentGrammarName = trimmed;
    _grammarNameInput.placeholder = _formatDraftPlaceholder(
      trimmed,
      _sourceKind,
    );
    if (document.activeElement != _grammarNameInput) {
      _syncNameInputSize();
    }
  }

  void _setGrammarIdentity(
    String? savedName, {
    String? displayName,
    String sourceKind = 'unsaved',
  }) {
    _savedName = savedName;
    if (savedName == null) {
      _sourceKind = sourceKind;
      final effective = (displayName != null && displayName.trim().isNotEmpty)
          ? displayName.trim()
          : 'Untitled';
      _currentGrammarName = effective;
      _grammarNameInput.value = '';
      _grammarNameInput.placeholder = _formatDraftPlaceholder(
        effective,
        sourceKind,
      );
    } else {
      _sourceKind = 'saved';
      _currentGrammarName = savedName;
      _grammarNameInput.value = savedName;
      _grammarNameInput.placeholder = 'Untitled';
    }
    _syncNameInputSize();
    _updateSavePill();
  }

  void _syncNameInputSize() {
    final len = _grammarNameInput.value.isEmpty
        ? _grammarNameInput.placeholder.length
        : _grammarNameInput.value.length;
    _grammarNameInput.size = len.clamp(6, 36);
  }

  void _updateSavePill() {
    if (_savedName != null) {
      _saveStatusBtn.textContent = 'Auto-saved';
      _saveStatusBtn.title = 'Auto-saving as "$_savedName" in Local Storage';
      _saveStatusBtn.classList.add('wb-save-pill-saved');
    } else {
      _saveStatusBtn.textContent = 'Draft';
      _saveStatusBtn.title =
          'Draft auto-saved locally — click to name and save permanently';
      _saveStatusBtn.classList.remove('wb-save-pill-saved');
    }
  }

  Future<void> _commitGrammarName({bool blurAfter = false}) async {
    if (_committingGrammarName) return;
    if (_cancelNameEdit) {
      _cancelNameEdit = false;
      return;
    }
    _committingGrammarName = true;
    try {
      final newName = _grammarNameInput.value.trim();
      if (newName.isEmpty) {
        _grammarNameInput.value = _savedName ?? '';
        _syncNameInputSize();
        if (blurAfter) _grammarNameInput.blur();
        return;
      }
      final oldSaved = _savedName;
      if (oldSaved == newName) {
        if (blurAfter) _grammarNameInput.blur();
        return;
      }

      final entries = readSavedEntries();
      if (entries.containsKey(newName)) {
        final ok = await _showConfirmDialog(
          title: 'Overwrite Grammar',
          message: 'Overwrite existing saved grammar "$newName"?',
        );
        if (!ok) {
          _grammarNameInput.value = oldSaved ?? '';
          _syncNameInputSize();
          if (blurAfter) _grammarNameInput.blur();
          return;
        }
      }
      if (oldSaved != null) {
        entries.remove(oldSaved);
      }
      entries[newName] = SavedEntry(
        grammar: _grammarEditor.value,
        input: _pgInput.value,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
        testCases: _testCases,
      );
      if (!writeSavedEntries(entries)) {
        _showToast('Could not save to Local Storage');
        return;
      }
      clearDraft();
      writeActiveSavedName(newName);
      _setGrammarIdentity(newName);
      _renderSavedList();
      if (blurAfter) _grammarNameInput.blur();
      _showToast('Auto-saving as "$newName"');
    } finally {
      _committingGrammarName = false;
    }
  }

  void _autoSave() {
    final name = _savedName;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (name == null) {
      writeDraft(
        SavedDraft(
          grammar: _grammarEditor.value,
          input: _pgInput.value,
          displayName: _currentGrammarName,
          sourceKind: _sourceKind,
          updatedAt: now,
          testCases: _testCases,
        ),
      );
      _updateSavePill();
      return;
    }
    final entries = readSavedEntries();
    entries[name] = SavedEntry(
      grammar: _grammarEditor.value,
      input: _pgInput.value,
      updatedAt: now,
      testCases: _testCases,
    );
    if (writeSavedEntries(entries)) {
      writeActiveSavedName(name);
      _updateSavePill();
    }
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

  Future<void> _loadExampleAndPushHistory(String id) async {
    if (await _loadExample(id)) {
      _pushHistorySnapshot();
    }
  }

  Future<bool> _loadExample(String id) async {
    final token = ++_exampleLoadToken;
    final meta = exampleById(id);
    if (meta == null) return false;
    try {
      final loaded = await loadWorkbenchExample(id);
      if (token != _exampleLoadToken) return false;
      _rrScopeManualOverride = false;
      writeActiveSavedName(null);
      _setGrammarIdentity(
        null,
        displayName: loaded.name,
        sourceKind: 'example',
      );
      _grammarEditor.value = loaded.grammar;
      _pgInput.value = loaded.input;
      _testCases = List<GrammarTestCase>.of(loaded.testCases);
      _testResults = {};
      _compileFromEditor(name: _currentGrammarName, autoScopeRailroad: true);
      _autoSave();
      _showToast('Loaded ${meta.title}');
      return true;
    } on Object catch (error) {
      if (token == _exampleLoadToken) {
        _showToast('Could not load ${meta.title}: $error');
      }
      return false;
    }
  }
}
