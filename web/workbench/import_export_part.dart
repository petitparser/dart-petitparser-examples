part of 'workbench.dart';

extension _WorkbenchImportExport on _WorkbenchApp {
  void _wireImportExportEvents() {
    _importTextarea.onInput.listen((_) {
      _importedFileContents = null;
    });

    _importFile.onChange.listen((_) {
      final files = _importFile.files;
      if (files == null || files.length == 0) return;
      unawaited(_loadImportedFiles(files, autoApply: false));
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

  Future<void> _loadImportedFiles(
    FileList files, {
    required bool autoApply,
  }) async {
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
    } else if (autoApply) {
      _importFormat.value = 'auto';
    }
    if (!autoApply || _importDialog.open) return;
    await _applyImport();
    if (!_importError.hasAttribute('hidden') && !_importDialog.open) {
      _importDialog.showModal();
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
      _rrScopeManualOverride = false;
      _dgScopeManualOverride = false;
      _pushHistoryBeforeEdit();
      writeActiveSavedName(null);
      _setGrammarIdentity(null, displayName: model.name, sourceKind: 'unsaved');
      _testCases = [];
      _testResults = {};
      _dirtyTests = true;
      _testsStale = false;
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

  Future<void> _copyShareLinkAsync() async {
    try {
      final url = await buildShareUrl(
        name: _currentGrammarName,
        grammar: _grammarEditor.value,
        input: _pgInput.value,
        testCases: _testCases,
      );
      final warning = shareUrlWarningMessage(url.length);
      final suffix = _testCases.isEmpty
          ? ''
          : ' (incl. ${_testCases.length} test${_testCases.length == 1 ? '' : 's'})';
      final message = warning == null
          ? 'Share link copied$suffix'
          : 'Share link copied$suffix — $warning';
      await _copyText(url, message);
    } on Object catch (error) {
      _showToast('Failed to build share link: $error');
    }
  }

  Future<void> _refreshExportModal() async {
    final model = _model;
    final dg = _depGraph;
    if (model == null || dg == null) return;
    final token = ++_exportRequestToken;
    _exportDownloadBtn.hidden = false.toJS;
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
        unawaited(_loadImportedFiles(files, autoApply: true));
      }).toJS,
    );
  }
}
