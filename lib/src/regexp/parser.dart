import 'package:petitparser/petitparser.dart';

import 'escape.dart';
import 'node.dart';

/// Grammar definition parsing regular expression syntax into a [Node] AST.
///
/// Supports literal characters, character classes (`[...]`), ranges (`[a-z]`),
/// complements (`[^...]` and `!`), wildcards (`.`), anchors (`^`, `$`),
/// quantification (`*`, `+`, `?`, `{min,max}`), concatenations,
/// alternations (`|`), and intersections (`&`).
class RegexpParserDefinition extends GrammarDefinition<Node> {
  /// Parses a backslash-escaped character or shorthand character class.
  Parser<Node> escape() => any()
      .skip(before: char(r'\'))
      .map(
        (char) => escapeClasses[char] ?? LiteralNode(escapeChars[char] ?? char),
      );

  /// Parses the `.` wildcard matching any character.
  Parser<Node> dot() => char('.').map((_) => const DotNode());

  /// Parses the `^` start-of-input anchor.
  Parser<Node> startAnchor() => char('^').map((_) => const StartAnchorNode());

  /// Parses the `$` end-of-input anchor.
  Parser<Node> endAnchor() => char(r'$').map((_) => const EndAnchorNode());

  /// Parses a single non-metacharacter literal.
  Parser<Node> other() => noneOf('()!|&').map((char) => LiteralNode(char));

  /// Parses a bracketed character class (`[...]` or `[^...]`).
  Parser<Node> charClass() => seq2(char('^').optional(), ref0(charClassItems))
      .map2((negate, items) => negate != null ? ComplementNode(items) : items)
      .skip(before: char('['), after: char(']'));

  /// Parses one or more items inside a character class as an alternation.
  Parser<Node> charClassItems() =>
      ref0(charClassItem)
          .plus()
          .map((items) => items.reduce(AlternationNode.new));

  /// Parses a shorthand escape class (such as `\d`, `\w`, `\s`) inside `[...]`.
  Parser<Node> charClassEscapeClass() =>
      anyOf(escapeClasses.keys.join())
          .skip(before: char(r'\'))
          .map((char) => escapeClasses[char] ?? LiteralNode(char));

  /// Parses a single character (possibly escaped) inside a character class.
  Parser<String> charClassChar() => [
    any().skip(before: char(r'\')).map((char) => escapeChars[char] ?? char),
    noneOf(']'),
  ].toChoiceParser();

  /// Parses an inclusive character range (`a-z`) inside a character class.
  Parser<Node> charClassRange() => seq3(
    ref0(charClassChar),
    char('-'),
    ref0(charClassChar),
  ).map3((start, _, end) => RangeNode(start, end));

  /// Parses a single entry (escape class, range, or literal) inside `[...]`.
  Parser<Node> charClassItem() => [
    ref0(charClassEscapeClass),
    ref0(charClassRange),
    ref0(charClassChar).map(LiteralNode.new),
  ].toChoiceParser();

  /// Parses a decimal integer bound inside a quantifier range `{min,max}`.
  Parser<int> integer() => digit().plusString().trim().map(int.parse);

  /// Parses a repetition bound `{n}`, `{min,}`, `{,max}`, or `{min,max}`.
  Parser<({int min, int? max})> range() =>
      seq3(
            ref0(integer).optional(),
            char(',').trim().optional(),
            ref0(integer).optional(),
          )
          .skip(before: char('{'), after: char('}'))
          .map3(
            (min, comma, max) =>
                (min: min ?? 0, max: max ?? (comma == null ? min ?? 0 : null)),
          );

  @override
  Parser<Node> start() {
    final builder = ExpressionBuilder<Node>();

    builder
      ..primitive(ref0(dot))
      ..primitive(ref0(startAnchor))
      ..primitive(ref0(endAnchor))
      ..primitive(ref0(charClass))
      ..primitive(ref0(escape))
      ..primitive(ref0(other));

    builder.wrapper(char('('), char(')'), (_, value, _) => value);

    builder.group()
      ..prefix(char('!'), (_, exp) => ComplementNode(exp))
      ..postfix(char('*'), (exp, _) => QuantificationNode(exp, 0))
      ..postfix(char('+'), (exp, _) => QuantificationNode(exp, 1))
      ..postfix(char('?'), (exp, _) => QuantificationNode(exp, 0, 1))
      ..postfix(
        ref0(range),
        (exp, range) => QuantificationNode(exp, range.min, range.max),
      );

    builder.group()
      ..left(epsilon(), (left, _, right) => ConcatenationNode(left, right))
      ..optional(const EmptyNode());

    builder.group()
      ..left(char('|'), (left, _, right) => AlternationNode(left, right))
      ..left(char('&'), (left, _, right) => IntersectionNode(left, right));

    return builder.build().end();
  }
}

/// A parser that converts regular expression strings into a [Node] AST.
///
/// For example:
///
/// ```dart
/// final node = regexpParser.parse('a(b|c)*').value;
/// print(node);
/// ```
final Parser<Node> regexpParser = RegexpParserDefinition().build();
