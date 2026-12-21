part of 'workbench.dart';

extension _WorkbenchProperties on _WorkbenchApp {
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
        _activePropsTab = 'railroad';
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

    var opt = _optimization;
    if (opt == null && _activePropsTab == 'opt' && !_optimizerLibLoaded) {
      final token = ++_optRequestToken;
      _propsCountOpt.textContent = '…';
      _rulePropsBody.innerHTML =
          '<p class="wb-muted wb-rule-props-empty">Loading optimizer…</p>'.toJS;
      unawaited(
        _ensureOptimizationAsync().then((loadedOpt) {
          if (token != _optRequestToken || loadedOpt == null) return;
          if (_activePropsTab == 'opt') _renderRuleProperties();
        }),
      );
    } else if (opt == null && _activePropsTab == 'opt' && _optimizerLibLoaded) {
      opt = _ensureOptimizationSync();
    }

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
      _activePropsTab = 'railroad';
    }
    _syncPropsTabButtons();

    final editorText = _grammarEditor.value;
    final editorTokens = _tokensForEditor();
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
      case 'railroad':
        out.writeln(
          '<div class="wb-props-railroad">'
          '${renderRuleRailroadSvg(rule)}'
          '</div>',
        );

      case 'deps':
        if (outgoing.isEmpty) {
          out.writeln(
            '<p class="wb-muted wb-rule-props-empty">'
            'No outgoing references to other productions.</p>',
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
              tokens: editorTokens,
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
            '${isStart ? 'Entry point — no incoming references from other productions.' : 'No incoming references from any production.'}</p>',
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
              tokens: editorTokens,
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
                  tokens: editorTokens,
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
              tokens: editorTokens,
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
        if (opt == null) {
          return;
        }
        if (ruleDiff == null && ruleChanges.isEmpty) {
          out.writeln(
            '<p class="wb-muted wb-rule-props-empty">'
            'No optimizations for <code>${escapeHtmlText(name)}</code> — '
            'rule is already optimal.</p>',
          );
        } else {
          out.writeln('<div class="wb-props-opt-wrap">');
          final status = ruleDiff == null
              ? 'optimizable'
              : ruleDiff.beforeRule == null
              ? 'deduplicated'
              : ruleDiff.afterRule == null
              ? 'inlined / removed'
              : 'simplified';
          final summaryText = ruleDiff == null
              ? '${ruleChanges.length} optimization(s) in $name'
              : '${ruleDiff.beforePeg.isEmpty ? '—' : ruleDiff.beforePeg.replaceAll('\n', ' ')} → '
                    '${ruleDiff.afterPeg.isEmpty ? '—' : ruleDiff.afterPeg.replaceAll('\n', ' ')}';
          final applyRuleBtn = ruleDiff != null
              ? '<button type="button" class="wb-icon-action wb-icon-sm wb-icon-apply" '
                    'data-opt-apply="${escapeHtmlAttr(name)}" '
                    'title="Apply optimizations to ${escapeHtmlAttr(name)}" '
                    'aria-label="Apply optimizations to ${escapeHtmlAttr(name)}">'
                    '$applyIconSvg</button>'
                    '<span class="wb-opt-actions-sep" aria-hidden="true"></span>'
              : '';
          out.writeln(
            '<div class="wb-props-opt-bar">'
            '<span class="wb-pill wb-pill-ok">$status</span>'
            '<span class="wb-props-opt-summary" '
            'title="${escapeHtmlAttr(summaryText)}">'
            '${escapeHtmlText(summaryText)}</span>'
            '<span class="wb-props-opt-actions">'
            '$applyRuleBtn'
            '<button type="button" class="wb-icon-action wb-icon-sm wb-icon-apply-all" '
            'data-opt-apply-all="1" '
            'title="Apply All Optimizations" '
            'aria-label="Apply All Optimizations">'
            '$applyAllIconSvg</button>'
            '</span>'
            '</div>',
          );
          out.writeln(
            '<div class="wb-pg-scroll wb-pg-scroll-flush">'
            '<table class="wb-props-table"><thead><tr>'
            '<th>Before</th><th>After</th><th>Optimization</th>'
            '<th class="wb-props-action-col"></th>'
            '</tr></thead><tbody>',
          );
          if (ruleChanges.isNotEmpty) {
            for (final change in ruleChanges) {
              final actionBtn = change.index >= 0
                  ? '<button type="button" class="wb-icon-action wb-icon-sm wb-icon-apply" '
                        'data-opt-change="${change.index}" '
                        'title="Apply this optimization" '
                        'aria-label="Apply this optimization">'
                        '$applyIconSvg</button>'
                  : '';
              out.writeln(
                '<tr>'
                '<td><code class="wb-props-opt-code">'
                '${escapeHtmlText(change.beforeDescription)}</code></td>'
                '<td><code class="wb-props-opt-code">'
                '${escapeHtmlText(change.afterDescription)}</code></td>'
                '<td class="wb-props-desc">${escapeHtmlText(change.reason)}</td>'
                '<td class="wb-props-action-col">$actionBtn</td>'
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
              '<td class="wb-props-action-col">'
              '<button type="button" class="wb-icon-action wb-icon-sm wb-icon-apply" '
              'data-opt-apply="${escapeHtmlAttr(name)}" '
              'title="Apply optimization to ${escapeHtmlAttr(name)}" '
              'aria-label="Apply optimization to ${escapeHtmlAttr(name)}">'
              '$applyIconSvg</button></td>'
              '</tr>',
            );
          }
          out.writeln('</tbody></table></div></div>');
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
            tokens: editorTokens,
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
}
