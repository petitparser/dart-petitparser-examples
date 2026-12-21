part of 'workbench.dart';

extension _WorkbenchInspector on _WorkbenchApp {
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
          _renderRailroad(scrollToSelected: _rrScope.value == 'all');
        } else if (_railroadNeedsScroll &&
            _selectedRule != null &&
            _rrScope.value == 'all') {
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
          unawaited(_renderOptimizerAsync());
        }
      case 'examples':
        if (_dirtyExamples) {
          _dirtyExamples = false;
          unawaited(_renderExamplesAsync());
        }
      case 'playground':
        _applyPlaygroundInputHeight();
        if (_dirtyPlayground) {
          _dirtyPlayground = false;
          _dirtyPlaygroundSelection = false;
          unawaited(_runPlaygroundAsync());
        } else if (_dirtyPlaygroundSelection) {
          _dirtyPlaygroundSelection = false;
          _playgroundViews.syncRuleHighlight();
        }
    }
  }

  void _activateInspectorTab(String name) {
    syncTablistRovingTabindex(_inspectorTabs, 'data-tab', name);
    final panels = document.querySelectorAll(
      '.wb-inspector-pane > .tab-bodies > .tab-body',
    );
    for (var j = 0; j < panels.length; j++) {
      final p = panels.item(j) as HTMLElement;
      p.classList.toggle('active', p.getAttribute('data-panel') == name);
    }
    _flushActiveInspectorTab();
  }

  void _activatePlaygroundTab(String name) {
    syncTablistRovingTabindex(_playgroundTabs, 'data-subtab', name);
    final subpanels = document.querySelectorAll(
      '.wb-pg-tabs > .tab-bodies > .tab-body',
    );
    for (var j = 0; j < subpanels.length; j++) {
      final sp = subpanels.item(j) as HTMLElement;
      sp.classList.toggle('active', sp.getAttribute('data-subpanel') == name);
    }
    if (name == 'tests') {
      _renderTestCases();
    } else {
      _playgroundViews.renderSubtabIfDirty(name);
    }
  }

  void _openExportTab(String kind, {bool? optimized}) {
    _exportKind = kind;
    if (optimized != null) {
      _exportOptimized.checked = optimized;
    }
    syncTablistRovingTabindex(_exportTabs, 'data-export', kind);
    unawaited(_refreshExportModal());
    if (!_exportDialog.open) {
      _exportDialog.showModal();
    }
  }

  void _activatePropsTab(String tab) {
    _activePropsTab = tab;
    _syncPropsTabButtons();
    _renderRuleProperties(preserveScroll: false);
  }

  void _syncPropsTabButtons() {
    syncTablistRovingTabindex(_propsTabs, 'data-prop-tab', _activePropsTab);
  }

  void _wireTabs() {
    _inspectorTabs.onClick.listen((event) {
      final btn = (event.target as Element?)?.closest('[data-tab]');
      final name = btn?.getAttribute('data-tab');
      if (name != null) _activateInspectorTab(name);
    });
    wireTablistKeyboard(_inspectorTabs, (tab) {
      final name = tab.getAttribute('data-tab');
      if (name != null) _activateInspectorTab(name);
    });

    _playgroundTabs.onClick.listen((event) {
      final btn = (event.target as Element?)?.closest('[data-subtab]');
      final name = btn?.getAttribute('data-subtab');
      if (name != null) _activatePlaygroundTab(name);
    });
    wireTablistKeyboard(_playgroundTabs, (tab) {
      final name = tab.getAttribute('data-subtab');
      if (name != null) _activatePlaygroundTab(name);
    });

    _exportTabs.onClick.listen((event) {
      final btn = (event.target as Element?)?.closest('[data-export]');
      final kind = btn?.getAttribute('data-export');
      if (kind != null) _openExportTab(kind);
    });
    wireTablistKeyboard(_exportTabs, (tab) {
      final kind = tab.getAttribute('data-export');
      if (kind != null) _openExportTab(kind);
    });

    _propsTabs.onClick.listen((event) {
      final btn = (event.target as Element?)?.closest('[data-prop-tab]');
      final tab = btn?.getAttribute('data-prop-tab');
      if (tab != null) _activatePropsTab(tab);
    });
    wireTablistKeyboard(_propsTabs, (tab) {
      final name = tab.getAttribute('data-prop-tab');
      if (name != null) _activatePropsTab(name);
    });
  }

  void _wireDelegatedContainers() {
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

    _propertiesPane.onClick.listen((event) {
      final target = event.target as Element?;
      if (target == null) return;

      final applyAllBtn = target.closest('[data-opt-apply-all]');
      if (applyAllBtn != null) {
        unawaited(_applyAllOptimizationsAsync());
        return;
      }

      final applyChangeBtn = target.closest('[data-opt-change]');
      if (applyChangeBtn != null) {
        final idx = int.tryParse(
          applyChangeBtn.getAttribute('data-opt-change') ?? '',
        );
        if (idx != null) unawaited(_applySingleOptimizationChangeAsync(idx));
        return;
      }

      final applyBtn = target.closest('[data-opt-apply]');
      if (applyBtn != null) {
        final ruleName = applyBtn.getAttribute('data-opt-apply');
        if (ruleName != null) unawaited(_applyRuleOptimizationAsync(ruleName));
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

    for (final canvas in [_railroadOutput, _depsOutput]) {
      canvas.onClick.listen((event) {
        final target = event.target as Element?;
        final node = target?.closest('[data-rule]');
        final name = node?.getAttribute('data-rule');
        if (name != null) _selectRule(name);
      });
    }

    _linterOutput.onClick.listen((event) {
      final target = event.target as Element?;
      final card = target?.closest('[data-owner]');
      final owner = card?.getAttribute('data-owner');
      if (owner != null) _selectRule(owner);
    });

    _optimizerOutput.onClick.listen((event) {
      final target = event.target as Element?;
      if (target == null) return;
      final applyChangeBtn = target.closest('[data-opt-change]');
      if (applyChangeBtn != null) {
        final idx = int.tryParse(
          applyChangeBtn.getAttribute('data-opt-change') ?? '',
        );
        if (idx != null) unawaited(_applySingleOptimizationChangeAsync(idx));
        return;
      }
      final applyBtn = target.closest('[data-opt-apply]');
      if (applyBtn != null) {
        final ruleName = applyBtn.getAttribute('data-opt-apply');
        if (ruleName != null) unawaited(_applyRuleOptimizationAsync(ruleName));
        return;
      }
      final link = target.closest('[data-rule]');
      final rule = link?.getAttribute('data-rule');
      if (rule != null) _selectRule(rule);
    });

    _examplesOutput.onClick.listen((event) {
      final target = event.target as Element?;
      if (target == null) return;
      final copyBtn = target.closest('[data-ex-copy]') as HTMLButtonElement?;
      if (copyBtn != null) {
        final idx = int.tryParse(copyBtn.getAttribute('data-ex-copy') ?? '');
        if (idx != null && idx < _lastExamples.length) {
          unawaited(
            _copyText(
              _lastExamples[idx].text,
              'Example copied',
              button: copyBtn,
            ),
          );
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

    _pgTests.onClick.listen(_handleTestCasesClick);
    _pgTests.onInput.listen(_handleTestCasesInput);
    _pgTests.onChange.listen(_handleTestCasesChange);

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

  void _wireEvents() {
    _helpBtn.onClick.listen((_) => _helpDialog.showModal());
    _aboutBtn.onClick.listen((_) => _aboutDialog.showModal());

    _undoBtn.onClick.listen((_) => _undo());
    _redoBtn.onClick.listen((_) => _redo());
    _grammarError.onClick.listen((_) => _jumpToSyntaxError());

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
        if (mod && !event.altKey && !hasOpenDialog) {
          final key = event.key.toLowerCase();
          if (key == 's') {
            event.preventDefault();
            if (_savedName == null) {
              _focusGrammarNameForSave();
            } else {
              _autoSave();
              _showToast('Saved "$_savedName"');
            }
            return;
          }
          if (key == 'f' && event.shiftKey) {
            event.preventDefault();
            _refactorFormatGrammar();
            return;
          }
          if (key == 'k' && !event.shiftKey) {
            event.preventDefault();
            if (!_isLeftPaneVisible()) _toggleLeftPane();
            _ruleFilter.focus();
            _ruleFilter.select();
            return;
          }
        }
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

    _saveStatusBtn.onClick.listen((_) => _focusGrammarNameForSave());
    _grammarNameInput.onFocus.listen((_) => _cancelNameEdit = false);
    _grammarNameInput.onInput.listen((_) => _syncNameInputSize());
    _grammarNameInput.onChange.listen((_) {
      if (_cancelNameEdit) {
        _cancelNameEdit = false;
        return;
      }
      unawaited(_commitGrammarName());
    });
    _grammarNameInput.onBlur.listen((_) {
      if (_savedName == null &&
          !_committingGrammarName &&
          _grammarNameInput.value.isNotEmpty) {
        _grammarNameInput.value = '';
        _syncNameInputSize();
      }
    });
    _grammarNameInput.addEventListener(
      'keydown',
      ((Event event) {
        final keyEvent = event as KeyboardEvent;
        if (keyEvent.key == 'Enter') {
          keyEvent.preventDefault();
          unawaited(_commitGrammarName(blurAfter: true));
        } else if (keyEvent.key == 'Escape') {
          keyEvent.preventDefault();
          _cancelNameEdit = true;
          _grammarNameInput.value = _savedName ?? '';
          _syncNameInputSize();
          _grammarNameInput.blur();
          _cancelNameEdit = false;
          _grammarEditor.focus();
        }
      }).toJS,
    );

    window.addEventListener('beforeunload', ((Event _) => _autoSave()).toJS);
    window.addEventListener(
      'hashchange',
      ((Event _) {
        unawaited(() async {
          if (!await _tryLoadFromHash()) {
            await _tryLoadExampleFromUrl();
          }
        }());
      }).toJS,
    );

    _grammarEditor.onScroll.listen((_) {
      _grammarHighlight.scrollTop = _grammarEditor.scrollTop;
      _grammarHighlight.scrollLeft = _grammarEditor.scrollLeft;
      _grammarGutter.scrollTop = _grammarEditor.scrollTop;
    });

    _grammarEditor.addEventListener(
      'keydown',
      ((Event raw) => _handleEditorKeydown(raw as KeyboardEvent)).toJS,
    );

    _grammarEditor.onInput.listen((_) => _scheduleEditorRecompileAfterEdit());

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
          tokens: _tokensForEditor(),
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

    _rrScope.onChange.listen((_) {
      _rrScopeManualOverride = true;
      _dirtyRailroad = false;
      _renderRailroad(scrollToSelected: _rrScope.value == 'all');
    });
    _rrZoomOut.onClick.listen((_) => _railroadCanvas.zoomOut());
    _rrZoomReset.onClick.listen((_) => _railroadCanvas.resetZoom());
    _rrZoomIn.onClick.listen((_) => _railroadCanvas.zoomIn());
    _rrZoomFit.onClick.listen((_) => _railroadCanvas.fitToView());

    _dgLayout.onChange.listen((_) {
      _dirtyDeps = false;
      _scheduleDependencyGraphRender();
    });
    _dgZoomOut.onClick.listen((_) => _depsCanvas.zoomOut());
    _dgZoomReset.onClick.listen((_) => _depsCanvas.resetZoom());
    _dgZoomIn.onClick.listen((_) => _depsCanvas.zoomIn());
    _dgZoomFit.onClick.listen((_) => _depsCanvas.fitToView());
    _dgCopyDotBtn.onClick.listen((_) {
      final dg = _depGraph;
      if (dg == null) return;
      unawaited(
        _copyText(
          exportDependencyDot(dg),
          'DOT graph copied',
          button: _dgCopyDotBtn,
        ),
      );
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

    _optApplyBtn.onClick.listen(
      (_) => unawaited(_applyAllOptimizationsAsync()),
    );

    void randomizeSeedAndGenerate() {
      final current = int.tryParse(_exSeed.value.trim()) ?? 42;
      final rng = math.Random();
      var next = rng.nextInt(1000000);
      if (next == current) next = (next + 1) % 1000000;
      _exSeed.value = '$next';
      _dirtyExamples = false;
      unawaited(_renderExamplesAsync());
    }

    for (final el in [_exRuleSelect, _exSeed, _exDepth, _exRepeat, _exCount]) {
      el.onChange.listen((_) {
        _dirtyExamples = false;
        unawaited(_renderExamplesAsync());
      });
    }
    _exSeed.addEventListener(
      'keydown',
      ((Event raw) {
        if ((raw as KeyboardEvent).key == 'Enter') {
          _dirtyExamples = false;
          unawaited(_renderExamplesAsync());
        }
      }).toJS,
    );
    _exRandomSeedBtn.onClick.listen((_) => randomizeSeedAndGenerate());

    for (final control in [
      _pgRuleSelect,
      _pgRulesOnly,
      _pgOptimized,
      _pgMaxSteps,
    ]) {
      control.onChange.listen((_) {
        _dirtyPlayground = false;
        unawaited(_runPlaygroundAsync());
      });
    }
    _pgHeatmapToggle.onChange.listen((_) => _updatePlaygroundHeatmap());
    _pgInput.onScroll.listen((_) {
      _pgInputHighlight.scrollTop = _pgInput.scrollTop;
      _pgInputHighlight.scrollLeft = _pgInput.scrollLeft;
    });
    _pgInput.onInput.listen((_) {
      _renderPlainPlaygroundInput();
      _pgTimer?.cancel();
      _pgTimer = Timer(const Duration(milliseconds: 160), () {
        _dirtyPlayground = false;
        unawaited(_runPlaygroundAsync());
        _autoSave();
      });
    });

    _importTextarea.onInput.listen((_) {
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
      unawaited(
        _copyText(
          _exportTextarea.value,
          'Export copied',
          button: _exportCopyBtn,
        ),
      );
    });
    _exportDownloadBtn.onClick.listen((_) {
      final (ext, mime) = switch (_exportKind) {
        'dart' => ('dart', 'text/plain'),
        'java' => ('java', 'text/x-java-source'),
        'kotlin' => ('kt', 'text/x-kotlin'),
        'peg' => ('peg', 'text/plain'),
        'json' => ('json', 'application/json'),
        'svg' || 'deps-svg' => ('svg', 'image/svg+xml'),
        'dot' => ('dot', 'text/vnd.graphviz'),
        'mermaid' => ('mmd', 'text/plain'),
        _ => ('txt', 'text/plain'),
      };
      final baseName = switch (_exportKind) {
        'java' || 'kotlin' => _model?.resolveClassName() ?? _currentGrammarName,
        'deps-svg' => '${_currentGrammarName}_graph',
        _ => _currentGrammarName,
      };
      final safeBase = sanitizeDownloadFilename(baseName);
      _downloadText('$safeBase.$ext', _exportTextarea.value, mime);
    });
  }

  Future<OptimizationResult?> _ensureOptimizationAsync() {
    if (_optimization != null) return Future.value(_optimization);
    final inFlight = _inFlightOptFuture;
    if (inFlight != null) return inFlight;
    final compiled = _compiled;
    final future = () async {
      if (!_optimizerLibLoaded) {
        await optimizer_lib.loadLibrary();
        _optimizerLibLoaded = true;
      }
      if (!identical(_compiled, compiled)) return null;
      return _ensureOptimizationSync();
    }();
    _inFlightOptFuture = future;
    future.whenComplete(() {
      if (identical(_inFlightOptFuture, future)) {
        _inFlightOptFuture = null;
      }
    });
    return future;
  }

  OptimizationResult? _ensureOptimizationSync() {
    final compiled = _compiled;
    if (compiled == null || !_optimizerLibLoaded) return null;
    final opt = _optimization ??= optimizer_lib.optimizeGrammar(compiled);
    final diffCount = opt.ruleDiffs.where((d) => d.changed).length;
    final delta = opt.beforeNodeCount - opt.afterNodeCount;
    _optBadge.textContent = '$diffCount';
    _optBadge.className = 'wb-pill ${delta > 0 ? 'wb-pill-ok' : ''}';
    return opt;
  }

  Future<void> _applyAllOptimizationsAsync() async {
    final opt = await _ensureOptimizationAsync();
    if (opt == null) return;
    _pushHistoryBeforeEdit();
    _applyModel(opt.optimizedModel);
    _pushHistorySnapshot();
    _autoSave();
    _showToast('Applied all optimizations to editor');
  }

  Future<void> _applySingleOptimizationChangeAsync(int changeIndex) async {
    final compiled = _compiled;
    final opt = await _ensureOptimizationAsync();
    if (compiled == null || opt == null) return;
    final updated = optimizer_lib.applyOptimizationChange(
      compiled,
      opt,
      changeIndex,
    );
    if (updated == compiled.model) return;
    final change = changeIndex >= 0 && changeIndex < opt.changes.length
        ? opt.changes[changeIndex]
        : null;
    _pushHistoryBeforeEdit();
    _applyModel(updated);
    _pushHistorySnapshot();
    _autoSave();
    _showToast(
      change?.ruleName != null
          ? 'Applied optimization to "${change!.ruleName}"'
          : 'Applied optimization',
    );
  }

  Future<void> _applyRuleOptimizationAsync(String ruleName) async {
    final currentModel = _model;
    final opt = await _ensureOptimizationAsync();
    if (currentModel == null || opt == null) return;
    final updated = optimizer_lib.applyRuleOptimization(
      currentModel,
      opt,
      ruleName,
    );
    if (updated == currentModel) return;
    _pushHistoryBeforeEdit();
    _applyModel(updated);
    _pushHistorySnapshot();
    _autoSave();
    _showToast('Applied optimization to "$ruleName"');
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
      _rrScopeManualOverride = false;
      _pushHistoryBeforeEdit();
      writeActiveSavedName(null);
      _setGrammarIdentity(null, displayName: model.name, sourceKind: 'unsaved');
      _testCases = [];
      _testResults = {};
      _pgInput.value = '';
      _applyModel(model, autoScopeRailroad: true);
      _pushHistorySnapshot();
      _autoSave();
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

  String _fullGrammarRailroadSvg() {
    final model = _model;
    if (model == null) return '';
    return renderGrammarRailroadSvg(model, selectedRule: _selectedRule);
  }

  String _currentDependencyGraphSvg() {
    final dg = _depGraph;
    if (dg == null) return '';
    final layout = switch (_dgLayout.value) {
      'stress' => DependencyLayoutKind.stress,
      'tree' => DependencyLayoutKind.tree,
      'radial' => DependencyLayoutKind.radial,
      _ => DependencyLayoutKind.layered,
    };
    return renderDependencyGraphSvg(
      dg,
      layout: layout,
      selectedRule: _selectedRule,
      idPrefix: 'dg-export',
    );
  }

  void _renderRailroad({bool scrollToSelected = false}) {
    final model = _model;
    if (model == null) return;
    final prevLeft = _railroadOutput.scrollLeft;
    final prevTop = _railroadOutput.scrollTop;
    final selected = _selectedRule;
    final useSingle = _rrScope.value == 'selected';
    if (useSingle) {
      final rule =
          (selected == null ? null : model.ruleByName(selected)) ??
          model.rules.firstOrNull;
      _rrScopeInfo.textContent = rule == null
          ? ''
          : '${rule.name} (1 of ${model.rules.length})';
      _railroadOutput.innerHTML = rule == null
          ? ''.toJS
          : renderRuleRailroadSvg(rule).toJS;
    } else {
      _rrScopeInfo.textContent = '${model.rules.length} rules';
      _railroadOutput.innerHTML = _fullGrammarRailroadSvg().toJS;
    }
    _railroadCanvas.applyZoomToCurrentSvg();
    if (useSingle) {
      _railroadOutput.scrollLeft = 0;
      _railroadOutput.scrollTop = 0;
    } else {
      _railroadOutput.scrollLeft = prevLeft;
      _railroadOutput.scrollTop = prevTop;
      if (scrollToSelected && selected != null) {
        _syncRailroadSelection(selected, scrollToSelected: true);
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
      idPrefix: 'wb-dg',
    ).toJS;
    _depsCanvas.applyZoomToCurrentSvg();
    _depsOutput.scrollLeft = prevLeft;
    _depsOutput.scrollTop = prevTop;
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

  Future<void> _renderOptimizerAsync() async {
    final compiled = _compiled;
    if (compiled == null) {
      _optStats.textContent = 'No compiled grammar';
      _optApplyBtn.disabled = true;
      _optimizerOutput.innerHTML =
          '<p class="wb-muted">Compile a grammar to run optimize().</p>'.toJS;
      return;
    }
    final token = ++_toolsOptRequestToken;
    if (!_optimizerLibLoaded) {
      _optStats.textContent = 'Loading optimizer…';
      _optApplyBtn.disabled = true;
      _optimizerOutput.innerHTML =
          '<p class="wb-muted">Loading optimizer module…</p>'.toJS;
      await optimizer_lib.loadLibrary();
      _optimizerLibLoaded = true;
    }
    if (token != _toolsOptRequestToken) return;
    final opt = _ensureOptimizationSync();
    if (opt == null) return;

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
      final ruleChanges = [
        for (final c in opt.changes)
          if (c.ruleName == diff.ruleName) c,
      ];
      final reasonsHtml = ruleChanges.isNotEmpty
          ? '<ul class="wb-opt-reasons">'
                '${ruleChanges.map((c) => '<li>'
                    '<span class="wb-opt-reason-body">'
                    '${escapeHtmlText(c.reason)} '
                    '<code class="wb-props-opt-code">'
                    '${escapeHtmlText(c.beforeDescription)} → ${escapeHtmlText(c.afterDescription)}'
                    '</code></span>'
                    '${c.index >= 0 ? '<button type="button" class="wb-icon-action wb-icon-sm wb-icon-apply" '
                              'data-opt-change="${c.index}" '
                              'title="Apply this optimization" '
                              'aria-label="Apply this optimization">$applyIconSvg</button>' : ''}'
                    '</li>').join()}'
                '</ul>'
          : (diff.reasons.isEmpty
                ? ''
                : '<ul class="wb-opt-reasons">'
                      '${diff.reasons.map((r) => '<li><span class="wb-opt-reason-body">${escapeHtmlText(r)}</span></li>').join()}'
                      '</ul>');
      out.writeln(
        '<div class="wb-opt-card wb-opt-card-changed">'
        '<div class="wb-opt-card-header">'
        '<button type="button" class="wb-rule-link" data-rule="${escapeHtmlAttr(diff.ruleName)}">'
        '${escapeHtmlText(diff.ruleName)}</button>'
        '<span class="wb-opt-card-actions">'
        '<span class="wb-pill wb-pill-ok">$status</span>'
        '<button type="button" class="wb-icon-action wb-icon-sm wb-icon-apply" '
        'data-opt-apply="${escapeHtmlAttr(diff.ruleName)}" '
        'title="Apply optimization to ${escapeHtmlAttr(diff.ruleName)}" '
        'aria-label="Apply optimization to ${escapeHtmlAttr(diff.ruleName)}">'
        '$applyIconSvg</button>'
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

  Future<void> _renderExamplesAsync() async {
    final compiled = _compiled;
    if (compiled == null) {
      _lastExamples = const [];
      _examplesOutput.innerHTML =
          '<p class="wb-muted">Compile a grammar to generate examples.</p>'
              .toJS;
      return;
    }
    final token = ++_genRequestToken;
    if (!_generatorLibLoaded) {
      _examplesOutput.innerHTML =
          '<p class="wb-muted">Loading generator module…</p>'.toJS;
      await generator_lib.loadLibrary();
      _generatorLibLoaded = true;
    }
    if (token != _genRequestToken) return;
    final ruleName = _exRuleSelect.value.isEmpty
        ? compiled.startRule
        : _exRuleSelect.value;
    final seed = int.tryParse(_exSeed.value) ?? 42;
    final maxDepth = (int.tryParse(_exDepth.value) ?? 6).clamp(1, 20);
    final maxRepeat = (int.tryParse(_exRepeat.value) ?? 4).clamp(0, 16);
    final count = (int.tryParse(_exCount.value) ?? 5).clamp(1, 30);

    final examples = generator_lib.generateExamples(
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
        '<button type="button" class="wb-icon-action" data-ex-copy="$i" title="Copy example" aria-label="Copy example">$copyIconSvg</button>'
        '<button type="button" class="wb-playground-btn" data-ex-send="$i" title="Open example in Playground">$playIconSvg<span>Playground</span></button>'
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

  Future<void> _runPlaygroundAsync() async {
    final compiled = _compiled;
    if (compiled == null) return;
    final token = ++_pgRunToken;
    final input = _pgInput.value;
    final ruleName = _pgRuleSelect.value.isEmpty ? null : _pgRuleSelect.value;
    final effectiveRule = ruleName ?? compiled.startRule;
    final maxSteps = int.tryParse(_pgMaxSteps.value) ?? 100000;
    final useOptimized = _pgOptimized.checked;

    Parser<Object?>? customParser;
    if (useOptimized) {
      _pgStats.textContent = 'Optimizing…';
      final opt = await _ensureOptimizationAsync();
      if (token != _pgRunToken) return;
      if (opt != null) {
        if (ruleName == null || ruleName == compiled.startRule) {
          customParser = opt.optimizedParser;
        } else {
          customParser = optimizer_lib.optimizeRuleParser(
            compiled,
            opt,
            ruleName,
          );
        }
      }
    }

    final result = runPlayground(
      compiled,
      input,
      ruleName: ruleName,
      customParser: customParser,
      maxSteps: maxSteps,
      labeledOnlyTrace: _pgRulesOnly.checked,
    );
    _lastPlayground = result;
    _updatePlaygroundHeatmap();
    _patchRuleHitBadges();

    final modeTag = useOptimized ? ' (opt)' : '';
    _pgStats.textContent =
        '${result.steps} steps · ${result.elapsedMicroseconds} µs$modeTag';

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
    _exportWarning.hidden = true.toJS;
    final isCodeExport =
        _exportKind == 'dart' ||
        _exportKind == 'java' ||
        _exportKind == 'kotlin' ||
        _exportKind == 'peg';
    final supportsOptimized =
        isCodeExport ||
        _exportKind == 'json' ||
        _exportKind == 'svg' ||
        _exportKind == 'deps-svg' ||
        _exportKind == 'dot' ||
        _exportKind == 'mermaid';
    _exportOptionsBar.hidden = (!supportsOptimized).toJS;
    (_exportIncludeActions.parentElement as HTMLElement?)?.hidden =
        (!isCodeExport).toJS;
    final useOptimized = supportsOptimized && _exportOptimized.checked;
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
          final warning = shareUrlWarningMessage(url.length);
          if (warning != null) {
            _exportWarning.textContent = warning;
            _exportWarning.hidden = false.toJS;
          }
        }
      } on Object catch (e) {
        if (token == _exportRequestToken) {
          _exportTextarea.value = 'Failed to build share URL: $e';
        }
      }
      return;
    }

    final targetModel = useOptimized
        ? ((await _ensureOptimizationAsync())?.optimizedModel ?? model)
        : model;
    if (token != _exportRequestToken) return;
    final targetDepGraph = useOptimized
        ? buildDependencyGraph(targetModel)
        : dg;

    try {
      final output = await exportGrammarAsync(
        kind: _exportKind,
        model: model,
        targetModel: targetModel,
        depGraph: targetDepGraph,
        includeActions: includeActions,
        useOptimized: useOptimized,
        currentRailroadSvg: () => useOptimized
            ? renderGrammarRailroadSvg(targetModel)
            : _fullGrammarRailroadSvg(),
        currentGraphSvg: () => useOptimized
            ? renderDependencyGraphSvg(targetDepGraph)
            : _currentDependencyGraphSvg(),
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

  // --- Drag & Drop File Import ---

  void _wireDragAndDropImport() {
    bool hasFiles(DragEvent event) {
      final dt = event.dataTransfer;
      if (dt == null) return false;
      final types = dt.types;
      for (var i = 0; i < types.length; i++) {
        if (types[i].toDart == 'Files') return true;
      }
      return false;
    }

    document.addEventListener(
      'dragenter',
      ((Event raw) {
        final event = raw as DragEvent;
        if (!hasFiles(event)) return;
        event.preventDefault();
        _dragDepth++;
        _dropOverlay.hidden = false.toJS;
      }).toJS,
    );
    document.addEventListener(
      'dragover',
      ((Event raw) {
        final event = raw as DragEvent;
        if (!hasFiles(event)) return;
        event.preventDefault();
      }).toJS,
    );
    document.addEventListener(
      'dragleave',
      ((Event raw) {
        final event = raw as DragEvent;
        if (!hasFiles(event)) return;
        if (_dragDepth > 0) _dragDepth--;
        if (_dragDepth == 0) _dropOverlay.hidden = true.toJS;
      }).toJS,
    );
    document.addEventListener(
      'drop',
      ((Event raw) {
        final event = raw as DragEvent;
        _dragDepth = 0;
        _dropOverlay.hidden = true.toJS;
        final files = event.dataTransfer?.files;
        if (files == null || files.length == 0) return;
        event.preventDefault();
        unawaited(_handleDroppedFiles(files));
      }).toJS,
    );
  }

  Future<void> _handleDroppedFiles(FileList files) async {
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
    } else {
      _importFormat.value = 'auto';
    }
    if (_importDialog.open) return;
    await _applyImport();
    if (!_importError.hasAttribute('hidden')) {
      if (!_importDialog.open) _importDialog.showModal();
    }
  }

  // --- Playground Test Cases Suite ---

  void _updateTestsBadge() {
    final total = _testCases.length;
    if (total == 0) {
      _pgTestsBadge.textContent = '0';
      _pgTestsBadge.className = 'wb-pill';
      return;
    }
    if (_testResults.isEmpty) {
      _pgTestsBadge.textContent = '$total';
      _pgTestsBadge.className = 'wb-pill';
      return;
    }
    var passed = 0;
    var failed = 0;
    for (var i = 0; i < total; i++) {
      final res = _testResults[i];
      if (res == null) continue;
      if (res.passed) {
        passed++;
      } else {
        failed++;
      }
    }
    _pgTestsBadge.textContent = '$passed/$total';
    _pgTestsBadge.className = failed > 0
        ? 'wb-pill wb-pill-error'
        : (passed == total ? 'wb-pill wb-pill-ok' : 'wb-pill');
  }

  void _runTestCaseAt(int index) {
    final compiled = _compiled;
    if (compiled == null || index < 0 || index >= _testCases.length) return;
    final tc = _testCases[index];
    final maxSteps = int.tryParse(_pgMaxSteps.value) ?? 100000;
    final res = runPlayground(
      compiled,
      tc.input,
      ruleName: tc.ruleName,
      maxSteps: maxSteps,
      collectTrace: false,
      collectProfile: false,
      collectBacktrack: false,
      collectProgress: false,
    );
    final passed = res.succeeded == tc.shouldPass;
    final summary = res.succeeded
        ? 'matched'
        : (res.failureLocation == null
              ? 'failed'
              : 'failed @ ${res.failureLocation!.line}:${res.failureLocation!.column}');
    _testResults[index] = (
      passed: passed,
      succeeded: res.succeeded,
      steps: res.steps,
      elapsedUs: res.elapsedMicroseconds,
      summary: summary,
    );
  }

  void _runAllTestCases() {
    _testResults = {};
    for (var i = 0; i < _testCases.length; i++) {
      _runTestCaseAt(i);
    }
    _updateTestsBadge();
    _renderTestCases();
  }

  String _testStatusHtml(int index) {
    final res = _testResults[index];
    if (res == null) return '<span class="wb-pill">not run</span>';
    return res.passed
        ? '<span class="wb-pill wb-test-pass">PASS</span>'
        : '<span class="wb-pill wb-test-fail">FAIL</span>';
  }

  String _testMetricText(int index) {
    final res = _testResults[index];
    if (res == null) return '–';
    return '${res.summary} · ${res.steps} steps · ${res.elapsedUs} µs';
  }

  void _patchTestCaseRow(int index) {
    final statusCell = _pgTests.querySelector('[data-test-status="$index"]');
    if (statusCell != null) {
      statusCell.innerHTML = _testStatusHtml(index).toJS;
    }
    final metricCell = _pgTests.querySelector('[data-test-metric="$index"]');
    if (metricCell != null) {
      metricCell.textContent = _testMetricText(index);
    }
    _updateTestsBadge();
  }

  String _testRuleOptionsHtml(String? selectedRule) {
    final model = _model;
    final current = selectedRule ?? '';
    final buf = StringBuffer()
      ..write(
        '<option value=""${current.isEmpty ? ' selected' : ''}>start</option>',
      );
    var foundCurrent = current.isEmpty;
    if (model != null) {
      for (final rule in model.rules) {
        if (rule.parameters.isNotEmpty) continue;
        final isSel = rule.name == current;
        if (isSel) foundCurrent = true;
        buf.write(
          '<option value="${escapeHtmlAttr(rule.name)}"'
          '${isSel ? ' selected' : ''}>'
          '${escapeHtmlText(rule.name)}</option>',
        );
      }
    }
    if (!foundCurrent) {
      buf.write(
        '<option value="${escapeHtmlAttr(current)}" selected>'
        '${escapeHtmlText(current)}</option>',
      );
    }
    return buf.toString();
  }

  void _renderTestCases({int? focusRowIndex}) {
    _updateTestsBadge();
    final out = StringBuffer()
      ..writeln(
        '<div class="wb-pg-toolbar wb-tests-toolbar">'
        '<button type="button" class="button button-sm" id="pg-tests-run-all"'
        '${_testCases.isEmpty ? ' disabled' : ''}>Run All</button>'
        '<button type="button" class="button button-outline button-sm" id="pg-tests-add-new">+ New</button>'
        '<button type="button" class="button button-outline button-sm" id="pg-tests-add-pass">+ Pass from Input</button>'
        '<button type="button" class="button button-outline button-sm" id="pg-tests-add-fail">+ Fail from Input</button>'
        '<span class="wb-spacer"></span>'
        '<span id="pg-tests-count" class="wb-muted">${_testCases.length} case(s)</span>'
        '</div>',
      );
    if (_testCases.isEmpty) {
      out.writeln(
        '<div class="wb-pg-scroll"><p class="wb-muted wb-tests-empty">'
        'No test cases yet. Create a new case or add the current Playground '
        'input as a passing or failing case.</p></div>',
      );
      _pgTests.innerHTML = out.toString().toJS;
      return;
    }
    out.writeln(
      '<div class="wb-pg-scroll wb-pg-scroll-flush">'
      '<table class="wb-tests-table"><thead><tr>'
      '<th>Status</th><th>Name</th><th>Rule</th><th>Expect</th><th>Input</th><th>Result</th><th>Actions</th>'
      '</tr></thead><tbody>',
    );
    for (var i = 0; i < _testCases.length; i++) {
      final tc = _testCases[i];
      final expectLabel = tc.shouldPass ? 'pass' : 'fail';
      out.writeln(
        '<tr>'
        '<td data-test-status="$i">${_testStatusHtml(i)}</td>'
        '<td><input type="text" class="wb-test-name-input" data-test-name="$i" '
        'value="${escapeHtmlAttr(tc.name)}" aria-label="Test case name"></td>'
        '<td><select class="wb-test-rule-select" data-test-rule="$i" '
        'aria-label="Test case entry rule">${_testRuleOptionsHtml(tc.ruleName)}</select></td>'
        '<td><button type="button" class="button button-outline button-sm" '
        'data-test-toggle="$i" title="Toggle expected pass/fail">'
        '$expectLabel</button></td>'
        '<td><textarea class="wb-test-input-edit" data-test-input="$i" '
        'rows="1" spellcheck="false" aria-label="Test case input">'
        '${escapeHtmlText(tc.input)}</textarea></td>'
        '<td class="wb-muted wb-test-result-cell" data-test-metric="$i">'
        '${escapeHtmlText(_testMetricText(i))}</td>'
        '<td><span class="wb-test-actions">'
        '<button type="button" class="button button-outline button-sm" data-test-load="$i">Load</button>'
        '<button type="button" class="button button-outline button-sm" data-test-run="$i">Run</button>'
        '<button type="button" class="wb-icon-action wb-icon-sm wb-icon-danger" data-test-del="$i" title="Delete test case" aria-label="Delete test case">$closeIconSvg</button>'
        '</span></td>'
        '</tr>',
      );
    }
    out.writeln('</tbody></table></div>');
    _pgTests.innerHTML = out.toString().toJS;
    if (focusRowIndex != null) {
      final input = _pgTests.querySelector(
        '[data-test-name="$focusRowIndex"]',
      ) as HTMLInputElement?;
      input?.focus();
      input?.select();
    }
  }

  void _handleTestCasesInput(Event event) {
    final target = event.target as Element?;
    if (target == null) return;
    final nameIdx = int.tryParse(target.getAttribute('data-test-name') ?? '');
    if (nameIdx != null && nameIdx >= 0 && nameIdx < _testCases.length) {
      final newName = (target as HTMLInputElement).value;
      _testCases[nameIdx] = _testCases[nameIdx].copyWith(name: newName);
      _autoSave();
      return;
    }
    final inputIdx = int.tryParse(target.getAttribute('data-test-input') ?? '');
    if (inputIdx != null && inputIdx >= 0 && inputIdx < _testCases.length) {
      final newInput = (target as HTMLTextAreaElement).value;
      _testCases[inputIdx] = _testCases[inputIdx].copyWith(input: newInput);
      _runTestCaseAt(inputIdx);
      _patchTestCaseRow(inputIdx);
      _autoSave();
    }
  }

  void _handleTestCasesChange(Event event) {
    final target = event.target as Element?;
    if (target == null) return;
    final ruleIdx = int.tryParse(target.getAttribute('data-test-rule') ?? '');
    if (ruleIdx != null && ruleIdx >= 0 && ruleIdx < _testCases.length) {
      final tc = _testCases[ruleIdx];
      final val = (target as HTMLSelectElement).value;
      _testCases[ruleIdx] = GrammarTestCase(
        name: tc.name,
        input: tc.input,
        shouldPass: tc.shouldPass,
        ruleName: val.isEmpty ? null : val,
      );
      _runTestCaseAt(ruleIdx);
      _patchTestCaseRow(ruleIdx);
      _autoSave();
    }
  }

  void _handleTestCasesClick(MouseEvent event) {
    final target = event.target as Element?;
    if (target == null) return;
    if (target.closest('#pg-tests-run-all') != null) {
      _runAllTestCases();
      return;
    }
    if (target.closest('#pg-tests-add-new') != null) {
      final newIndex = _testCases.length;
      final selectedRule = _pgRuleSelect.value;
      final isCustomRule =
          selectedRule.isNotEmpty && selectedRule != _compiled?.startRule;
      _testCases.add(
        GrammarTestCase(
          name: 'Test case ${newIndex + 1}',
          input: '',
          ruleName: isCustomRule ? selectedRule : null,
        ),
      );
      _runTestCaseAt(newIndex);
      _autoSave();
      _renderTestCases(focusRowIndex: newIndex);
      return;
    }
    if (target.closest('#pg-tests-add-pass') != null) {
      final idx = _testCases.length + 1;
      _testCases.add(
        GrammarTestCase(name: 'Pass case $idx', input: _pgInput.value),
      );
      _runTestCaseAt(_testCases.length - 1);
      _autoSave();
      _renderTestCases();
      return;
    }
    if (target.closest('#pg-tests-add-fail') != null) {
      final idx = _testCases.length + 1;
      _testCases.add(
        GrammarTestCase(
          name: 'Fail case $idx',
          input: _pgInput.value,
          shouldPass: false,
        ),
      );
      _runTestCaseAt(_testCases.length - 1);
      _autoSave();
      _renderTestCases();
      return;
    }
    final toggleBtn = target.closest('[data-test-toggle]');
    if (toggleBtn != null) {
      final idx = int.tryParse(
        toggleBtn.getAttribute('data-test-toggle') ?? '',
      );
      if (idx != null && idx >= 0 && idx < _testCases.length) {
        final tc = _testCases[idx];
        _testCases[idx] = tc.copyWith(shouldPass: !tc.shouldPass);
        _runTestCaseAt(idx);
        toggleBtn.textContent = _testCases[idx].shouldPass ? 'pass' : 'fail';
        _patchTestCaseRow(idx);
        _autoSave();
      }
      return;
    }
    final runBtn = target.closest('[data-test-run]');
    if (runBtn != null) {
      final idx = int.tryParse(runBtn.getAttribute('data-test-run') ?? '');
      if (idx != null && idx >= 0 && idx < _testCases.length) {
        _runTestCaseAt(idx);
        _patchTestCaseRow(idx);
      }
      return;
    }
    final loadBtn = target.closest('[data-test-load]');
    if (loadBtn != null) {
      final idx = int.tryParse(loadBtn.getAttribute('data-test-load') ?? '');
      if (idx != null && idx >= 0 && idx < _testCases.length) {
        final tc = _testCases[idx];
        _pgInput.value = tc.input;
        if (tc.ruleName != null && _model?.ruleByName(tc.ruleName!) != null) {
          _pgRuleSelect.value = tc.ruleName!;
        }
        _dirtyPlayground = false;
        _activatePlaygroundTab('result');
        unawaited(_runPlaygroundAsync());
      }
      return;
    }
    final delBtn = target.closest('[data-test-del]');
    if (delBtn != null) {
      final idx = int.tryParse(delBtn.getAttribute('data-test-del') ?? '');
      if (idx != null && idx >= 0 && idx < _testCases.length) {
        _testCases.removeAt(idx);
        _testResults = {};
        _autoSave();
        _renderTestCases();
      }
    }
  }
}
