/// A simple parser that reads a [BibTeX](https://en.wikipedia.org/wiki/BibTeX)
/// file into strongly typed BibTeX nodes (entries, string macros,
/// preambles, and comments).
///
/// For example:
///
/// ```dart
/// import 'package:petitparser/stream.dart';
/// import 'package:petitparser_examples/bibtex.dart';
///
/// for (final entry in bibtexNodeParser.parseIterable(content).whereType<BibTeXEntry>()) {
///   print(entry.key);
///   print(entry['title']);
/// }
/// ```
library;

export 'src/bibtex/definition.dart';
export 'src/bibtex/field.dart';
export 'src/bibtex/node.dart';
export 'src/bibtex/normalize.dart' show normalizeFieldValue;
export 'src/bibtex/parser.dart';
