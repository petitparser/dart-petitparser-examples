import 'package:petitparser/petitparser.dart';

import 'field.dart';
import 'node.dart';

/// Grammar definition for BibTeX files.
///
/// Adapted from the grammar published by Oscar Nierstrasz at
/// <https://twitter.com/onierstrasz/status/1621600391946289155>.
class BibTeXDefinition extends GrammarDefinition<List<BibTeXNode>> {
  @override
  Parser<List<BibTeXNode>> start() => ref0(nodes).end();

  /// Parses zero or more top-level nodes followed by an optional trailing comment.
  Parser<List<BibTeXNode>> nodes() =>
      seq2(ref0(node).star(), ref0(trailingComment).optional())
          .map2(
            (items, trailing) =>
                trailing == null ? items : [...items, trailing],
          )
          .trim();

  /// A single top-level [BibTeXNode].
  Parser<BibTeXNode> node() => [
    ref0(atNode),
    ref0(lineComment),
    ref0(textComment),
  ].toChoiceParser().trim();

  /// Parses an `@`-prefixed directive or entry node.
  Parser<BibTeXNode> atNode() => [
    ref0(commentDirective),
    ref0(stringDirective),
    ref0(preambleDirective),
    ref0(entryDirective),
  ].toChoiceParser().skip(before: char('@'));

  // Directives
  /// Parses a `@comment{...}` or `@comment(...)` directive.
  Parser<BibTeXComment> commentDirective() => seq3(
    string('comment', ignoreCase: true),
    letter().not(),
    ref0(delimitedBlock).skip(before: whitespace().star()),
  ).map3((keyword, _, body) => BibTeXComment('@$keyword$body'));

  /// Parses a `@string{name = value}` or `@string(name = value)` macro definition.
  Parser<BibTeXString> stringDirective() => seq3(
    string('string', ignoreCase: true),
    letter().not(),
    [
      seq3(char('{'), ref0(field).trim(), char('}')).map3((_, f, _) => f),
      seq3(char('('), ref0(field).trim(), char(')')).map3((_, f, _) => f),
    ].toChoiceParser().skip(before: whitespace().star()),
  ).map3((_, _, field) => BibTeXString(field));

  /// Parses a `@preamble{...}` or `@preamble(...)` directive.
  Parser<BibTeXPreamble> preambleDirective() =>
      seq3(
        string('preamble', ignoreCase: true),
        letter().not(),
        ref0(delimitedBlock).skip(before: whitespace().star()),
      ).map3(
        (_, _, body) =>
            BibTeXPreamble(body.substring(1, body.length - 1).trim()),
      );

  // Entries
  /// A single BibTeX entry (e.g. `@article{key, ...}`).
  Parser<BibTeXEntry> entryDirective() =>
      seq5(
        type.where(_isEntryType, message: 'entry type expected'),
        char('{').trim(),
        citeKey.skip(after: whitespace().star()),
        seq2(
          char(',').skip(after: whitespace().star()),
          ref0(fields),
        ).map2((_, fields) => fields).optionalWith(const <BibTeXField>[]),
        char('}').skip(before: whitespace().star()),
      ).map5(
        (type, _, key, fields, _) => BibTeXEntry(
          type: type,
          key: key,
          fields: List<BibTeXField>.unmodifiable(fields),
        ),
      );

  // Fields
  /// Parses a comma-separated list of [BibTeXField] definitions.
  Parser<List<BibTeXField>> fields() =>
      ref0(field)
          .starSeparated(char(',').trim())
          .map((list) => list.elements)
          .skip(after: char(',').trim().optional());

  /// Parses a single `key = value` field definition.
  Parser<BibTeXField> field() => seq3(
    fieldName.trim(),
    char('=').trim(),
    ref0(fieldValue),
  ).map3((key, _, value) => BibTeXField(key, value));

  /// Parses a field value, preserving `#` string concatenations.
  Parser<String> fieldValue() => seq2(
    ref0(fieldValuePart),
    seq2(
      seq3(
        whitespace().starString(),
        char('#'),
        whitespace().starString(),
      ).map3((before, op, after) => '$before$op$after'),
      ref0(fieldValuePart),
    ).map2((sep, part) => '$sep$part').star(),
  ).map2((first, rest) => rest.isEmpty ? first : '$first${rest.join()}');

