# PetitParser Examples

[![Pub Package](https://img.shields.io/pub/v/petitparser_examples.svg)](https://pub.dev/packages/petitparser_examples)
[![Build Status](https://github.com/petitparser/dart-petitparser-examples/actions/workflows/dart.yml/badge.svg?branch=main)](https://github.com/petitparser/dart-petitparser-examples/actions/workflows/dart.yml)
[![Code Coverage](https://codecov.io/gh/petitparser/dart-petitparser-examples/branch/main/graph/badge.svg?token=NVECPJQD87)](https://codecov.io/gh/petitparser/dart-petitparser-examples)
[![GitHub Issues](https://img.shields.io/github/issues/petitparser/dart-petitparser-examples.svg)](https://github.com/petitparser/dart-petitparser-examples/issues)
[![GitHub Forks](https://img.shields.io/github/forks/petitparser/dart-petitparser-examples.svg)](https://github.com/petitparser/dart-petitparser-examples/network)
[![GitHub Stars](https://img.shields.io/github/stars/petitparser/dart-petitparser-examples.svg)](https://github.com/petitparser/dart-petitparser-examples/stargazers)
[![GitHub License](https://img.shields.io/badge/license-MIT-blue.svg)](https://raw.githubusercontent.com/petitparser/dart-petitparser-examples/main/LICENSE)

A collection of real-world grammars, evaluators, interactive tools, and performance benchmarks illustrating [PetitParser for Dart](https://pub.dev/packages/petitparser).

This package showcases how to model domain-specific notations, standard interchange formats, and full programming languages directly in plain Dart.

## Highlights

- **Grammar Catalog**: Practical parser definitions ranging from small data formats like JSON, BibTeX (with streaming via `package:petitparser/stream.dart` and LaTeX decoding), GEDCOM (with an editable genealogy object model, syntax highlighting, and family tree visualizations), CSV/TSV, and URIs to full programming languages such as Pascal, Python, Smalltalk, and Dart, as well as CommonMark/GFM Markdown (with AST-driven syntax highlighting and HTML rendering).
- **Interpreters and Evaluators**: Working interpreters for Prolog with SLD-resolution search and Lisp with lexical scoping and native functions, plus an expression evaluator and WebGL 2D/3D math plotter.
- **Automata Engine**: Regular expression parser compiling abstract syntax trees directly into non-deterministic finite automata for pattern matching.
- **Interactive Tools**: Ready-to-use console command line REPLs and browser playgrounds, including an XML SAX/DOM and XPath 3.1 explorer.
- **Performance Benchmarks**: Microbenchmarks measuring standard parsing, fast non-capturing parsing, and comparisons with native platform parsers.

## Installation

Add PetitParser and the examples package to your project dependencies:

```bash
dart pub add petitparser petitparser_examples
```

## Grammars

### BibTeX

Parses [BibTeX](https://en.wikipedia.org/wiki/BibTeX) files into sealed, strongly typed `BibTeXNode` objects (`BibTeXEntry`, `BibTeXString`, `BibTeXPreamble`, `BibTeXComment`), with lazy LaTeX accent/HTML-entity decoding via `normalizeFieldValue` and lazy/chunked streaming via `bibtexNodeParser` and `package:petitparser/stream.dart`.

```dart
import 'package:petitparser_examples/bibtex.dart';

void main() {
  final parser = BibTeXDefinition().build();
  final result = parser.parse(r'''
@inproceedings{Reng10c,
  title = "Practical Dynamic Grammars for Dynamic Languages",
  author = "Lukas Renggli and Stéphane Ducasse and Tudor Gîrba and Oscar Nierstrasz",
  year = 2010
}''');

  final entry = result.value.whereType<BibTeXEntry>().single;
  print(entry.key);      // Reng10c
  print(entry.type);     // inproceedings
  print(entry['title']); // Practical Dynamic Grammars for Dynamic Languages
}
```

Try the interactive [BibTeX Browser & Search](https://petitparser.github.io/examples/bibtex/bibtex.html) to download, search, filter, and export citations from real-world `.bib` files directly in the browser.

### Dart

A comprehensive implementation of the Dart 3 grammar and parser producing strongly-typed Abstract Syntax Trees (ASTs). Supports records, patterns, switch expressions, class modifiers, enhanced enums, extension types, shorthand `new`/`factory` constructors, null-aware collection elements, and null safety.

```dart
import 'package:petitparser_examples/dart.dart';

void main() {
  final unit = parseDart('void main() => print("Hello, Dart!");');
  print(unit.declarations.first); // FunctionDeclarationNode(main)
}
```

Try the interactive [Dart Grammar Visualizer](https://petitparser.github.io/examples/dart/dart.html) to parse Dart code and explore its AST in the browser.

### GEDCOM

Parses [GEDCOM](https://gedcom.io/) (5.5 / 5.5.1 / 7.0) genealogy files into a lossless, editable `GedcomDocument` backed by `GedcomRecord` trees with source offsets, strongly-typed domain views (`GedcomIndividual`, `GedcomFamily`, `GedcomEvent`, `GedcomName`, `GedcomDate`, `GedcomSource`, `GedcomNote`), AST-driven syntax highlighting, validation, and family tree graphing/layout.

```dart
import 'package:petitparser_examples/gedcom.dart';

void main() {
  final doc = parseGedcom('''
0 HEAD
1 GEDC
2 VERS 5.5.1
0 @I1@ INDI
1 NAME Augusta Ada /Byron/ Countess of Lovelace
1 SEX F
1 BIRT
2 DATE 10 DEC 1815
2 PLAC London, England
0 TRLR
''');

  final ada = doc.individuals.single;
  print(ada.displayName);      // Augusta Ada Byron Countess of Lovelace
  print(ada.birth?.date?.year); // 1815
  print(ada.birth?.place);     // London, England
}
```

Try the interactive [Family Tree Editor](https://petitparser.github.io/examples/gedcom/gedcom.html) to edit, validate, navigate, and visualize `.ged` files in the browser.

### JSON

A complete implementation of the [JSON specification](https://json.org/). Transforms JSON text into native Dart maps, lists, strings, numbers, booleans, and null values.

```dart
import 'package:petitparser_examples/json.dart';

void main() {
  final data = parseJson(
    '{"name": "PetitParser", "tags": ["dart", "parser"], "active": true}',
  );
  print(data); // {name: PetitParser, tags: [dart, parser], active: true}
}
```

Try the interactive [JSON Parser & Benchmark](https://petitparser.github.io/examples/json/json.html) to compare PetitParser's pure-Dart JSON grammar against the platform native parser.

### Lisp

A Lisp grammar and tree-walking evaluator supporting symbols, numbers, strings, quoted forms, lexical closures, and native functions.

```dart
import 'package:petitparser_examples/lisp.dart';

void main() {
  final environment = NativeEnvironment();
  final result = evalString(lispParser, environment, '(+ 1 (* 2 3))');
  print(result); // 7
}
```

Run the interactive console REPL:

```bash
dart run bin/lisp/lisp.dart
```

Or try the interactive [Lisp Interpreter](https://petitparser.github.io/examples/lisp/lisp.html) in the browser.

### Markdown

A CommonMark and GitHub Flavored Markdown (GFM) parser producing strongly-typed Abstract Syntax Trees (ASTs), with support for converting documents to HTML and syntax highlighting.

```dart
import 'package:petitparser_examples/markdown.dart';

void main() {
  final document = parseMarkdown('# Hello World\n\nThis is **bold** text.');
  print(document.blocks.first); // HeadingNode(level: 1, content: TextNode("Hello World"))

  final html = markdownToHtml('# Hello World\n\nThis is **bold** text.');
  print(html); // <h1>Hello World</h1>\n<p>This is <strong>bold</strong> text.</p>
}
```

Try the interactive [Markdown Parser & Syntax Highlighter](https://petitparser.github.io/examples/markdown/markdown.html) for live in-browser preview, syntax highlighting, and HTML rendering.

### Math

A mathematical expression evaluator built using `ExpressionBuilder`. Handles operator precedence, associativity, parentheses, variables, and standard mathematical functions.

```dart
import 'package:petitparser_examples/math.dart';

void main() {
  final expression = mathParser.parse('sqrt(16) + 2 ^ 3').value;
  print(expression.eval({})); // 12.0
}
```

Try the interactive [Math Evaluator](https://petitparser.github.io/examples/math/eval.html) or the WebGL 2D & 3D [Math Plotter](https://petitparser.github.io/examples/math/plot.html) in the browser.

### Pascal

A grammar for Pascal following the 1978 Apple Pascal Standard.

```dart
import 'package:petitparser/petitparser.dart';
import 'package:petitparser_examples/pascal.dart';

void main() {
  final parser = PascalParserDefinition().build();
  final result = parser.parse('''
program HelloWorld;
begin
  writeln('Hello, World!');
end.
''');
  print(result is Success); // true
}
```

Try the interactive [Pascal Grammar Visualizer](https://petitparser.github.io/examples/pascal/pascal.html) to inspect Pascal ASTs in the browser.

### Prolog

A Prolog grammar and inference engine supporting facts, rules, unification, and variable substitution.

```dart
import 'package:petitparser_examples/prolog.dart';

void main() {
  final db = Database.parse('''
parent(bob, ann).
parent(bob, pat).
sibling(X, Y) :- parent(Z, X), parent(Z, Y).
''');
  final query = Term.parse('sibling(ann, S)');
  for (final solution in db.query(query)) {
    print(solution); // sibling(ann, ann), sibling(ann, pat)
  }
}
```

Run the interactive console REPL:

```bash
dart run bin/prolog/prolog.dart
```

Or try the interactive [Prolog Interpreter](https://petitparser.github.io/examples/prolog/prolog.html) in the browser.

### Python

A grammar and parser for modern Python 3.12+ source code producing strongly-typed Abstract Syntax Trees (ASTs). Supports match/case pattern matching, PEP 695 type parameter syntax, walrus operator, f-strings, exception groups, async/await, and indentation-based suite parsing.

```dart
import 'package:petitparser_examples/python.dart';

void main() {
  final module = parsePython('def add(a: int, b: int) -> int:\n    return a + b\n');
  print(module.body.first); // FunctionDefNode(name: add, args: ..., body: 1)
}
```

Try the interactive [Python AST Visualizer](https://petitparser.github.io/examples/python/python.html) to parse and inspect Python syntax trees in the browser.

### Regular Expressions

A parser and compiler for regular expressions. Compiles parsed patterns into non-deterministic finite automata supporting concatenation, alternation, repetition, and character classes.

```dart
import 'package:petitparser_examples/regexp.dart';

void main() {
  final nfa = Nfa.fromString(r'a*b+');
  print(nfa.matchAsPrefix('aaab') != null); // true
  print(nfa.matchAsPrefix('b') != null);    // true
  print(nfa.matchAsPrefix('a') != null);    // false
}
```

Try the interactive [RegExp Playground](https://petitparser.github.io/examples/regexp/regexp.html) to visualize ASTs, NFA transition tables, and pattern matches in the browser.

### Smalltalk

A complete Smalltalk grammar exported from the original PetitParser implementation in Smalltalk, foundational to the [Helvetia Language Workbench](https://www.lukas-renggli.ch/smalltalk/helvetia).

```dart
import 'package:petitparser/petitparser.dart';
import 'package:petitparser_examples/smalltalk.dart';

void main() {
  final parser = SmalltalkParserDefinition().build();
  final result = parser.parse('''
example
  1 to: 10 do: [ :i | Transcript show: i printString ]
''');
  print(result is Success); // true
}
```

Try the interactive [Smalltalk Grammar Visualizer](https://petitparser.github.io/examples/smalltalk/smalltalk.html) to inspect Smalltalk ASTs in the browser.

### Tabular (CSV and TSV)

A configurable parser definition for delimited text formats with support for custom delimiters, quotation characters, and escaping rules.

```dart
import 'package:petitparser_examples/tabular.dart';

void main() {
  final csv = TabularDefinition.csv().build();
  final result = csv.parse(
    'language,paradigm\nDart,multi-paradigm\nSmalltalk,object-oriented',
  );
  print(result.value);
  // [[language, paradigm], [Dart, multi-paradigm], [Smalltalk, object-oriented]]
}
```

Try the interactive [Tabular Text Parser](https://petitparser.github.io/examples/tabular/tabular.html) for CSV and TSV parsing in the browser.

### URI

Decomposes RFC-3986 URI strings into structured components including scheme, authority, user info, host, port, path, query parameters, and fragments.

```dart
import 'package:petitparser_examples/uri.dart';

void main() {
  final result = uri.parse(
    'https://user:pass@example.com:8080/path/to/page?lang=en#heading',
  );
  print(result.value.scheme);   // https
  print(result.value.hostname); // example.com
  print(result.value.port);     // 8080
  print(result.value.path);     // /path/to/page
}
```

Try the interactive [URI Parser](https://petitparser.github.io/examples/uri/uri.html) to decompose RFC-3986 URIs in the browser.

### Workbench

A revival of the original PetitParser Browser (*Practical Dynamic Grammars for Dynamic Languages*, Renggli et al., 2010):

- **Authoring & Refactoring:** Syntax-highlighted PEG/EBNF editor with Find & Replace, Toggle Line Comment, gutter error/warning markers, cursor `Ln:Col`, rename/inline/extract/sort/remove-unused refactorings, and undo/redo.
- **Import & Export:** Import Dart `GrammarDefinition` classes (including multi-file mixins via `lib/dart.dart`), RFC 5234 ABNF, ANTLR4 (`.g4`), and JSON IR; export Dart 3, Java, Kotlin, PEG/EBNF, JSON IR, Railroad/Dependency SVG, Graphviz DOT, and Mermaid, plus compressed shareable URLs that include test suites.
- **Visualization & Static Analysis:** Interactive Railroad diagrams, scoped Dependency Graphs (`±1`/`±2` hops), FIRST/FOLLOW/cycle inspection, Problems with `L:C` jump chips and quick fixes, live Optimizer with single-change apply and Railroad diffs, and a seeded random Example Generator.
- **Playground & Test Runner:** Step-bounded execution with Result (Tree/Raw), Trace, Diagnose, Profile, Backtrack Heatmap, Progress chart, and an inline-editable card-based Test Suite runner.

```dart
import 'package:petitparser_examples/workbench.dart';

void main() {
  final model = parsePeg('start = digit+ eof');
  final compiled = compileGrammar(model);
  final result = runPlayground(compiled, '1234');
  print(result.succeeded); // true
}
```

Try the interactive [Grammar Workbench](https://petitparser.github.io/examples/workbench/workbench.html) in the browser.

### XML

The `web/xml` directory demonstrates parsing XML documents into event streams, constructing DOM trees, pretty printing, and evaluating XPath 3.1 expressions using the [xml](https://pub.dev/packages/xml) package.

Try the interactive [XML & XPath Explorer](https://petitparser.github.io/examples/xml/xml.html) in the browser.

## Web Applications

Interactive browser playgrounds and visualization tools are located in the `web/` directory.

To run the web applications locally:

```bash
dart pub global activate webdev
webdev serve --release
```

Open `http://localhost:8080/` to browse the interactive playgrounds for BibTeX search & browsing, Dart grammar visualization, GEDCOM editing & family tree visualization, Grammar Workbench, JSON, Lisp, Markdown live rendering & syntax highlighting, Math evaluation, Math plotting, Pascal AST visualization, Prolog, Python AST visualization, Regular Expressions, Smalltalk, Tabular data, URI parsing, and XML.

## Benchmarks

Run performance benchmarks directly with the Dart CLI:

```bash
dart run --no-enable-asserts bin/benchmark/benchmark.dart
```

Each suite measures standard parsing throughput, fast non-capturing parse performance, and compares results against native implementations where available.

To run correctness verification without running the performance suite:

```bash
dart run bin/benchmark/benchmark.dart --no-benchmark
```

## Resources

- [PetitParser on pub.dev](https://pub.dev/packages/petitparser)
- [PetitParser GitHub Repository](https://github.com/petitparser/dart-petitparser)
- [API Documentation](https://pub.dev/documentation/petitparser_examples/latest/)
- [Project Website](https://petitparser.github.io/)
