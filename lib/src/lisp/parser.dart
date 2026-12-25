import 'package:petitparser/petitparser.dart';

import 'cons.dart';
import 'name.dart';
import 'quote.dart';

/// The standard Lisp parser definition.
final _definition = LispParserDefinition();

/// The standard Lisp parser.
final Parser<List<Object?>> lispParser = _definition.build();

/// Lisp parser definition that directly creates typed Lisp AST structures.
class LispParserDefinition extends GrammarDefinition<List<Object?>> {
  @override
  Parser<List<Object?>> start() => ref0(atom).star().end();

  /// Parses any Lisp atom or form surrounded by optional whitespace/comments.
  Parser<Object?> atom() => ref0(atomChoice).trim(ref0(space));

  /// Parses a single Lisp form (list, literal, symbol, or quote sugar).
  Parser<Object?> atomChoice() => [
    ref2(bracket, '()', ref0(cells)),
    ref2(bracket, '[]', ref0(cells)),
    ref2(bracket, '{}', ref0(cells)),
    ref0(number),
    ref0(string),
    ref0(symbol),
    ref0(quote),
    ref0(quasiquote),
    ref0(unquote),
    ref0(splice),
  ].toChoiceParser();

  /// Parses a delimited Lisp list using `()`, `[]`, or `{}`.
  Parser<Object?> list() => [
    ref2(bracket, '()', ref0(cells)),
    ref2(bracket, '[]', ref0(cells)),
    ref2(bracket, '{}', ref0(cells)),
  ].toChoiceParser();

  /// Parses a sequence of [Cons] cells terminated by `null`.
  Parser<Object?> cells() => [ref0(cell), ref0(empty)].toChoiceParser();

  /// Parses a single [Cons] cell and the remainder of the list.
  Parser<Cons> cell() =>
      seq2(ref0(atom), ref0(cells)).map2((car, cdr) => Cons(car, cdr));

  /// Parses an empty list terminator (`null`).
  Parser<Object?> empty() => epsilonWith(null);

  /// Parses a numeric literal into a [num].
  Parser<num> number() =>
      ref0(numberToken).flatten(message: 'Number expected').map(num.parse);

  /// Matches the lexical syntax of an integer or floating-point literal.
  Parser<void> numberToken() => seq4(
    anyOf('-+').optional(),
    [char('0'), digit().plus()].toChoiceParser(),
    seq2(char('.'), digit().plus()).optional(),
    seq3(anyOf('eE'), anyOf('-+').optional(), digit().plus()).optional(),
  );

  /// Parses a double-quoted string literal.
  Parser<String> string() =>
      ref0(character)
          .star()
          .skip(before: char('"'), after: char('"'))
          .map((chars) => chars.join());

  /// Parses a single raw or backslash-escaped character inside a string.
  Parser<String> character() =>
      [ref0(characterEscape), ref0(characterRaw)].toChoiceParser();

  /// Parses a backslash-escaped character inside a string.
  Parser<String> characterEscape() =>
      seq2(char(r'\'), any()).map2((_, char) => char);

  /// Parses a single unescaped character inside a string.
  Parser<String> characterRaw() => pattern('^"');

  /// Parses a symbolic identifier into an interned [Name].
  Parser<Name> symbol() =>
      ref0(symbolToken).flatten(message: 'Symbol expected').map(Name.new);

  /// Matches the lexical syntax of a Lisp symbol.
  Parser<void> symbolToken() => seq2(
    pattern(r'a-zA-Z!#$%&*/:<=>?@\_|~+-'),
    pattern(r'a-zA-Z0-9!#$%&*/:<=>?@\_|~+-').starString(),
  );

  /// Parses a quoted datum (`'expr`).
  Parser<Quote> quote() =>
      seq2(char("'"), ref0(atom)).map2((_, atom) => Quote(atom));

  /// Parses a quasiquoted list (`` `(...) ``).
  Parser<Cons> quasiquote() => seq2(
    char('`'),
    ref0(list),
  ).map2((_, list) => Cons(Name('quasiquote'), Cons(list, null)));

  /// Parses an unquoted list (`,(...)`).
  Parser<Cons> unquote() => seq2(
    char(','),
    ref0(list),
  ).map2((_, list) => Cons(Name('unquote'), Cons(list, null)));

  /// Parses a spliced unquoted list (`@(...)`).
  Parser<Cons> splice() => seq2(
    char('@'),
    ref0(list),
  ).map2((_, list) => Cons(Name('unquote-splicing'), Cons(list, null)));

  /// Parses whitespace and line comments.
  Parser<void> space() => [whitespace(), ref0(comment)].toChoiceParser();

  /// Parses a semicolon line comment.
  Parser<void> comment() => seq2(char(';'), pattern('^\r\n').starString());

  /// Wraps [parser] in the two-character [brackets] delimiter pair.
  Parser<T> bracket<T>(String brackets, Parser<T> parser) => parser
      .trim(ref0(space))
      .skip(before: char(brackets[0]), after: char(brackets[1]));
}
