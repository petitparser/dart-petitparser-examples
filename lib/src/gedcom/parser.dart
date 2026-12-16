import 'package:petitparser/petitparser.dart';

import 'document.dart';
import 'grammar.dart';
import 'line.dart';

final _definition = GedcomGrammarDefinition();

/// A prebuilt PetitParser that parses a single [GedcomLine].
///
/// Suitable for incremental or streaming line-by-line processing.
final Parser<GedcomLine> gedcomLineParser = _definition.buildFrom(
  ref0(_definition.line),
);

/// A prebuilt PetitParser that parses an entire GEDCOM document into a
/// [GedcomDocument].
final Parser<GedcomDocument> gedcomParser = _definition.build().map(
  GedcomDocument.fromLines,
);

/// Parses a GEDCOM [input] string into a structured, editable [GedcomDocument].
///
/// Throws a [FormatException] if [input] contains invalid GEDCOM line syntax.
GedcomDocument parseGedcom(String input) {
  final result = gedcomParser.parse(input);
  if (result is Failure) {
    throw FormatException(result.message, input, result.position);
  }
  return result.value;
}
