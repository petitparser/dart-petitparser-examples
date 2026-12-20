import 'package:petitparser/petitparser.dart';

import '../model.dart';

/// Parses PEG/EBNF grammar source into a [GrammarModel].
///
/// Throws a [ParserException] if [input] is not a valid grammar.
GrammarModel parsePeg(String input, {String name = 'Grammar'}) =>
    _defaultPegParser.parse(input).value.copyWith(name: name);

/// Default compiled parser for the Workbench PEG/EBNF syntax.
final Parser<GrammarModel> pegParser = PegGrammarDefinition().build();

final Parser<GrammarModel> _defaultPegParser = pegParser;

const Map<String, BuiltinChar> _builtins = {
  'any': BuiltinChar.any,
  'digit': BuiltinChar.digit,
  'letter': BuiltinChar.letter,
  'word': BuiltinChar.word,
  'whitespace': BuiltinChar.whitespace,
  'uppercase': BuiltinChar.uppercase,
  'lowercase': BuiltinChar.lowercase,
  'newline': BuiltinChar.newline,
  'eof': BuiltinChar.eof,
  'epsilon': BuiltinChar.epsilon,
};

/// Grammar definition for the PetitParser Workbench PEG/EBNF notation.
///
/// Supports semicolon-free multi-line rules, rule parameters (`rule(a, b)`),
/// ordered choices (`/` or `|`), sequences, lookahead (`&`, `!`), quantifiers
/// (`*`, `+`, `?`, `{n}`, `{m,n}`, `{m,}`), separated lists (`elem % sep`),
/// PetitParser modifiers (`@trim`, `@flatten`, `@token`, `@end`), string
/// literals with optional `i` case-insensitive suffix, character classes
/// (`[a-z]`, `[^"\\]`), built-in classes (`digit`, `letter`, `word`, etc.),
/// `failure('msg')`, and `#`, `//`, and `/* ... */` comments.
class PegGrammarDefinition extends GrammarDefinition<GrammarModel> {
  @override
  Parser<GrammarModel> start() =>
      seq3(ref0(hidden), ref0(rule).plus(), ref0(hidden)).end().map3(
        (_, rules, _) => GrammarModel(
          rules: [for (final r in rules) _resolveShadowedParams(r)],
        ),
      );

  /// Whitespace and comments (`# ...`, `// ...`, `/* ... */`).
  Parser<void> hidden() => ref0(hiddenItem).star();

  Parser<void> hiddenItem() =>
      [whitespace(), ref0(lineComment), ref0(blockComment)].toChoiceParser();

  Parser<void> lineComment() => seq2(
    [char('#'), string('//')].toChoiceParser(),
    pattern('^\r\n').starString(),
  );

  Parser<void> blockComment() =>
      seq3(string('/*'), seq2(string('*/').not(), any()).star(), string('*/'));

  Parser<T> token<T>(Parser<T> parser) => parser.skip(after: ref0(hidden));

  Parser<String> tokenString(Parser<String> parser) =>
      parser.skip(after: ref0(hidden));

  /// Rule definition: `name ( '(' params ')' )? ('<-' | '=' | '::=') expr ';'?`.
  Parser<GrammarRule> rule() =>
      seq5(
        ref1(token, ref0(identifier)),
        ref0(paramList).optional(),
        ref1(token, ref0(assignOp)),
        ref0(choice),
        ref1(token, char(';')).optional(),
      ).map5(
        (name, params, _, expr, _) => GrammarRule(
          name: name,
          parameters: params ?? const [],
          expression: expr,
        ),
      );

  Parser<String> assignOp() =>
      [string('<-'), string('::='), char('=')].toChoiceParser();

  Parser<List<String>> paramList() => ref1(tokenString, ref0(identifier))
      .plusSeparated(ref1(tokenString, char(',')))
      .map((list) => list.elements)
      .skip(
        before: ref1(tokenString, char('(')),
        after: ref1(tokenString, char(')')),
      );

  /// Lookahead recognizing the start of a new rule definition so sequences
  /// terminate cleanly at line boundaries without requiring semicolons.
  Parser<void> ruleHeaderLookahead() => seq3(
    ref1(token, ref0(identifier)),
    ref0(paramList).optional(),
    ref0(assignOp),
  );

  /// Ordered choice: `sequence ( ('/' | '|') sequence )*`.
  Parser<GrammarExpr> choice() =>
      ref0(sequence)
          .plusSeparated(ref1(token, anyOf('/|')))
          .map(
            (list) => list.elements.length == 1
                ? list.elements.first
                : ChoiceExpr(list.elements),
          );

