import 'package:petitparser/petitparser.dart';

import 'evaluator.dart';

/// The standard prolog parser definition for rules.
final _rulesDefinition = PrologParserDefinition();

/// A parser that reads Prolog rules into a list of [Rule] clauses.
final Parser<List<Rule>> rulesParser = _rulesDefinition.build();

/// The standard prolog parser definition for terms.
final _termDefinition = PrologParserDefinition();

/// A parser that reads a Prolog query into a [Term].
final Parser<Term> termParser = seq2(
  epsilon().map((_) => _termDefinition._scope.clear(), hasSideEffects: true),
  _termDefinition.buildFrom(_termDefinition.term()).end(),
).map2((_, term) => term);

/// Grammar definition that produces typed Prolog AST structures.
class PrologParserDefinition extends GrammarDefinition<List<Rule>> {
  final Map<String, Variable> _scope = {};

  @override
  Parser<List<Rule>> start() => ref0(rules).end();

  /// Parses zero or more Prolog [Rule] clauses.
  Parser<List<Rule>> rules() => ref0(rule).star();

  /// Parses a single Prolog fact or rule ending with `.`.
  Parser<Rule> rule() =>
      seq4(
        epsilon().map((_) => _scope.clear(), hasSideEffects: true),
        ref0(term),
        seq2(
          ref1(token, ':-'),
          ref0(term)
              .plusSeparated(ref1(token, ','))
              .map((list) => list.elements),
        ).map2((_, body) => body).optional(),
        ref1(token, '.'),
      ).map4((_, head, body, _) {
        if (body == null || body.isEmpty) {
          return Rule(head, const True());
        } else if (body.length == 1) {
          return Rule(head, body.single);
        } else {
          return Rule(head, Conjunction(body));
        }
      }, hasSideEffects: true);

  /// Parses a functor [Term] with optional parenthesized [parameters].
  Parser<Term> term() => seq2(
    ref0(atom),
    ref0(parameters).optional(),
  ).map2((atom, params) => Term(atom.toString(), params ?? const []));

  /// Parses a parameter [Node] (an atom or nested compound term).
  Parser<Node> parameter() =>
      seq2(ref0(atom), ref0(parameters).optional()).map2(
        (atom, params) => params == null ? atom : Term(atom.toString(), params),
      );

  /// Parses a parenthesized comma-separated list of term parameters.
  Parser<List<Node>> parameters() => seq3(
    ref1(token, '('),
    ref0(parameter)
        .plusSeparated(ref1(token, ','))
        .map((list) => list.elements),
    ref1(token, ')'),
  ).map3((_, params, _) => params);

  /// Parses either a [Variable] or a [Value] atom.
  Parser<Node> atom() => [ref0(variable), ref0(value)].toChoiceParser();

  /// Parses a [Variable], reusing scoped instances except for `_`.
  Parser<Variable> variable() => ref0(variableToken).map((name) {
    if (name == '_') return Variable(name);
    return _scope.putIfAbsent(name, () => Variable(name));
  }, hasSideEffects: true);

  /// Parses an atomic constant [Value].
  Parser<Value> value() => ref0(valueToken).map(Value.new);

  /// Parses whitespace and Prolog comments.
  Parser<void> space() =>
      [whitespace(), ref0(commentSingle), ref0(commentMulti)].toChoiceParser();

  /// Parses a single-line `%` comment.
  Parser<void> commentSingle() =>
      seq2(char('%'), pattern('^\r\n').starString());

  /// Parses a multi-line `/* ... */` comment.
  Parser<void> commentMulti() =>
      seq3(string('/*'), any().starLazy(string('*/')), string('*/'));

  /// Wraps a [String] or [Parser] in whitespace/comment trimming.
  Parser<String> token(Object parser, [String? message]) => switch (parser) {
    final Parser<Object?> parser =>
      parser.flatten(message: message ?? 'token expected').trim(ref0(space)),
    final String string =>
      string.toParser(message: message ?? '$string expected').trim(ref0(space)),
    _ => throw ArgumentError.value(parser, 'parser', 'Invalid parser type'),
  };

  /// Parses a variable identifier token starting with an uppercase letter or `_`.
  Parser<String> variableToken() => ref2(
    token,
    seq2(pattern('A-Z_'), pattern('A-Za-z0-9_').starString()),
    'Variable expected',
  );

  /// Parses an atom identifier token starting with a lowercase letter.
  Parser<String> valueToken() => ref2(
    token,
    seq2(pattern('a-z'), pattern('A-Za-z0-9_').starString()),
    'Value expected',
  );
}