  /// Parses a single quoted, braced, or bare field value component.
  Parser<String> fieldValuePart() => [
    ref0(fieldValueInQuotes),
    ref0(fieldValueInBraces),
    rawString,
  ].toChoiceParser();

  // Quoted strings
  /// Parses a double-quoted field value string.
  Parser<String> fieldValueInQuotes() => seq3(
    char('"'),
    ref0(fieldStringWithinQuotes),
    char('"'),
  ).flatten(message: 'quoted string expected');

  /// Parses the contents inside a double-quoted field value string.
  Parser<List<Object?>> fieldStringWithinQuotes() =>
      [ref0(fieldCharWithinQuotes), _escapeChar].toChoiceParser().star();

  /// Parses unescaped characters inside a double-quoted string.
  Parser<String> fieldCharWithinQuotes() => pattern(r'^\"').plusString();

  // Braced strings
  /// Parses a balanced `{...}` field value string.
  Parser<String> fieldValueInBraces() => seq3(
    char('{'),
    ref0(fieldStringWithinBraces),
    char('}'),
  ).flatten(message: 'braced string expected');

  /// Parses the contents inside a balanced `{...}` field value string.
  Parser<List<Object?>> fieldStringWithinBraces() => [
    ref0(fieldCharWithinBraces),
    _escapeChar,
    seq3(char('{'), ref0(fieldStringWithinBraces), char('}')),
  ].toChoiceParser().star();

  /// Parses unescaped non-brace characters inside a braced string.
  Parser<String> fieldCharWithinBraces() => pattern(r'^\{}').plusString();

  // Parenthesized strings
  /// Parses a `{...}` or `(...)` delimited directive block.
  Parser<String> delimitedBlock() =>
      [ref0(fieldValueInBraces), ref0(parenthesizedBlock)].toChoiceParser();

  /// Parses a `(...)` delimited block.
  Parser<String> parenthesizedBlock() => seq3(
    char('('),
    pattern('^)').starString(),
    char(')'),
  ).flatten(message: 'parenthesized string expected');

  // Comments
  /// Parses a `%`-prefixed line comment terminated by a newline.
  Parser<BibTeXComment> lineComment() =>
      _lineCommentText.skip(after: newline()).map(BibTeXComment.new);

  /// Parses interstitial text outside entries and directives.
  Parser<BibTeXComment> textComment() => _textCommentBody
      .skip(after: [newline(), anyOf('@%').and()].toChoiceParser())
      .map((text) => BibTeXComment(text.trimRight()));

  /// Parses a trailing `%` or text comment at end of input without a newline.
  Parser<BibTeXComment> trailingComment() => [
    _lineCommentText,
    _textCommentBody,
  ].toChoiceParser().map((text) => BibTeXComment(text.trimRight()));

  // Basic strings
  /// Matches an entry or directive type name (ASCII letters).
  final Parser<String> type = letter().plusString(message: 'type expected');

  /// Matches a BibTeX citation key.
  final Parser<String> citeKey = pattern('^ \t\n\r,{}()')
      .plusString(message: 'citation key expected');

  /// Matches a BibTeX field or macro name.
  final Parser<String> fieldName = pattern('a-zA-Z0-9_-')
      .plusString(message: 'field name expected');

  /// Matches an unquoted bare field value token (numbers or macro names).
  final Parser<String> rawString = pattern('^ \t\n\r"#%\'(),={}')
      .plusString(message: 'raw string expected');

  // Other tokens
  final Parser<(String, String)> _escapeChar = seq2(char(r'\'), any());
  final _lineCommentText = seq2(
    char('%'),
    pattern('^\r\n').starString(),
  ).flatten(message: 'line comment expected');
  final _textCommentBody = pattern('^@%\r\n').plusString();

  static bool _isEntryType(String name) => switch (name.length) {
    6 => name.toLowerCase() != 'string',
    7 => name.toLowerCase() != 'comment',
    8 => name.toLowerCase() != 'preamble',
    _ => true,
  };
}