  /// Sequence: one or more prefix expressions.
  Parser<GrammarExpr> sequence() => ref0(prefix)
      .plus()
      .map((items) => items.length == 1 ? items.first : SequenceExpr(items));

  /// Prefix lookahead: `&expr` or `!expr`.
  Parser<GrammarExpr> prefix() => [
    seq2(
      ref1(token, char('&')),
      ref0(prefix),
    ).map2((_, expr) => LookaheadExpr(expr, positive: true)),
    seq2(
      ref1(token, char('!')),
      ref0(prefix),
    ).map2((_, expr) => LookaheadExpr(expr, positive: false)),
    ref0(postfix),
  ].toChoiceParser();

  /// Postfix operators: quantifiers, separated lists, and modifiers.
  Parser<GrammarExpr> postfix() => seq2(
    ref0(primary),
    ref0(postfixOp).star(),
  ).map2((expr, ops) => ops.fold(expr, (current, op) => op(current)));

  Parser<GrammarExpr Function(GrammarExpr)> postfixOp() => [
    ref1(token, char('*')).map(
      (_) =>
          (GrammarExpr e) => RepeatExpr(e, 0, null),
    ),
    ref1(token, char('+')).map(
      (_) =>
          (GrammarExpr e) => RepeatExpr(e, 1, null),
    ),
    ref1(token, char('?')).map(
      (_) =>
          (GrammarExpr e) => OptionalExpr(e),
    ),
    ref0(repeatRangeOp),
    ref0(separatedOp),
    ref0(modifierOp),
  ].toChoiceParser();

  Parser<GrammarExpr Function(GrammarExpr)> separatedOp() =>
      seq3(
        char('%'),
        [
          char('+').map((_) => (1, null as int?)),
          seq3(
            ref1(token, char('{')),
            seq2(
              ref1(token, ref0(integer)),
              seq2(
                ref1(token, char(',')),
                ref1(token, ref0(integer)).optional(),
              ).optional(),
            ),
            ref1(token, char('}')),
          ).map3((_, bounds, _) {
            final (min, maxPart) = bounds;
            if (maxPart == null) return (min, min as int?);
            return (min, maxPart.$2);
          }),
        ].toChoiceParser().optional(),
        ref0(primary).skip(before: ref0(hidden)),
      ).map3((_, bounds, sep) {
        final min = bounds?.$1 ?? 0;
        final max = bounds?.$2;
        return (GrammarExpr e) => SeparatedExpr(e, sep, min: min, max: max);
      });

  Parser<GrammarExpr Function(GrammarExpr)> repeatRangeOp() =>
      seq3(
        ref1(token, char('{')),
        seq2(
          ref1(token, ref0(integer)),
          seq2(
            ref1(token, char(',')),
            ref1(token, ref0(integer)).optional(),
          ).optional(),
        ),
        ref1(token, char('}')),
      ).map3((_, bounds, _) {
        final (min, maxPart) = bounds;
        if (maxPart == null) {
          return (GrammarExpr e) => RepeatExpr(e, min, min);
        }
        final (_, max) = maxPart;
        return (GrammarExpr e) => RepeatExpr(e, min, max);
      });

  Parser<GrammarExpr Function(GrammarExpr)> modifierOp() =>
      seq3(
        char('@'),
        ref0(modifierName),
        ref0(modifierArgs).optional(),
      ).skip(after: ref0(hidden)).map3((_, name, rawArgs) {
        final args = rawArgs ?? const <(String?, GrammarExpr)>[];
        GrammarExpr? named(String key) {
          for (final (k, v) in args) {
            if (k == key) return v;
          }
          return null;
        }

        final positional = [
          for (final (k, v) in args)
            if (k == null) v,
        ];

        String? stringArg(String key) {
          final expr = named(key) ?? positional.firstOrNull;
          return expr is StringLiteralExpr ? expr.value : null;
        }

        return switch (name) {
          'trim' => (GrammarExpr e) {
            final before = named('before') ?? positional.elementAtOrNull(0);
            final after =
                named('after') ??
                (positional.length >= 2 ? positional[1] : before);
            return ModifierExpr(
              e,
              GrammarModifier.trim,
              before: before,
              after: after,
            );
          },
          'flatten' => (GrammarExpr e) => ModifierExpr(
            e,
            GrammarModifier.flatten,
            message: stringArg('message'),
          ),
          'token' => (GrammarExpr e) => ModifierExpr(e, GrammarModifier.token),
          'end' => (GrammarExpr e) => ModifierExpr(
            e,
            GrammarModifier.end,
            message: stringArg('message'),
          ),
          'skip' => (GrammarExpr e) {
            final before = named('before') ?? positional.elementAtOrNull(0);
            final after = named('after') ?? positional.elementAtOrNull(1);
            return ModifierExpr(
              e,
              GrammarModifier.skip,
              before: before,
              after: after,
            );
          },
          'label' => (GrammarExpr e) => ModifierExpr(
            e,
            GrammarModifier.label,
            label: stringArg('label'),
          ),
          'lazy' => (GrammarExpr e) {
            final limit = named('limit') ?? positional.firstOrNull;
            if (e is RepeatExpr) {
              return RepeatExpr(
                e.child,
                e.min,
                e.max,
                mode: RepeatMode.lazy,
                limit: limit,
              );
            }
            return RepeatExpr(e, 0, null, mode: RepeatMode.lazy, limit: limit);
          },
          'greedy' => (GrammarExpr e) {
            final limit = named('limit') ?? positional.firstOrNull;
            if (e is RepeatExpr) {
              return RepeatExpr(
                e.child,
                e.min,
                e.max,
                mode: RepeatMode.greedy,
                limit: limit,
              );
            }
            return RepeatExpr(
              e,
              0,
              null,
              mode: RepeatMode.greedy,
              limit: limit,
            );
          },
          _ => throw FormatException('Unknown modifier @$name'),
        };
      });

