import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart';

import 'helpers.dart';

/// Built-in starter grammar for `File → New`.
const newStarterGrammar = '''// New grammar
start = expr eof
expr = digit+
''';

/// Default example loaded when no saved grammar or share URL is active.
const defaultExampleId = 'arithmetic';

/// Size grouping for curated workbench examples.
enum ExampleCategory {
  /// Compact grammars (5–20 rules) ideal for quick exploration.
  small('Small'),

  /// Mid-sized language and format grammars (20–50 rules).
  medium('Medium'),

  /// Full document and programming language grammars (80+ rules).
  large('Large');

  new(this.label);

  /// Display heading used in the `File → Examples` submenu.
  final String label;
}

/// Lightweight metadata entry for a lazy-loaded JSON grammar example.
final class WorkbenchExample {
  /// Creates a [WorkbenchExample] catalog entry.
  const new({
    required this.id,
    required this.title,
    required this.category,
    required this.ruleCount,
  });

  /// File stem under `examples/<id>.json`.
  final String id;

  /// Human-readable title displayed in the `File → Examples` menu.
  final String title;

  /// Size category grouping.
  final ExampleCategory category;

  /// Approximate number of production rules shown as a compact menu hint.
  final int ruleCount;

  /// Relative URL to fetch this example's JSON definition.
  String get url => 'examples/$id.json';
}

/// Loaded payload of a curated JSON example.
final class LoadedExample {
  /// Creates a [LoadedExample].
  const new({
    required this.name,
    required this.grammar,
    required this.input,
    this.testCases = const [],
  });

  /// Default grammar name.
  final String name;

  /// Workbench PEG grammar source.
  final String grammar;

  /// Default playground sample input.
  final String input;

  /// Curated positive/negative test cases bundled with the example.
  final List<GrammarTestCase> testCases;
}

/// Curated catalog of self-contained, verified workbench examples spanning
/// small data formats through full programming languages.
const workbenchExamples = <WorkbenchExample>[
  WorkbenchExample(
    id: 'arithmetic',
    title: 'Arithmetic Expressions',
    category: ExampleCategory.small,
    ruleCount: 6,
  ),
  WorkbenchExample(
    id: 'csv',
    title: 'CSV (RFC 4180)',
    category: ExampleCategory.small,
    ruleCount: 5,
  ),
  WorkbenchExample(
    id: 'datetime',
    title: 'Date-Time (RFC 3339)',
    category: ExampleCategory.small,
    ruleCount: 14,
  ),
  WorkbenchExample(
    id: 'uri',
    title: 'URI (RFC 3986)',
    category: ExampleCategory.small,
    ruleCount: 11,
  ),
  WorkbenchExample(
    id: 'prolog',
    title: 'Prolog',
    category: ExampleCategory.small,
    ruleCount: 14,
  ),
  WorkbenchExample(
    id: 'gedcom',
    title: 'GEDCOM Genealogy',
    category: ExampleCategory.small,
    ruleCount: 16,
  ),
  WorkbenchExample(
    id: 'json',
    title: 'JSON (Typed Dart)',
    category: ExampleCategory.small,
    ruleCount: 17,
  ),
  WorkbenchExample(
    id: 'regexp',
    title: 'Regular Expressions',
    category: ExampleCategory.small,
    ruleCount: 18,
  ),
  WorkbenchExample(
    id: 'lisp',
    title: 'Lisp / S-Expressions',
    category: ExampleCategory.medium,
    ruleCount: 21,
  ),
  WorkbenchExample(
    id: 'bibtex',
    title: 'BibTeX',
    category: ExampleCategory.medium,
    ruleCount: 30,
  ),
  WorkbenchExample(
    id: 'pascal',
    title: 'Pascal',
    category: ExampleCategory.medium,
    ruleCount: 47,
  ),
  WorkbenchExample(
    id: 'markdown',
    title: 'Markdown',
    category: ExampleCategory.large,
    ruleCount: 81,
  ),
  WorkbenchExample(
    id: 'smalltalk',
    title: 'Smalltalk-80',
    category: ExampleCategory.large,
    ruleCount: 90,
  ),
  WorkbenchExample(
    id: 'dart',
    title: 'Dart Language',
    category: ExampleCategory.large,
    ruleCount: 263,
  ),
];

final Map<String, LoadedExample> _exampleCache = {};

/// Finds a catalog entry by [id], or `null` if unknown.
WorkbenchExample? exampleById(String id) {
  for (final example in workbenchExamples) {
    if (example.id == id) return example;
  }
  return null;
}

/// Fetches and caches a curated example JSON file on demand.
Future<LoadedExample> loadWorkbenchExample(String id) async {
  final cached = _exampleCache[id];
  if (cached != null) return cached;
  final meta = exampleById(id);
  if (meta == null) {
    throw ArgumentError.value(id, 'id', 'Unknown workbench example');
  }
  final response = await window.fetch(meta.url.toJS).toDart;
  if (!response.ok) {
    final detail = response.statusText.isEmpty ? '' : ' ${response.statusText}';
    throw StateError(
      'Failed to load ${meta.url}: HTTP ${response.status}$detail',
    );
  }
  final text = (await response.text().toDart).toDart;
  final decoded = jsonDecode(text);
  if (decoded is! Map<String, Object?>) {
    throw FormatException('Invalid example JSON in ${meta.url}');
  }
  final grammar = decoded['grammar'];
  if (grammar is! String || grammar.trim().isEmpty) {
    throw FormatException('Missing grammar field in ${meta.url}');
  }
  final name = decoded['name'];
  final input = decoded['input'];
  final loaded = LoadedExample(
    name: name is String && name.trim().isNotEmpty ? name.trim() : meta.title,
    grammar: grammar,
    input: input is String ? input : '',
    testCases: parseTestCasesJson(decoded['testCases']),
  );
  _exampleCache[id] = loaded;
  return loaded;
}
