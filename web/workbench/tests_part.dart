part of 'workbench.dart';

extension _WorkbenchTests on _WorkbenchApp {
  void _wireTestsEvents() {
    _pgTests.onClick.listen(_handleTestCasesClick);
    _pgTests.onInput.listen(_handleTestCasesInput);
    _pgTests.onChange.listen(_handleTestCasesChange);
    _pgTests.addEventListener(
      'focusout',
      ((Event event) => _handleTestCasesFocusOut(event)).toJS,
    );
  }

  void _flushPendingTestEditTimer() {
    if (_testEditTimer != null) {
      _testEditTimer?.cancel();
      _testEditTimer = null;
      _autoSave();
    }
  }

  String? _effectivePlaygroundRuleForNewTest() {
    final selectedRule = _pgRuleSelect.value;
    final startRule = _compiled?.startRule;
    if (selectedRule.isEmpty || selectedRule == startRule) return null;
    return selectedRule;
  }

  void _addTestCase({
    required String name,
    required String input,
    required bool shouldPass,
    String? ruleName,
    bool switchToTests = false,
  }) {
    final newIndex = _testCases.length;
    _testCases.add(
      GrammarTestCase(
        name: name,
        input: input,
        shouldPass: shouldPass,
        ruleName: ruleName,
      ),
    );
    _autoSave();
    if (_pgOptimized.checked && _optimization == null) {
      unawaited(
        _ensureOptimizationAsync().then((opt) {
          _runTestCaseAt(newIndex, opt: opt);
          _updateTestsBadge();
          if (switchToTests) {
            _activateInspectorTab('playground');
            _activatePlaygroundTab('tests');
            _renderTestCases(focusRowIndex: newIndex);
          } else if (_isRightPaneVisible() &&
              _activeInspectorTabName() == 'playground' &&
              _activePlaygroundSubtabName() == 'tests') {
            _renderTestCases();
          } else {
            _dirtyTests = true;
          }
        }),
      );
      return;
    }
    _runTestCaseAt(newIndex, opt: _optimization);
    _updateTestsBadge();
    if (switchToTests) {
      _dirtyTests = false;
      _activateInspectorTab('playground');
      _activatePlaygroundTab('tests');
      _renderTestCases(focusRowIndex: newIndex);
    } else if (_isRightPaneVisible() &&
        _activeInspectorTabName() == 'playground' &&
        _activePlaygroundSubtabName() == 'tests') {
      _dirtyTests = false;
      _renderTestCases();
    } else {
      _dirtyTests = true;
    }
  }

  void _addTestCaseFromPlaygroundInput() {
    final ruleName = _effectivePlaygroundRuleForNewTest();
    final inferredPass = _lastPlayground?.succeeded ?? true;
    final idx = _testCases.length + 1;
    final prefix = inferredPass ? 'Pass' : 'Fail';
    final label = ruleName == null ? '$prefix case $idx' : '$ruleName #$idx';
    _addTestCase(
      name: label,
      input: _pgInput.value,
      shouldPass: inferredPass,
      ruleName: ruleName,
    );
    _showToast('Added ${inferredPass ? 'passing' : 'failing'} test "$label"');
  }

  void _addTestCaseFromExample(String exampleText, String ruleName) {
    final compiled = _compiled;
    final effectiveRule = ruleName.isEmpty || ruleName == compiled?.startRule
        ? null
        : ruleName;
    final idx = _testCases.length + 1;
    final label = effectiveRule == null
        ? 'Example $idx'
        : '$effectiveRule example $idx';
    _addTestCase(
      name: label,
      input: exampleText,
      shouldPass: true,
      ruleName: effectiveRule,
    );
    _showToast('Added example to Tests as "$label"');
  }

