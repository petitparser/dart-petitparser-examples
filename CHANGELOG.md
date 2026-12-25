# Changelog

## 7.4.0

- Update to PetitParser 7.4.
- Add a GEDCOM (5.5 / 5.5.1 / 7.0) parser, editable genealogy object model, kinship analysis, family tree graph layouts, syntax highlighter, and interactive web editor.
- Refactor BibTeX into a typed `BibTeXNode` AST with `#` string concatenation, LaTeX/HTML-entity normalization, streaming via `package:petitparser/stream.dart`, and an interactive streaming browser app.
- Improve parsers and evaluators across URI (adding IPv6 host support—thanks to Saiyam Verma—and stricter authority validation), RegExp, Prolog, Math, Dart, Smalltalk, and Python.
- Tighten public APIs, static typing, immutability, class modifiers, documentation, and CLI/benchmark tooling across examples.
- Refresh web demos with shared UI styles, improved XML/XPath handling, and interactive math plotter enhancements, and migrate the test suite to `package:checks` with 100% coverage across VM, Chrome JS, and Chrome Wasm.

## 7.3.0

- Update to Dart 3.14 and PetitParser 7.3.
- Refactor BibTeX into a typed `BibTeXNode` AST (`BibTeXEntry`, `BibTeXString`, `BibTeXPreamble`, `BibTeXComment`), `BibTeXField`, `normalizeFieldValue`, `#` string concatenation, broader macro/citation key support, streaming `bibtexNodeParser` using `package:petitparser/stream.dart`, and an end-to-end streaming BibTeX web app with keyword search.
- Support shorthand escape classes (`\d`, `\D`, `\w`, `\W`, `\s`, `\S`) inside RegExp character classes, isolate Prolog `termParser` variable scopes per parse, give exponentiation (`^`) higher precedence than unary prefix operators in the math parser, fix Dart postfix `!`, prefix `--`, null-aware indexing, and right-associative ternary conditional handling, fix Smalltalk negative radix, scaled decimal, and `d`/`q` exponent number parsing, and support all Python raw f-string prefixes (`fr`, `rf`, etc.) with reusable cached `parsePython` and balanced bracket-nesting rollback.
- Simplify and clarify public APIs: rename top-level parsers (`mathParser`, `bibtexNodeParser`, `regexpParser`), hide internal `HighlightSpan` and `LatexDecoderDefinition`, tighten class and mixin modifiers (`sealed`, `final`, `base`, `base mixin ... on Node`), narrow `HasSelector.arguments` to `List<Node>`, make Prolog `Database.rules` deeply unmodifiable and Lisp `Quote` immutable, replace the global Lisp `printer` with a `NativeEnvironment` constructor parameter, remove dead code, and expand dartdoc comments across ASTs and visitors.
- Improve web demos with HTML escaping, shared helpers/styles, aligned XML SAX/XPath namespace handling, touch gestures and responsive canvas sizing in the math plotter, and `<script type="text/markdown">` embedding.
- Migrate the test suite to `package:checks` and expand test coverage to 100% across VM, Chrome JS, and Chrome Wasm.

## 7.1.0

- Update to Dart 3.13 and PetitParser 7.1.
- Added CommonMark and GitHub Flavored Markdown (GFM) grammar, AST model, HTML renderer, and interactive playground.
- Added Python 3.12+ grammar, indentation-aware tokenizer, AST model, and web visualizer.
- Added WebGL 2D curve and 3D surface rendering to the Math Plotter demo with interactive orbit controls.
- Updated Dart grammar to full Dart 3 syntax (records, patterns, class modifiers) and added visualizer.
- Modernized example grammars to Dart 3 pattern matching, switch expressions, and modern combinators.
- Expanded automated test suites across all grammars, AST visitors, and CLI entry points.
- Numerous fixes, performance improvements, and refreshed web demos.

## 7.0.0

- Update to Dart 3.8 and PetitParser 7.0.
- Added Pascal, CSV example grammars.
- Numerous fixes and improvements.
- Better testing of grammars.

## 6.0.0

- Update to Dart 3.0 and PetitParser 6.0.
- Cleanup usage of deprecated code.
- Better test coverage.

## 5.4.0

- Upgrade to Dart 2.19 and PetitParser 5.4.
- Add BibTeX and RegExp examples.
- Add XML, XPath, and BibTeX demos.

## 5.1.0

- Dart 2.18 requirement.
- Cleanup the JSON and URL parsers to be fully typed.

## 5.0.0

- Dart 2.16 requirement.
- Cleaned up dynamic typing.
- Updates to latest version of PetitParser.
- Added a mathematical expression example.

## 4.4.0

- Initial version extracted from <https://github.com/petitparser/dart-petitparser>.
