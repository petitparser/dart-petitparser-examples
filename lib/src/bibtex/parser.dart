import 'package:petitparser/petitparser.dart';

import 'definition.dart';
import 'node.dart';

final _definition = BibTeXDefinition();

/// Compiled parser for a single top-level [BibTeXNode].
///
/// Combine with `package:petitparser/stream.dart` (`parseIterable`,
/// `parseStream`, `parseStreamChunks`, or `Stream.parseWith`) for lazy and
/// chunked streaming.
///
/// For example:
///
/// ```dart
/// final result = bibtexNodeParser.parse('@article{k, title = "A"}');
/// print(result.value);
/// ```
final Parser<BibTeXNode> bibtexNodeParser = _definition.buildFrom(
  _definition.node(),
);