  Parser<List<(String?, GrammarExpr)>> modifierArgs() => ref0(modifierArg)
      .plusSeparated(ref1(tokenString, char(',')))
      .map((list) => list.elements)
      .skip(
        before: ref1(tokenString, char('(')),
        after: ref1(tokenString, char(')')),
      );

  Parser<(String?, GrammarExpr)> modifierArg() => seq2(
    seq2(
      ref1(tokenString, ref0(identifier)),
      ref1(tokenString, char(':')),
    ).map2((name, _) => name).optional(),
    ref0(choice),
  );

  Parser<String> modifierName() => [
    string('flatten'),
    string('greedy'),
    string('token'),
    string('label'),
    string('trim'),
    string('skip'),
    string('lazy'),
    string('end'),
  ].toChoiceParser().skip(after: word().not());

  /// Primary expressions.
  Parser<GrammarExpr> primary() => [
    ref0(grouped),
    ref0(stringLiteral),
    ref0(charClass),
    ref0(failureExpr),
    ref0(builtinTerminal),
    ref0(ruleCall),
  ].toChoiceParser();

  Parser<GrammarExpr> grouped() =>
      ref0(choice)
          .skip(before: ref1(token, char('(')), after: ref1(token, char(')')));

  Parser<GrammarExpr> stringLiteral() =>
      seq2(
            [ref0(singleQuoted), ref0(doubleQuoted)].toChoiceParser(),
            char('i').optional(),
          )
          .skip(after: ref0(hidden))
          .map2(
            (value, flag) => StringLiteralExpr(value, ignoreCase: flag != null),
          );

  Parser<String> singleQuoted() =>
      ref0(singleQuotedChar)
          .star()
          .map((chars) => chars.join())
          .skip(before: char("'"), after: char("'"));