  ({int passed, int failed, int warned}) _countTestOutcomes() {
    var passed = 0;
    var failed = 0;
    var warned = 0;
    for (var i = 0; i < _testCases.length; i++) {
      final res = _testResults[i];
      if (res == null) continue;
      switch (res.status) {
        case _TestStatus.pass:
          passed++;
        case _TestStatus.fail:
          failed++;
        case _TestStatus.warning:
          warned++;
      }
    }
    return (passed: passed, failed: failed, warned: warned);
  }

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
    final counts = _countTestOutcomes();
    _pgTestsBadge.textContent = '${counts.passed}/$total';
    _pgTestsBadge.className = counts.failed > 0
        ? 'wb-pill wb-pill-error'
        : counts.warned > 0
        ? 'wb-pill wb-pill-warn'
        : counts.passed == total
        ? 'wb-pill wb-pill-ok'
        : 'wb-pill';
  }

  String _testsSummaryPillHtml() {
    final total = _testCases.length;
    if (total == 0) {
      return '<span id="pg-tests-summary-pill" class="wb-pill">0 cases</span>';
    }
    if (_testResults.isEmpty) {
      return '<span id="pg-tests-summary-pill" class="wb-pill">$total not run</span>';
    }
    final counts = _countTestOutcomes();
    final parts = <String>['${counts.passed}/$total passed'];
    if (counts.failed > 0) parts.add('${counts.failed} failed');
    if (counts.warned > 0) parts.add('${counts.warned} warn');
    final cls = counts.failed > 0
        ? 'wb-pill wb-pill-error'
        : counts.warned > 0
        ? 'wb-pill wb-pill-warn'
        : counts.passed == total
        ? 'wb-pill wb-pill-ok'
        : 'wb-pill';
    return '<span id="pg-tests-summary-pill" class="$cls">${parts.join(' · ')}</span>';
  }

  void _runTestCaseAt(int index, {OptimizationResult? opt}) {
    final compiled = _compiled;
    if (compiled == null || index < 0 || index >= _testCases.length) return;
    final tc = _testCases[index];
    final targetRule = tc.ruleName;
    if (targetRule != null && !compiled.rules.containsKey(targetRule)) {
      _testResults[index] = _TestRunOutcome(
        status: _TestStatus.warning,
        succeeded: false,
        steps: 0,
        elapsedUs: 0,
        detail: 'Missing rule "$targetRule"',
      );
      return;
    }

    Parser<Object?>? customParser;
    if (_pgOptimized.checked && opt != null) {
      customParser = optimizer_lib.optimizeRuleParser(
        compiled,
        opt,
        targetRule ?? compiled.startRule,
      );
    }

    final maxSteps = int.tryParse(_pgMaxSteps.value) ?? 100000;
    final res = runPlayground(
      compiled,
      tc.input,
      ruleName: targetRule,
      customParser: customParser,
      maxSteps: maxSteps,
      measureCleanTime: false,
      collectTrace: false,
      collectProfile: false,
      collectBacktrack: false,
      collectProgress: false,
    );

    if (res.blockedByLintErrors) {
      _testResults[index] = _TestRunOutcome(
        status: _TestStatus.warning,
        succeeded: false,
        steps: res.steps,
        elapsedUs: res.elapsedMicroseconds,
        detail: 'Blocked by lint error',
      );
      return;
    }
    if (res.stepLimitExceeded) {
      _testResults[index] = _TestRunOutcome(
        status: _TestStatus.warning,
        succeeded: false,
        steps: res.steps,
        elapsedUs: res.elapsedMicroseconds,
        detail: 'Aborted (step limit)',
      );
      return;
    }

    final passed = res.succeeded == tc.shouldPass;
    final status = passed ? _TestStatus.pass : _TestStatus.fail;
    if (res.succeeded) {
      final endPos = res.matchedPosition ?? 0;
      final trailing = tc.input.length - endPos;
      final partial = trailing > 0;
      final detail = tc.shouldPass
          ? (partial
                ? 'Matched [0..$endPos] · $trailing trailing'
                : 'Matched [0..$endPos]')
          : 'Expected fail · matched [0..$endPos]';
      _testResults[index] = _TestRunOutcome(
        status: status,
        succeeded: true,
        steps: res.steps,
        elapsedUs: res.elapsedMicroseconds,
        detail: detail,
        partial: partial,
      );
      return;
    }

    final loc = res.failureLocation == null
        ? ''
        : ' @ ${res.failureLocation!.line}:${res.failureLocation!.column}';
    final detail = tc.shouldPass
        ? 'Expected pass · failed$loc'
        : 'Rejected$loc';
    _testResults[index] = _TestRunOutcome(
      status: status,
      succeeded: false,
      steps: res.steps,
      elapsedUs: res.elapsedMicroseconds,
      detail: detail,
    );
  }

  Future<void> _runAllTestCasesAsync() async {
    _flushPendingTestEditTimer();
    final compiled = _compiled;
    if (compiled == null) {
      _dirtyTests = false;
      _testsStale = false;
      _renderTestCases();
      return;
    }
    OptimizationResult? opt;
    if (_pgOptimized.checked) {
      opt = await _ensureOptimizationAsync();
      if (!identical(_compiled, compiled)) return;
    }
    _testResults = {};
    for (var i = 0; i < _testCases.length; i++) {
      _runTestCaseAt(i, opt: opt);
    }
    _dirtyTests = false;
    _testsStale = false;
    _updateTestsBadge();
    _renderTestCases();
  }

  String _testStatusIconHtml(int index) {
    final res = _testResults[index];
    if (res == null) {
      return '<span class="wb-test-status-icon wb-test-icon-pending" '
          'title="Not run">$pendingCircleIconSvg</span>';
    }
    return switch (res.status) {
      _TestStatus.pass =>
        '<span class="wb-test-status-icon wb-test-icon-pass" '
            'title="Passed">$checkCircleIconSvg</span>',
      _TestStatus.fail =>
        '<span class="wb-test-status-icon wb-test-icon-fail" '
            'title="Failed">$xCircleIconSvg</span>',
      _TestStatus.warning =>
        '<span class="wb-test-status-icon wb-test-icon-warn" '
            'title="Warning">$alertTriangleIconSvg</span>',
    };
  }

  String _testCardStateClass(int index) {
    final res = _testResults[index];
    if (res == null) return '';
    return switch (res.status) {
      _TestStatus.pass => ' wb-test-card-pass',
      _TestStatus.fail => ' wb-test-card-fail',
      _TestStatus.warning => ' wb-test-card-warn',
    };
  }

  String _testDetailHtml(int index) {
    final res = _testResults[index];
    if (res == null) return '<span class="wb-muted">Not run</span>';
    final textClass = switch (res.status) {
      _TestStatus.pass => 'wb-test-detail-pass',
      _TestStatus.fail => 'wb-test-detail-fail',
      _TestStatus.warning => 'wb-test-detail-warn',
    };
    final partialBadge = res.partial
        ? ' <span class="wb-pill wb-pill-warn">partial</span>'
        : '';
    return '<span class="$textClass">${escapeHtmlText(res.detail)}</span>$partialBadge';
  }

  String _testMetricsText(int index) {
    final res = _testResults[index];
    if (res == null) return '';
    return '${res.steps} steps · ${res.elapsedUs} µs';
  }

  int _textareaRowsFor(String value) {
    var lines = 1;
    for (var i = 0; i < value.length; i++) {
      if (value.codeUnitAt(i) == 0x0A) lines++;
    }
    return lines.clamp(1, 6);
  }

  void _patchTestCaseCard(int index) {
    final card = _pgTests.querySelector('[data-test-card="$index"]');
    if (card != null) {
      card.className = 'wb-test-card${_testCardStateClass(index)}';
    }
    final statusEl = _pgTests.querySelector('[data-test-status="$index"]');
    if (statusEl != null) {
      statusEl.innerHTML = _testStatusIconHtml(index).toJS;
    }
    final detailEl = _pgTests.querySelector('[data-test-detail="$index"]');
    if (detailEl != null) {
      detailEl.innerHTML = _testDetailHtml(index).toJS;
    }
    final metricsEl = _pgTests.querySelector('[data-test-metrics="$index"]');
    if (metricsEl != null) {
      metricsEl.textContent = _testMetricsText(index);
    }
    final summaryPill = _pgTests.querySelector('#pg-tests-summary-pill');
    if (summaryPill != null) {
      final temp = document.createElement('div')
        ..innerHTML = _testsSummaryPillHtml().toJS;
      final replacement = temp.firstElementChild;
      if (replacement != null) summaryPill.replaceWith(replacement);
    }
    _updateTestsBadge();
    final counts = _countTestOutcomes();
    final hasNonPass = counts.failed > 0 || counts.warned > 0;
    final filterBtn =
        _pgTests.querySelector('#pg-tests-filter-failed') as HTMLButtonElement?;
    if (filterBtn != null) {
      filterBtn.hidden = (!hasNonPass && !_testsFailedOnly).toJS;
    }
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
        '${escapeHtmlText(current)} (missing)</option>',
      );
    }
    return buf.toString();
  }

  void _renderTestCases({int? focusRowIndex}) {
    _updateTestsBadge();
    final counts = _countTestOutcomes();
    final hasNonPass = counts.failed > 0 || counts.warned > 0;
    final showFilter = hasNonPass || _testsFailedOnly;
    final inferredPass = _lastPlayground?.succeeded ?? true;
    final fromInputTitle = inferredPass
        ? 'Add current Playground input as a passing test'
        : 'Add current Playground input as a failing test';
    final out = StringBuffer()
      ..writeln(
        '<div class="wb-pg-toolbar wb-tests-toolbar">'
        '<button type="button" class="wb-btn-icon-label wb-btn-primary" '
        'id="pg-tests-run-all" title="Run all test cases"'
        '${_testCases.isEmpty ? ' disabled' : ''}>'
        '$playIconSvg<span>Run All</span></button>'
        '<button type="button" class="wb-btn-icon-label" '
        'id="pg-tests-add-new" title="Create a blank test case">'
        '$plusIconSvg<span>New</span></button>'
        '<button type="button" class="wb-btn-icon-label" '
        'id="pg-tests-add-input" title="$fromInputTitle">'
        '$addTestIconSvg<span>From Input</span></button>'
        '<span class="wb-spacer"></span>'
        '<button type="button" class="wb-filter-chip" '
        'id="pg-tests-filter-failed" aria-pressed="${_testsFailedOnly ? 'true' : 'false'}"'
        '${showFilter ? '' : ' hidden'}>Failed only</button>'
        '${_testsSummaryPillHtml()}'
        '</div>',
      );
    if (_testCases.isEmpty) {
      out.writeln(
        '<div class="wb-pg-scroll"><p class="wb-muted wb-tests-empty">'
        'No test cases yet. Click <strong>New</strong> or '
        '<strong>From Input</strong> to save the current Playground input as a '
        'regression check.</p></div>',
      );
      _pgTests.innerHTML = out.toString().toJS;
      return;
    }

    final compiled = _compiled;
    final cardsHtml = StringBuffer();
    var visibleCount = 0;
    for (var i = 0; i < _testCases.length; i++) {
      final tc = _testCases[i];
      final res = _testResults[i];
      if (_testsFailedOnly && res?.status == _TestStatus.pass) continue;
      visibleCount++;
      final expectClass = tc.shouldPass ? 'wb-expect-pass' : 'wb-expect-fail';
      final expectIcon = tc.shouldPass ? checkSmallIconSvg : xSmallIconSvg;
      final expectLabel = tc.shouldPass ? 'Pass' : 'Fail';
      final isMissingRule =
          tc.ruleName != null &&
          compiled != null &&
          !compiled.rules.containsKey(tc.ruleName);
      final ruleClass = isMissingRule
          ? 'wb-test-rule-select wb-test-rule-missing'
          : (tc.ruleName != null
                ? 'wb-test-rule-select wb-test-rule-custom'
                : 'wb-test-rule-select');
      final rows = _textareaRowsFor(tc.input);
      cardsHtml.writeln(
        '<div class="wb-test-card${_testCardStateClass(i)}" data-test-card="$i">'
        '<div class="wb-test-card-head">'
        '<span data-test-status="$i">${_testStatusIconHtml(i)}</span>'
        '<input type="text" class="wb-test-name-input" data-test-name="$i" '
        'value="${escapeHtmlAttr(tc.name)}" aria-label="Test case name">'
        '<button type="button" class="wb-test-expect-pill $expectClass" '
        'data-test-toggle="$i" title="Toggle expected pass/fail">'
        '$expectIcon<span>$expectLabel</span></button>'
        '<select class="$ruleClass" data-test-rule="$i" '
        'aria-label="Test case entry rule">${_testRuleOptionsHtml(tc.ruleName)}</select>'
        '<span class="wb-test-actions">'
        '<button type="button" class="wb-icon-action wb-icon-sm" '
        'data-test-run="$i" title="Run test" aria-label="Run test">$playIconSvg</button>'
        '<button type="button" class="wb-icon-action wb-icon-sm" '
        'data-test-load="$i" title="Open in Playground" aria-label="Open in Playground">$openInNewIconSvg</button>'
        '<button type="button" class="wb-icon-action wb-icon-sm wb-icon-danger" '
        'data-test-del="$i" title="Delete test case" aria-label="Delete test case">$closeIconSvg</button>'
        '</span>'
        '</div>'
        '<div class="wb-test-card-body">'
        '<textarea class="wb-test-input-edit" data-test-input="$i" '
        'rows="$rows" spellcheck="false" placeholder="Test input…" '
        'aria-label="Test case input">${escapeHtmlText(tc.input)}</textarea>'
        '<div class="wb-test-card-foot">'
        '<span class="wb-test-detail" data-test-detail="$i">${_testDetailHtml(i)}</span>'
        '<span class="wb-test-metrics" data-test-metrics="$i">${escapeHtmlText(_testMetricsText(i))}</span>'
        '</div>'
        '</div>'
        '</div>',
      );
    }

    if (visibleCount == 0 && _testsFailedOnly) {
      out.writeln(
        '<div class="wb-pg-scroll"><p class="wb-muted wb-tests-empty">'
        'All test cases passed. Disable <strong>Failed only</strong> to see all cases.</p></div>',
      );
    } else {
      out.writeln(
        '<div class="wb-pg-scroll"><div class="wb-tests-list">$cardsHtml</div></div>',
      );
    }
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
      _testEditTimer?.cancel();
      _testEditTimer = Timer(const Duration(milliseconds: 250), () {
        _testEditTimer = null;
        _autoSave();
      });
      return;
    }
    final inputIdx = int.tryParse(target.getAttribute('data-test-input') ?? '');
    if (inputIdx != null && inputIdx >= 0 && inputIdx < _testCases.length) {
      final textarea = target as HTMLTextAreaElement;
      final newInput = textarea.value;
      textarea.rows = _textareaRowsFor(newInput);
      _testCases[inputIdx] = _testCases[inputIdx].copyWith(input: newInput);
      _testEditTimer?.cancel();
      _testEditTimer = Timer(const Duration(milliseconds: 250), () {
        _testEditTimer = null;
        _runTestCaseAt(inputIdx, opt: _optimization);
        _patchTestCaseCard(inputIdx);
        _autoSave();
      });
    }
  }

  void _handleTestCasesFocusOut(Event event) {
    if (_testEditTimer == null) return;
    final target = event.target as Element?;
    if (target == null) return;
    final inputIdx = int.tryParse(target.getAttribute('data-test-input') ?? '');
    _testEditTimer?.cancel();
    _testEditTimer = null;
    if (inputIdx != null && inputIdx >= 0 && inputIdx < _testCases.length) {
      _runTestCaseAt(inputIdx, opt: _optimization);
      _patchTestCaseCard(inputIdx);
    }
    _autoSave();
  }

  void _handleTestCasesChange(Event event) {
    final target = event.target as Element?;
    if (target == null) return;
    final ruleIdx = int.tryParse(target.getAttribute('data-test-rule') ?? '');
    if (ruleIdx != null && ruleIdx >= 0 && ruleIdx < _testCases.length) {
      final tc = _testCases[ruleIdx];
      final select = target as HTMLSelectElement;
      final val = select.value;
      final nextRule = val.isEmpty ? null : val;
      _testCases[ruleIdx] = GrammarTestCase(
        name: tc.name,
        input: tc.input,
        shouldPass: tc.shouldPass,
        ruleName: nextRule,
      );
      final isMissing =
          nextRule != null &&
          _compiled != null &&
          !_compiled!.rules.containsKey(nextRule);
      select.className = isMissing
          ? 'wb-test-rule-select wb-test-rule-missing'
          : (nextRule != null
                ? 'wb-test-rule-select wb-test-rule-custom'
                : 'wb-test-rule-select');
      _runTestCaseAt(ruleIdx, opt: _optimization);
      _patchTestCaseCard(ruleIdx);
      _autoSave();
    }
  }

  void _handleTestCasesClick(MouseEvent event) {
    final target = event.target as Element?;
    if (target == null) return;
    if (target.closest('#pg-tests-run-all') != null) {
      unawaited(_runAllTestCasesAsync());
      return;
    }
    if (target.closest('#pg-tests-filter-failed') != null) {
      _testsFailedOnly = !_testsFailedOnly;
      _renderTestCases();
      return;
    }
    if (target.closest('#pg-tests-add-new') != null) {
      final newIndex = _testCases.length;
      _addTestCase(
        name: 'Test case ${newIndex + 1}',
        input: '',
        shouldPass: true,
        ruleName: _effectivePlaygroundRuleForNewTest(),
      );
      _renderTestCases(focusRowIndex: newIndex);
      return;
    }
    if (target.closest('#pg-tests-add-input') != null) {
      _addTestCaseFromPlaygroundInput();
      return;
    }
    final toggleBtn = target.closest('[data-test-toggle]');
    if (toggleBtn != null) {
      final idx = int.tryParse(
        toggleBtn.getAttribute('data-test-toggle') ?? '',
      );
      if (idx != null && idx >= 0 && idx < _testCases.length) {
        final tc = _testCases[idx];
        final nextPass = !tc.shouldPass;
        _testCases[idx] = tc.copyWith(shouldPass: nextPass);
        _runTestCaseAt(idx, opt: _optimization);
        toggleBtn.className =
            'wb-test-expect-pill ${nextPass ? 'wb-expect-pass' : 'wb-expect-fail'}';
        toggleBtn.innerHTML =
            '${nextPass ? checkSmallIconSvg : xSmallIconSvg}'
                    '<span>${nextPass ? 'Pass' : 'Fail'}</span>'
                .toJS;
        _patchTestCaseCard(idx);
        _autoSave();
      }
      return;
    }
    final runBtn = target.closest('[data-test-run]');
    if (runBtn != null) {
      final idx = int.tryParse(runBtn.getAttribute('data-test-run') ?? '');
      if (idx != null && idx >= 0 && idx < _testCases.length) {
        if (_pgOptimized.checked && _optimization == null) {
          unawaited(
            _ensureOptimizationAsync().then((opt) {
              _runTestCaseAt(idx, opt: opt);
              _patchTestCaseCard(idx);
            }),
          );
        } else {
          _runTestCaseAt(idx, opt: _optimization);
          _patchTestCaseCard(idx);
        }
      }
      return;
    }
    final loadBtn = target.closest('[data-test-load]');
    if (loadBtn != null) {
      final idx = int.tryParse(loadBtn.getAttribute('data-test-load') ?? '');
      if (idx != null && idx >= 0 && idx < _testCases.length) {
        final tc = _testCases[idx];
        final compiled = _compiled;
        _pgInput.value = tc.input;
        if (tc.ruleName != null && _model?.ruleByName(tc.ruleName!) != null) {
          _pgRuleSelect.value = tc.ruleName!;
        } else if (compiled != null) {
          _pgRuleSelect.value = compiled.startRule;
        }
        final res = _testResults[idx];
        final nextSubtab = res?.status == _TestStatus.fail
            ? 'diagnose'
            : 'result';
        _dirtyPlayground = false;
        _activatePlaygroundTab(nextSubtab);
        unawaited(_runPlaygroundAsync());
      }
      return;
    }
    final delBtn = target.closest('[data-test-del]');
    if (delBtn != null) {
      final idx = int.tryParse(delBtn.getAttribute('data-test-del') ?? '');
      if (idx != null && idx >= 0 && idx < _testCases.length) {
        _testCases.removeAt(idx);
        final nextResults = <int, _TestRunOutcome>{};
        for (final entry in _testResults.entries) {
          if (entry.key < idx) {
            nextResults[entry.key] = entry.value;
          } else if (entry.key > idx) {
            nextResults[entry.key - 1] = entry.value;
          }
        }
        _testResults = nextResults;
        _autoSave();
        _renderTestCases();
      }
    }
  }
}
