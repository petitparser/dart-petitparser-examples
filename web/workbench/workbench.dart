import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:web/web.dart';

import '../shared/shared.dart';

const _storageKey = 'petitparser_workbench_grammars_v1';
const _activeStorageKey = 'petitparser_workbench_active_v1';

const _newStarterGrammar = '''// New grammar
start <- expr eof
expr <- digit+
''';

const _exprPreset = '''// Arithmetic expressions with precedence
start <- expr eof
expr <- term (('+' / '-') term)*
term <- factor (('*' / '/') factor)*
factor <- '-' factor / primary
primary <- '(' expr ')' / number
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

  Parser<Object?> object() => ref0(objectElements)
      .skip(before: char('{').trim(), after: char('}').trim());
  Parser<Object?> objectElements() =>
      ref0(objectElement).starSeparated(char(',').trim());
  Parser<Object?> objectElement() => seq3(
    ref0(stringToken),
    char(':').trim(),
    ref0(value),
  ).map3((key, _, value) => MapEntry(key, value));

  Parser<Object?> array() => ref0(arrayElements)
      .skip(before: char('[').trim(), after: char(']').trim());
  Parser<Object?> arrayElements() =>
      ref0(value).starSeparated(char(',').trim());

  Parser<Object?> trueToken() => string('true').trim().map((_) => true);
  Parser<Object?> falseToken() => string('false').trim().map((_) => false);
  Parser<Object?> nullToken() => string('null').trim().map((_) => null);

  Parser<Object?> stringToken() => ref0(characterPrimitive)
      .star()
      .skip(before: char('"'), after: char('"'))
      .trim();
  Parser<Object?> characterPrimitive() => [
    ref0(characterNormal),
    ref0(characterEscape),
    ref0(characterUnicode),
  ].toChoiceParser();
  Parser<Object?> characterNormal() => pattern('^"\\');
  Parser<Object?> characterEscape() => seq2(char('\\'), anyOf('"\\/bfnrt'));
  Parser<Object?> characterUnicode() =>
      seq2(string('\\u'), pattern('0-9A-Fa-f').timesString(4));

  Parser<Object?> numberToken() =>
      ref0(numberPrimitive).flatten(message: 'number expected').trim();
  Parser<Object?> numberPrimitive() => [
    char('-').optional(),
    [char('0'), digit().plus()].toChoiceParser(),
    [char('.'), digit().plus()].toSequenceParser().optional(),
    [anyOf('eE'), anyOf('-+').optional(), digit().plus()]
        .toSequenceParser()
        .optional(),
  ].toSequenceParser();
}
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

final class _WorkbenchApp {
  final _menuNewBtn =
      document.getElementById('menu-new-btn') as HTMLButtonElement;
  final _menuOpenBtn =
      document.getElementById('menu-open-btn') as HTMLButtonElement;
  final _menuOpenPanel =
      document.getElementById('menu-open-panel') as HTMLElement;
  final _menuImportBtn =
      document.getElementById('menu-import-btn') as HTMLButtonElement;
  final _menuExportBtn =
      document.getElementById('menu-export-btn') as HTMLButtonElement;
  final _savedList = document.getElementById('saved-list') as HTMLElement;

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
  final _railroadOutput =
      document.getElementById('railroad-output') as HTMLElement;

  final _dgLayout = document.getElementById('dg-layout') as HTMLSelectElement;
  final _dgCopyDotBtn =
      document.getElementById('dg-copy-dot-btn') as HTMLButtonElement;
  final _depsOutput = document.getElementById('deps-output') as HTMLElement;

  final _analysisOutput =
      document.getElementById('analysis-output') as HTMLElement;
  final _linterOutput = document.getElementById('linter-output') as HTMLElement;

  final _pgRuleSelect =
      document.getElementById('pg-rule-select') as HTMLSelectElement;
  final _pgRulesOnly =
      document.getElementById('pg-rules-only') as HTMLInputElement;
  final _pgStats = document.getElementById('pg-stats') as HTMLElement;
  final _pgInput = document.getElementById('pg-input') as HTMLTextAreaElement;
  final _pgResult = document.getElementById('pg-result') as HTMLElement;
  final _pgTrace = document.getElementById('pg-trace') as HTMLElement;
  final _pgDiagnose = document.getElementById('pg-diagnose') as HTMLElement;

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
  final _exportTextarea =
      document.getElementById('export-textarea') as HTMLTextAreaElement;
  final _exportCopyBtn =
      document.getElementById('export-copy-btn') as HTMLButtonElement;
  final _exportDownloadBtn =
      document.getElementById('export-download-btn') as HTMLButtonElement;

  GrammarModel? _model;
  CompiledGrammar? _compiled;
  DependencyGraphModel? _depGraph;
  String? _selectedRule;
  String _currentGrammarName = 'Arithmetic';
  String? _savedName;
  String _exportKind = 'dart';
  Timer? _compileTimer;
  Timer? _pgTimer;
  Timer? _toastTimer;

  void start() {
    _wireMenus();
    _wireTabs();
    _wireEvents();
    _renderSavedList();
    if (!_tryLoadFromHash() && !_tryRestoreLastSaved()) {
      _loadPreset('expr');
    }
  }

  void _closeMenus() {
    _menuOpenPanel.hidden = true.toJS;
    _menuOpenBtn.setAttribute('aria-expanded', 'false');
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
      _setGrammarIdentity(null);
      _grammarEditor.value = _newStarterGrammar;
      _pgInput.value = '42';
      _compileFromEditor(name: _currentGrammarName);
      _grammarNameInput.focus();
    });

    _menuOpenBtn.onClick.listen((event) {
      event.stopPropagation();
      _renderSavedList();
      _toggleMenu(_menuOpenBtn, _menuOpenPanel);
    });

    final presetButtons = document.querySelectorAll('[data-preset]');
    for (var i = 0; i < presetButtons.length; i++) {
      final btn = presetButtons.item(i) as HTMLElement;
      final key = btn.getAttribute('data-preset') ?? '';
      btn.onClick.listen((_) {
        _closeMenus();
        _loadPreset(key);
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
        if ((event as KeyboardEvent).key == 'Escape') {
          _closeMenus();
        }
      }).toJS,
    );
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
        _exportKind = et.getAttribute('data-export') ?? 'dart';
        for (var j = 0; j < exportTabs.length; j++) {
          final other = exportTabs.item(j) as HTMLElement;
          other.classList.toggle('active', other == et);
        }
        _refreshExportModal();
      });
    }
  }

  void _wireEvents() {
    _helpBtn.onClick.listen((_) => _helpDialog.showModal());
    _aboutBtn.onClick.listen((_) => _aboutDialog.showModal());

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
      _updateHighlight();
      _compileTimer?.cancel();
      _compileTimer = Timer(const Duration(milliseconds: 200), () {
        _compileFromEditor();
        _autoSave();
      });
    });

    void syncRuleFromCursor(Event _) {
      final rule = _ruleAtEditorCursor();
      if (rule != null && rule != _selectedRule) {
        _selectRule(rule, revealInEditor: false);
      }
    }

    _grammarEditor.onClick.listen(syncRuleFromCursor);
    _grammarEditor.onKeyUp.listen(syncRuleFromCursor);

    _ruleFilter.onInput.listen((_) => _renderRuleList());

    _dgLayout.onChange.listen((_) => _renderDependencyGraph());
    _dgCopyDotBtn.onClick.listen((_) {
      final dg = _depGraph;
      if (dg == null) return;
      _copyText(exportDependencyDot(dg), 'DOT graph copied');
    });

    _enableDragPan(_railroadOutput);
    _enableDragPan(_depsOutput);

    _pgRuleSelect.onChange.listen((_) => _runPlayground());
    _pgRulesOnly.onChange.listen((_) => _runPlayground());
    _pgInput.onInput.listen((_) {
      _pgTimer?.cancel();
      _pgTimer = Timer(const Duration(milliseconds: 160), () {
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
      final file = files.item(0);
      if (file == null) return;
      _importFileName.textContent = file.name;
      final text = (await file.text().toDart).toDart;
      _importTextarea.value = text;
      if (file.name.endsWith('.dart')) {
        _importFormat.value = 'dart';
      } else if (file.name.endsWith('.peg') || file.name.endsWith('.ebnf')) {
        _importFormat.value = 'peg';
      }
    });

    _importApplyBtn.onClick.listen((_) => _applyImport());

    _exportCopyBtn.onClick.listen((_) {
      _copyText(_exportTextarea.value, 'Export copied');
    });
    _exportDownloadBtn.onClick.listen((_) {
      final (ext, mime) = switch (_exportKind) {
        'dart' => ('dart', 'text/plain'),
        'peg' => ('peg', 'text/plain'),
        'svg' => ('svg', 'image/svg+xml'),
        'dot' => ('dot', 'text/vnd.graphviz'),
        'mermaid' => ('mmd', 'text/plain'),
        _ => ('txt', 'text/plain'),
      };
      _downloadText('$_currentGrammarName.$ext', _exportTextarea.value, mime);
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

  void _updateHighlight() {
    _grammarHighlight.innerHTML =
        '${highlightPegHtml(_grammarEditor.value, selectedRule: _selectedRule)}\n'
            .toJS;
    _grammarHighlight.scrollTop = _grammarEditor.scrollTop;
    _grammarHighlight.scrollLeft = _grammarEditor.scrollLeft;
  }

  void _revealRuleInEditor(String name) {
    final pattern = RegExp(
      '^\\s*${RegExp.escape(name)}(?:\\s*\\([^)]*\\))?\\s*(?:<-|::=|=)',
    );
    final lines = _grammarEditor.value.split('\n');
    for (var i = 0; i < lines.length; i++) {
      if (pattern.hasMatch(lines[i])) {
        const lineHeight = 20.0;
        final target = (i * lineHeight - _grammarEditor.clientHeight / 3).clamp(
          0.0,
          double.infinity,
        );
        _grammarEditor.scrollTop = target;
        _grammarHighlight.scrollTop = target;
        break;
      }
    }
  }

  String? _ruleAtEditorCursor() {
    final text = _grammarEditor.value;
    final caret = _grammarEditor.selectionStart.clamp(0, text.length);
    final lineEnd = text.indexOf('\n', caret);
    final upToLineEnd = lineEnd == -1 ? text : text.substring(0, lineEnd);
    final lines = upToLineEnd.split('\n');
    final pattern = RegExp(
      r'^\s*([a-zA-Z_][a-zA-Z0-9_-]*)(?:\s*\([^)]*\))?\s*(?:<-|::=|=)',
    );
    for (var i = lines.length - 1; i >= 0; i--) {
      final match = pattern.firstMatch(lines[i]);
      if (match != null) {
        final name = match.group(1);
        if (name != null && _model?.ruleByName(name) != null) {
          return name;
        }
      }
    }
    return null;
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
          window.localStorage.setItem(_activeStorageKey, name);
          _setGrammarIdentity(name);
          _grammarEditor.value = entry.grammar;
          _pgInput.value = entry.input;
          _compileFromEditor(name: name);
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

  void _applyImport() {
    final source = _importTextarea.value.trim();
    if (source.isEmpty) {
      _importError.hidden = false.toJS;
      _importError.textContent = 'Paste a grammar before importing.';
      return;
    }
    var format = _importFormat.value;
    if (format == 'auto') {
      format =
          source.contains('extends GrammarDefinition') ||
              source.contains('Parser<')
          ? 'dart'
          : 'peg';
    }
    try {
      final model = format == 'dart'
          ? importDartGrammar(source)
          : parsePeg(source, name: 'ImportedGrammar');
      if (model.rules.isEmpty) {
        _importError.hidden = false.toJS;
        _importError.textContent = model.diagnostics.isEmpty
            ? 'No grammar rules found.'
            : model.diagnostics.first.message;
        return;
      }
      _importError.hidden = true.toJS;
      _importDialog.close();
      _setGrammarIdentity(null);
      _applyModel(model);
      _showToast(
        'Imported ${model.rules.length} rules from ${format.toUpperCase()}',
      );
    } on ParserException catch (error) {
      _importError.hidden = false.toJS;
      _importError.textContent =
          '${error.message} at ${error.failure.toPositionString()}';
    }
  }

  void _applyModel(GrammarModel model) {
    _grammarEditor.value = printPeg(model);
    _updateHighlight();
    _compileModel(model);
  }

  void _compileFromEditor({String? name}) {
    _updateHighlight();
    final source = _grammarEditor.value;
    try {
      final model = parsePeg(source, name: name ?? _currentGrammarName);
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

    if (_selectedRule == null || model.ruleByName(_selectedRule!) == null) {
      _selectedRule = compiled.startRule;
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

    _lintBadge.textContent = '${compiled.lintIssues.length}';
    _lintBadge.className =
        'wb-pill '
        '${errors > 0
            ? 'wb-pill-error'
            : warnings > 0
            ? 'wb-pill-warn'
            : 'wb-pill-ok'}';

    _renderDiagnostics(compiled.diagnostics);
    _renderRuleList();
    _populatePlaygroundRules(model, compiled.startRule);
    _renderRailroad();
    _renderDependencyGraph();
    _renderAnalysis();
    _renderLinter();
    _runPlayground();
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

    final html = StringBuffer();
    for (final rule in filtered) {
      final isSelected = rule.name == _selectedRule;
      final analysis = compiled.analyzeRule(rule.name);
      final isStart = rule.name == compiled.startRule;
      final isNullable = analysis?.isNullable ?? false;
      final isCycle =
          depGraph.cycleRules.contains(rule.name) ||
          (analysis?.cycleSet.isNotEmpty ?? false);
      final lintCount = analysis?.lintIssues.length ?? 0;
      html.writeln(
        '<li class="wb-rule-item${isSelected ? ' active' : ''}" '
        'data-rule="${escapeHtml(rule.name)}">'
        '<span>${escapeHtml(rule.name)}'
        '${rule.parameters.isNotEmpty ? '(${rule.parameters.join(',')})' : ''}</span>'
        '<span class="wb-rule-badges">'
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
        item.onClick.listen((_) => _selectRule(name));
      }
    }
  }

  void _selectRule(String name, {bool revealInEditor = true}) {
    if (_model?.ruleByName(name) == null) return;
    _selectedRule = name;
    _selectedRuleStatus.textContent = 'Rule: $name';
    _updateHighlight();
    _renderRuleList();
    _ruleList.querySelector('.wb-rule-item.active')?.scrollIntoView();
    _renderRailroad(scrollToSelected: true);
    _renderDependencyGraph();
    _renderAnalysis();
    _syncPlaygroundRuleHighlight();
    if (revealInEditor) {
      _revealRuleInEditor(name);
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
    final resultLinks = _pgResult.querySelectorAll('.wb-rule-link[data-rule]');
    for (var i = 0; i < resultLinks.length; i++) {
      final link = resultLinks.item(i) as HTMLElement;
      link.classList.toggle(
        'active',
        selected != null && link.getAttribute('data-rule') == selected,
      );
    }
    final diagLinks = _pgDiagnose.querySelectorAll('.wb-rule-link[data-rule]');
    for (var i = 0; i < diagLinks.length; i++) {
      final link = diagLinks.item(i) as HTMLElement;
      link.classList.toggle(
        'active',
        selected != null && link.getAttribute('data-rule') == selected,
      );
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
    var startX = 0;
    var startY = 0;
    var startLeft = 0.0;
    var startTop = 0.0;

    canvas.onMouseDown.listen((event) {
      if (event.button != 0) return;
      isDown = true;
      didDrag = false;
      startX = event.clientX;
      startY = event.clientY;
      startLeft = canvas.scrollLeft;
      startTop = canvas.scrollTop;
    });

    window.addEventListener(
      'mousemove',
      ((Event raw) {
        if (!isDown) return;
        final event = raw as MouseEvent;
        final dx = event.clientX - startX;
        final dy = event.clientY - startY;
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

  void _renderDependencyGraph() {
    final dg = _depGraph;
    if (dg == null) return;
    final prevLeft = _depsOutput.scrollLeft;
    final prevTop = _depsOutput.scrollTop;
    final layout = switch (_dgLayout.value) {
      'stress' => DependencyLayoutKind.stress,
      'tree' => DependencyLayoutKind.tree,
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
      final owner = _findOwningRule(compiled, issue.parser);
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

  String? _findOwningRule(CompiledGrammar compiled, Parser target) {
    if (target is LabeledParser && compiled.rules.containsKey(target.label)) {
      return target.label;
    }
    for (final entry in compiled.rules.entries) {
      if (compiled.analyzer.allChildren(entry.value).contains(target)) {
        return entry.key;
      }
    }
    return null;
  }

  void _populatePlaygroundRules(GrammarModel model, String startRule) {
    final previous = _pgRuleSelect.value;
    _pgRuleSelect.innerHTML = [
      for (final rule in model.rules)
        if (rule.parameters.isEmpty)
          '<option value="${escapeHtml(rule.name)}">${escapeHtml(rule.name)}</option>',
    ].join().toJS;
    if (previous.isNotEmpty && model.ruleByName(previous) != null) {
      _pgRuleSelect.value = previous;
    } else {
      _pgRuleSelect.value = startRule;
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

    _pgStats.textContent =
        '${result.steps} steps · ${result.elapsedMicroseconds} µs';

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
      if (result.traceEntries.isNotEmpty) {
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

    // Trace tab
    if (result.traceEntries.isEmpty) {
      _pgTrace.innerHTML =
          '<span class="wb-muted">No trace events captured.</span>'.toJS;
    } else {
      final out = StringBuffer();
      for (final entry in result.traceEntries) {
        final pad = '  ' * entry.level;
        final cls = entry.succeeded ? 'wb-trace-ok' : 'wb-trace-fail';
        final detail = entry.succeeded
            ? (entry.valuePreview ?? '')
            : (entry.message ?? 'failed');
        final isRuleMatch = entry.isRule && entry.label == _selectedRule;
        final ruleAttr = entry.isRule
            ? ' data-rule="${escapeHtml(entry.label)}"'
            : '';
        out.writeln(
          '<div class="wb-trace-row${isRuleMatch ? ' wb-trace-row-match' : ''}" '
          'data-start="${entry.start}" data-stop="${entry.stop}" '
          'data-ok="${entry.succeeded ? '1' : '0'}"$ruleAttr>$pad'
          '<span class="$cls">${entry.succeeded ? '✓' : '✗'} ${escapeHtml(entry.label)}</span> '
          '<span class="wb-trace-span">[${entry.start}..${entry.stop}]</span> '
          '${escapeHtml(detail)}</div>',
        );
      }
      if (result.traceTruncated) {
        out.writeln(
          '<div class="wb-muted">Trace truncated to protect browser responsiveness.</div>',
        );
      }
      _pgTrace.innerHTML = out.toString().toJS;
      _wireTraceRowClicks(input.length);
    }

    // Diagnose tab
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
      out.writeln(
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
        out.writeln(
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

    _syncPlaygroundRuleHighlight();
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
                final owner = _findOwningRule(compiled, issue.parser);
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
    _exportTextarea.value = switch (_exportKind) {
      'dart' => exportDartGrammar(model),
      'peg' => printPeg(model),
      'svg' => _currentRailroadSvg(),
      'dot' => exportDependencyDot(dg),
      'mermaid' => exportDependencyMermaid(dg),
      'share' => _buildShareUrl(),
      _ => '',
    };
  }

  String _buildShareUrl() {
    final payload = jsonEncode({
      'n': _currentGrammarName,
      'g': _grammarEditor.value,
      'i': _pgInput.value,
    });
    final encoded = base64Url.encode(utf8.encode(payload));
    final base = window.location.href.split('#').first;
    final url = '$base#g=$encoded';
    window.history.replaceState(null, '', '#g=$encoded');
    return url;
  }

  bool _tryLoadFromHash() {
    final hash = window.location.hash;
    if (!hash.startsWith('#g=')) return false;
    try {
      final raw = utf8.decode(base64Url.decode(hash.substring(3)));
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, Object?>) {
        final g = decoded['g'];
        final i = decoded['i'];
        if (g is String && g.trim().isNotEmpty) {
          _setGrammarIdentity(null);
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
    _toastTimer = Timer(const Duration(seconds: 3), () {
      _statusToast.hidden = true.toJS;
    });
  }
}

void main() {
  initShared();
  _WorkbenchApp().start();
}