  Parser<String> singleQuotedChar() =>
      [ref0(escapeSequence), noneOf(r"'\")].toChoiceParser();

  Parser<String> doubleQuoted() =>
      ref0(doubleQuotedChar)
          .star()
          .map((chars) => chars.join())
          .skip(before: char('"'), after: char('"'));

  Parser<String> doubleQuotedChar() =>
      [ref0(escapeSequence), noneOf(r'"\')].toChoiceParser();

  Parser<String> escapeSequence() => [
    seq2(
      string(r'\x'),
      pattern('0-9A-Fa-f').timesString(2, message: '2 hex digits expected'),
    ).map2((_, hex) => String.fromCharCode(int.parse(hex, radix: 16))),
    seq2(
      string(r'\u'),
      pattern('0-9A-Fa-f').timesString(4, message: '4 hex digits expected'),
    ).map2((_, hex) => String.fromCharCode(int.parse(hex, radix: 16))),
    seq2(char(r'\'), any()).map2(
      (_, ch) => switch (ch) {
        'n' => '\n',
        'r' => '\r',
        't' => '\t',
        'f' => '\f',
        'b' => '\b',
        'v' => '\v',
        '0' => '\x00',
        _ => ch,
      },
    ),
  ].toChoiceParser();

  Parser<GrammarExpr> charClass() => ref1(
    tokenString,
    ref0(charClassItem)
        .plusString(message: 'character class content expected')
        .skip(before: char('['), after: char(']')),
  ).map(CharClassExpr.new);

  Parser<String> charClassItem() => [
    seq2(char(r'\'), any()).flatten(message: 'escape expected'),
    noneOf(']'),
  ].toChoiceParser();

  Parser<GrammarExpr> failureExpr() => seq2(
    string('failure').skip(after: word().not()).skip(after: ref0(hidden)),
    ref1(
      token,
      [ref0(singleQuoted), ref0(doubleQuoted)].toChoiceParser(),
    ).skip(before: ref1(token, char('(')), after: ref1(token, char(')'))),
  ).map2((_, message) => FailureExpr(message));

  Parser<GrammarExpr> builtinTerminal() =>
      ref1(
            token,
            [for (final name in _builtins.keys) string(name)]
                .toChoiceParser()
                .skip(after: word().not()),
          )
          .skip(before: ref0(ruleHeaderLookahead).not())
          .map((name) => BuiltinCharExpr(_builtins[name] ?? BuiltinChar.any));

  Parser<GrammarExpr> ruleCall() =>
      seq2(ref0(identifier), ref0(argList).optional())
          .skip(before: ref0(ruleHeaderLookahead).not(), after: ref0(hidden))
          .map2((name, args) => RefExpr(name, arguments: args ?? const []));

  Parser<List<GrammarExpr>> argList() =>
      ref0(choice)
          .plusSeparated(ref1(token, char(',')))
          .map((list) => list.elements)
          .skip(before: ref1(token, char('(')), after: ref1(token, char(')')));

  Parser<String> identifier() => seq2(
    [letter(), char('_')].toChoiceParser(),
    [word(), char('-')].toChoiceParser().starString(),
  ).flatten(message: 'identifier expected');

  Parser<int> integer() =>
      digit().plusString(message: 'integer expected').map(int.parse);
}

GrammarRule _resolveShadowedParams(GrammarRule rule) {
  if (rule.parameters.isEmpty) return rule;
  final shadowed = {
    for (final p in rule.parameters)
      if (_builtins.containsKey(p)) p,
  };
  if (shadowed.isEmpty) return rule;
  return GrammarRule(
    name: rule.name,
    parameters: rule.parameters,
    expression: _replaceShadowedBuiltins(rule.expression, shadowed),
    docComment: rule.docComment,
  );
}

GrammarExpr _replaceShadowedBuiltins(
  GrammarExpr expr,
  Set<String> shadowed,
) => switch (expr) {
  BuiltinCharExpr(:final kind) when shadowed.contains(kind.name) => RefExpr(
    kind.name,
  ),
  RefExpr(:final name, :final arguments) => RefExpr(
    name,
    arguments: [
      for (final a in arguments) _replaceShadowedBuiltins(a, shadowed),
    ],
  ),
  SequenceExpr(:final children) => SequenceExpr([
    for (final c in children) _replaceShadowedBuiltins(c, shadowed),
  ]),
  ChoiceExpr(:final children) => ChoiceExpr([
    for (final c in children) _replaceShadowedBuiltins(c, shadowed),
  ]),
  RepeatExpr(:final child, :final min, :final max, :final mode, :final limit) =>
    RepeatExpr(
      _replaceShadowedBuiltins(child, shadowed),
      min,
      max,
      mode: mode,
      limit: limit == null ? null : _replaceShadowedBuiltins(limit, shadowed),
    ),
  SeparatedExpr(
    :final element,
    :final separator,
    :final min,
    :final max,
    :final includeSeparators,
    :final optionalSeparatorAtEnd,
  ) =>
    SeparatedExpr(
      _replaceShadowedBuiltins(element, shadowed),
      _replaceShadowedBuiltins(separator, shadowed),
      min: min,
      max: max,
      includeSeparators: includeSeparators,
      optionalSeparatorAtEnd: optionalSeparatorAtEnd,
    ),
  OptionalExpr(:final child) => OptionalExpr(
    _replaceShadowedBuiltins(child, shadowed),
  ),
  LookaheadExpr(:final child, :final positive) => LookaheadExpr(
    _replaceShadowedBuiltins(child, shadowed),
    positive: positive,
  ),
  ModifierExpr(
    :final child,
    :final kind,
    :final before,
    :final after,
    :final label,
    :final message,
  ) =>
    ModifierExpr(
      _replaceShadowedBuiltins(child, shadowed),
      kind,
      before: before == null
          ? null
          : _replaceShadowedBuiltins(before, shadowed),
      after: after == null ? null : _replaceShadowedBuiltins(after, shadowed),
      label: label,
      message: message,
    ),
  ActionExpr(:final child, :final summary, :final code) => ActionExpr(
    _replaceShadowedBuiltins(child, shadowed),
    summary,
    code: code,
  ),
  _ => expr,
};
