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

  // Nodes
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

  Parser<BibTeXNode> atNode() => [
    ref0(commentDirective),
    ref0(stringDirective),
    ref0(preambleDirective),
    ref0(entryDirective),
  ].toChoiceParser().skip(before: char('@'));

  // Directives
  Parser<BibTeXComment> commentDirective() => seq3(
    string('comment', ignoreCase: true),
    letter().not(),
    ref0(delimitedBlock).skip(before: whitespace().star()),
  ).map3((keyword, _, body) => BibTeXComment('@$keyword$body'));
  Parser<BibTeXString> stringDirective() => seq3(
    string('string', ignoreCase: true),
    letter().not(),
    [
      seq3(char('{'), ref0(field).trim(), char('}')).map3((_, f, _) => f),
      seq3(char('('), ref0(field).trim(), char(')')).map3((_, f, _) => f),
    ].toChoiceParser().skip(before: whitespace().star()),
  ).map3((_, _, field) => BibTeXString(field));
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
  Parser<BibTeXEntry> entry() => ref0(entryDirective).skip(before: char('@'));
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
        (type, _, key, fields, _) =>
            BibTeXEntry(type: type, key: key, fields: fields),
      );

  // Fields
  Parser<List<BibTeXField>> fields() =>
      ref0(field)
          .starSeparated(char(',').trim())
          .map((list) => list.elements)
          .skip(after: char(',').trim().optional());
  Parser<BibTeXField> field() => seq3(
    fieldName.trim(),
    char('=').trim(),
    ref0(fieldValue),
  ).map3((key, _, value) => BibTeXField(key, value));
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
  Parser<String> fieldValuePart() => [
    ref0(fieldValueInQuotes),
    ref0(fieldValueInBraces),
    rawString,
  ].toChoiceParser();

  // Quoted strings
  Parser<String> fieldValueInQuotes() => seq3(
    char('"'),
    ref0(fieldStringWithinQuotes),
    char('"'),
  ).flatten(message: 'quoted string expected');
  Parser<List<Object?>> fieldStringWithinQuotes() =>
      [ref0(fieldCharWithinQuotes), escapeChar].toChoiceParser().star();
  Parser<String> fieldCharWithinQuotes() => pattern(r'^\"').plusString();

  // Braced strings
  Parser<String> fieldValueInBraces() => seq3(
    char('{'),
    ref0(fieldStringWithinBraces),
    char('}'),
  ).flatten(message: 'braced string expected');
  Parser<List<Object?>> fieldStringWithinBraces() => [
    ref0(fieldCharWithinBraces),
    escapeChar,
    seq3(char('{'), ref0(fieldStringWithinBraces), char('}')),
  ].toChoiceParser().star();
  Parser<String> fieldCharWithinBraces() => pattern(r'^\{}').plusString();

  // Parenthesized strings
  Parser<String> delimitedBlock() =>
      [ref0(fieldValueInBraces), ref0(parenthesizedBlock)].toChoiceParser();
  Parser<String> parenthesizedBlock() => seq3(
    char('('),
    pattern('^)').starString(),
    char(')'),
  ).flatten(message: 'parenthesized string expected');

  // Comments
  Parser<BibTeXComment> lineComment() =>
      _lineCommentText.skip(after: newline()).map(BibTeXComment.new);
  Parser<BibTeXComment> textComment() => _textCommentBody
      .skip(after: [newline(), anyOf('@%').and()].toChoiceParser())
      .map((text) => BibTeXComment(text.trimRight()));
  Parser<BibTeXComment> trailingComment() => [
    _lineCommentText,
    _textCommentBody,
  ].toChoiceParser().map((text) => BibTeXComment(text.trimRight()));

  // Basic strings
  final type = letter().plusString(message: 'type expected');
  final citeKey = pattern('^ \t\n\r,{}()')
      .plusString(message: 'citation key expected');
  final fieldName = pattern('a-zA-Z0-9_-')
      .plusString(message: 'field name expected');
  final rawString = pattern('^ \t\n\r"#%\'(),={}')
      .plusString(message: 'raw string expected');

  // Other tokens
  final escapeChar = seq2(char(r'\'), any());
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
