import 'package:petitparser/petitparser.dart';

import '../model.dart';

/// Parses PEG/EBNF grammar source into a [GrammarModel].
///
/// Throws a [ParserException] if [input] is not a valid grammar.
GrammarModel parsePeg(String input, {String name = 'Grammar'}) {
  final parsed = _defaultPegParser.parse(input).value;
  final resolvedName =
      parsed.definitionName?.primaryValue ??
      (name != 'Grammar' ? name : parsed.name);
  return parsed.copyWith(name: resolvedName);
}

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
  'position': BuiltinChar.position,
};

/// Grammar definition for the PetitParser Workbench PEG/EBNF notation.
///
/// Supports file-level annotations (`@name`, `@lang`, `@header`, `@member`),
/// rule/parameter annotations (`@type`, `@generic`), semicolon-free multi-line
/// rules, rule parameters (`rule(@type('T') a, b)`), ordered choices (`/` or
/// `|`), sequences, lookahead (`&`, `!`), quantifiers (`*`, `+`, `?`, `{n}`,
/// `{m,n}`, `{m,}`), separated lists (`elem % sep`), PetitParser structural
/// modifiers (`@trim`, `@flatten`, `@token`, `@end`, `@skip`, `@label`,
/// `@lazy`, `@greedy`), portable combinators (`@pick`, `@permute`, `position`),
/// host-language semantic actions (`@map`, `@where`, `@cast`, `@castList`,
/// `@constant`, `@callCC`), single/double/triple-quoted string literals with
/// optional `i` suffix, character classes (`[a-z]`, `[^"\\]`), built-ins,
/// `failure('msg')`, and preserved `#`, `//`, and `/* ... */` comments.
class PegGrammarDefinition extends GrammarDefinition<GrammarModel> {
  @override
  Parser<GrammarModel> start() =>
      seq3(
        ref0(fileAnnotationEntry).star(),
        ref0(rule).plus(),
        ref0(trivia),
      ).end().map3((fileEntries, rawRules, _) {
        TargetCode? definitionName;
        String? defaultLanguage;
        final headers = <TargetCode>[];
        final members = <TargetCode>[];
        final fileComments = <String>[];

        for (final (leading, (kind, value)) in fileEntries) {
          for (final item in leading) {
            if (item != null) fileComments.add(item);
          }
          switch (kind) {
            case 'name':
              definitionName = value as TargetCode;
            case 'lang':
              defaultLanguage = value as String;
            case 'header':
              headers.add(value as TargetCode);
            case 'member':
              members.add(value as TargetCode);
          }
        }

        final declaredRuleNames = {for (final (_, r) in rawRules) r.name};
        final rules = <GrammarRule>[];
        for (var i = 0; i < rawRules.length; i++) {
          final (leading, rule) = rawRules[i];
          if (i == 0) {
            final (beforeBlank, afterBlank) = _splitCommentsAtLastBlankLine(
              leading,
            );
            fileComments.addAll(beforeBlank);
            final ruleDoc = afterBlank.isEmpty ? null : afterBlank.join('\n');
            rules.add(
              _resolveShadowedNames(
                rule.copyWith(docComment: ruleDoc),
                declaredRuleNames,
              ),
            );
          } else {
            final comments = [for (final item in leading) ?item];
            final ruleDoc = comments.isEmpty ? null : comments.join('\n');
            rules.add(
              _resolveShadowedNames(
                rule.copyWith(docComment: ruleDoc),
                declaredRuleNames,
              ),
            );
          }
        }

        final grammarDoc = fileComments.isEmpty
            ? null
            : fileComments.join('\n');
        return GrammarModel(
          name: definitionName?.primaryValue ?? 'Grammar',
          definitionName: definitionName,
          defaultLanguage: defaultLanguage,
          headers: headers,
          members: members,
          docComment: grammarDoc,
          rules: rules,
        );
      });

  // ---------------------------------------------------------------------------
  // Whitespace & Comments
  // ---------------------------------------------------------------------------

  /// Pure whitespace (without comments).
  Parser<void> ws() => whitespace().star();

  /// Structured trivia capturing comments (non-null strings) and blank-line
  /// separators (`null`).
  Parser<List<String?>> trivia() => ref0(triviaItem).star().map((items) {
    final out = <String?>[];
    for (final (keep, text) in items) {
      if (keep) out.add(text);
    }
    return out;
  });

  Parser<(bool, String?)> triviaItem() => [
    whitespace().plusString().map(
      (s) => _hasBlankLine(s) ? (true, null) : (false, null),
    ),
    ref0(lineComment).map((text) => (true, text)),
    ref0(blockComment).map((text) => (true, text)),
  ].toChoiceParser();

  /// Whitespace and comments discarded inside parenthesized lists or before
  /// delimiters.
  Parser<void> hidden() => ref0(hiddenItem).star();

  Parser<void> hiddenItem() =>
      [whitespace(), ref0(lineComment), ref0(blockComment)].toChoiceParser();

  Parser<String> lineComment() => seq2(
    [char('#'), string('//')].toChoiceParser(),
    pattern('^\r\n').starString(),
  ).map2((_, body) => _cleanLineComment(body));

  Parser<String> blockComment() => seq3(
    string('/*'),
    seq2(string('*/').not(), any()).star().flatten(),
    string('*/'),
  ).map3((_, body, _) => _cleanBlockComment(body));

  Parser<T> wsTok<T>(Parser<T> parser) => parser.skip(after: ref0(ws));

  Parser<String> wsTokString(Parser<String> parser) =>
      parser.skip(after: ref0(ws));

  Parser<T> hiddenTok<T>(Parser<T> parser) => parser.skip(after: ref0(hidden));

  Parser<String> hiddenTokString(Parser<String> parser) =>
      parser.skip(after: ref0(hidden));

  // ---------------------------------------------------------------------------
  // File-level & Rule-level Annotations
  // ---------------------------------------------------------------------------

  Parser<(List<String?>, (String, Object))> fileAnnotationEntry() =>
      seq2(ref0(trivia), ref0(fileAnnotation));

  Parser<(String, Object)> fileAnnotation() => [
    seq3(
          char('@'),
          string('lang').skip(after: word().not()),
          ref0(singleStringArg),
        )
        .skip(after: ref0(ws))
        .map3((_, _, lang) => ('lang', lang.trim().toLowerCase() as Object)),
    seq3(
      char('@'),
      [
        string('header'),
        string('member'),
        string('name'),
      ].toChoiceParser().skip(after: word().not()),
      ref0(codeArgs),
    ).skip(after: ref0(ws)).map3((_, kind, code) => (kind, code as Object)),
  ].toChoiceParser();

  Parser<(String, TargetCode)> ruleAnnotation() => seq3(
    char('@'),
    [
      string('generic'),
      string('type'),
    ].toChoiceParser().skip(after: word().not()),
    ref0(codeArgs),
  ).skip(after: ref0(ws)).map3((_, kind, code) => (kind, code));

  Parser<TargetCode> typeAnnotation() => seq3(
    char('@'),
    string('type').skip(after: word().not()),
    ref0(codeArgs),
  ).skip(after: ref0(hidden)).map3((_, _, code) => code);

  Parser<String> singleStringArg() => ref1(
    hiddenTokString,
    ref0(pegString),
  ).skip(before: ref1(hiddenTok, char('(')), after: ref1(hiddenTok, char(')')));

  Parser<TargetCode> codeArgs() => seq3(
    ref1(hiddenTok, char('(')),
    ref0(codeArg).plusSeparated(ref1(hiddenTok, char(','))),
    seq2(ref1(hiddenTok, char(',')).optional(), char(')')),
  ).map3((_, list, _) => _buildTargetCode(list.elements));

  Parser<(String?, String)> codeArg() => seq2(
    seq2(
      ref1(hiddenTokString, ref0(identifier)),
      ref1(hiddenTok, char(':')),
    ).map2((name, _) => name).optional(),
    ref1(hiddenTokString, ref0(pegString)),
  );

  // ---------------------------------------------------------------------------
  // Rules
  // ---------------------------------------------------------------------------

  /// Rule definition with leading trivia and optional `@type`/`@generic`:
  /// `(@type(...) | @generic(...))* name ( '(' params ')' )? ('<-' | '=' | '::=') expr ';'?`.
  Parser<(List<String?>, GrammarRule)> rule() =>
      seq7(
        ref0(trivia),
        seq2(ref0(ruleAnnotation), ref0(trivia)).star(),
        ref1(wsTokString, ref0(identifier)),
        ref0(paramList).optional(),
        ref1(wsTokString, ref0(assignOp)),
        ref0(choice),
        seq2(ref0(hidden), char(';')).skip(after: ref0(ws)).optional(),
      ).map7((leading, annEntries, name, params, _, expr, _) {
        TargetCode? type;
        TargetCode? generic;
        final allLeading = <String?>[...leading];
        for (final ((kind, value), trailingTrivia) in annEntries) {
          if (kind == 'type') type = value;
          if (kind == 'generic') generic = value;
          for (final item in trailingTrivia) {
            if (item != null) allLeading.add(item);
          }
        }
        return (
          allLeading,
          GrammarRule(
            name: name,
            parameters: params ?? const [],
            expression: expr,
            type: type,
            generic: generic,
          ),
        );
      });

  Parser<String> assignOp() =>
      [string('<-'), string('::='), char('=')].toChoiceParser();

  Parser<List<GrammarParameter>> paramList() => seq3(
    ref1(hiddenTok, char('(')),
    ref0(paramDecl).plusSeparated(ref1(hiddenTok, char(','))),
    seq2(ref1(hiddenTok, char(',')).optional(), ref1(wsTok, char(')'))),
  ).map3((_, list, _) => list.elements);

  Parser<GrammarParameter> paramDecl() => seq2(
    ref0(typeAnnotation).optional(),
    ref1(hiddenTokString, ref0(identifier)),
  ).map2((type, name) => GrammarParameter(name, type: type));

  /// Lookahead recognizing the start of a new rule definition so sequences
  /// terminate cleanly at line boundaries without requiring semicolons.
  Parser<void> ruleHeaderLookahead() => seq3(
    ref1(wsTokString, ref0(identifier)),
    ref0(paramList).optional(),
    ref0(assignOp),
  );

  /// Lookahead recognizing either a rule-level annotation (`@type`/`@generic`)
  /// or a rule header.
  Parser<void> ruleStartLookahead() =>
      [ref0(ruleAnnotation), ref0(ruleHeaderLookahead)].toChoiceParser();

  // ---------------------------------------------------------------------------
  // Expressions
  // ---------------------------------------------------------------------------

  /// Choice separator (`/` or `|`) preserving any leading comments for the
  /// following branch.
  Parser<List<String>> choiceSep() => seq2(
    ref0(trivia),
    anyOf('/|'),
  ).skip(after: ref0(ws)).map2((items, _) => [for (final s in items) ?s]);

  /// Ordered choice: `sequence ( ('/' | '|') sequence )*`.
  Parser<GrammarExpr> choice() =>
      seq2(ref0(sequence), seq2(ref0(choiceSep), ref0(sequence)).star()).map2((
        first,
        rest,
      ) {
        if (rest.isEmpty) return first;
        final alts = <GrammarExpr>[first];
        for (final (comments, seq) in rest) {
          if (comments.isEmpty) {
            alts.add(seq);
          } else if (seq is CommentExpr) {
            alts.add(
              CommentExpr(seq.child, '${comments.join('\n')}\n${seq.comment}'),
            );
          } else {
            alts.add(CommentExpr(seq, comments.join('\n')));
          }
        }
        return ChoiceExpr(alts);
      });

  /// Sequence: one or more prefix expressions.
  Parser<GrammarExpr> sequence() => ref0(prefix)
      .plus()
      .map((items) => items.length == 1 ? items.first : SequenceExpr(items));

  /// Optional inline comment(s) preceding an expression item (stopping cleanly
  /// before any new rule header or rule annotation).
  Parser<List<String>> inlineComments() =>
      [ref0(lineComment), ref0(blockComment)]
          .toChoiceParser()
          .skip(after: ref0(ws))
          .star()
          .skip(after: ref0(ruleStartLookahead).not());

  /// Prefix lookahead (`&expr`, `!expr`) or postfix expression, with optional
  /// leading inline comment(s).
  Parser<GrammarExpr> prefix() =>
      seq2(ref0(inlineComments), ref0(prefixBody)).map2(
        (comments, expr) =>
            comments.isEmpty ? expr : CommentExpr(expr, comments.join('\n')),
      );

  Parser<GrammarExpr> prefixBody() => [
    seq2(
      ref1(wsTok, char('&')),
      ref0(prefix),
    ).map2((_, expr) => LookaheadExpr(expr, positive: true)),
    seq2(
      ref1(wsTok, char('!')),
      ref0(prefix),
    ).map2((_, expr) => LookaheadExpr(expr, positive: false)),
    ref0(postfix),
  ].toChoiceParser();

  /// Postfix operators: quantifiers, separated lists, modifiers, and actions.
  Parser<GrammarExpr> postfix() => seq2(
    ref0(primary),
    ref0(postfixOp).star(),
  ).map2((expr, ops) => ops.fold(expr, (current, op) => op(current)));

  Parser<GrammarExpr Function(GrammarExpr)> postfixOp() => [
    ref1(wsTok, char('*')).map(
      (_) =>
          (GrammarExpr e) => RepeatExpr(e, 0, null),
    ),
    ref1(wsTok, char('+')).map(
      (_) =>
          (GrammarExpr e) => RepeatExpr(e, 1, null),
    ),
    ref1(wsTok, char('?')).map(
      (_) =>
          (GrammarExpr e) => OptionalExpr(e),
    ),
    ref0(repeatRangeOp),
    ref0(separatedOp),
    ref0(pickOp),
    ref0(permuteOp),
    ref0(actionOp),
    ref0(modifierOp),
  ].toChoiceParser();

  Parser<GrammarExpr Function(GrammarExpr)> separatedOp() =>
      seq3(
        char('%'),
        [
          char('+').map((_) => (1, null as int?)),
          seq3(
            ref1(hiddenTok, char('{')),
            seq2(
              ref1(hiddenTok, ref0(integer)),
              seq2(
                ref1(hiddenTok, char(',')),
                ref1(hiddenTok, ref0(integer)).optional(),
              ).optional(),
            ),
            ref1(hiddenTok, char('}')),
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
        ref1(hiddenTok, char('{')),
        seq2(
          ref1(hiddenTok, ref0(integer)),
          seq2(
            ref1(hiddenTok, char(',')),
            ref1(hiddenTok, ref0(integer)).optional(),
          ).optional(),
        ),
        ref1(wsTok, char('}')),
      ).map3((_, bounds, _) {
        final (min, maxPart) = bounds;
        if (maxPart == null) {
          return (GrammarExpr e) => RepeatExpr(e, min, min);
        }
        final (_, max) = maxPart;
        return (GrammarExpr e) => RepeatExpr(e, min, max);
      });

  // ---------------------------------------------------------------------------
  // Portable Structural Combinators (@pick, @permute)
  // ---------------------------------------------------------------------------

  Parser<GrammarExpr Function(GrammarExpr)> pickOp() =>
      seq3(
            char('@'),
            string('pick').skip(after: word().not()),
            ref0(signedInteger).skip(
              before: ref1(hiddenTok, char('(')),
              after: seq2(ref0(hidden), char(')')),
            ),
          )
          .skip(after: ref0(ws))
          .map3(
            (_, _, index) =>
                (GrammarExpr e) => PickExpr(e, index),
          );

  Parser<GrammarExpr Function(GrammarExpr)> permuteOp() =>
      seq3(
            char('@'),
            string('permute').skip(after: word().not()),
            seq3(
              ref1(hiddenTok, char('(')),
              ref0(signedInteger)
                  .skip(after: ref0(hidden))
                  .plusSeparated(ref1(hiddenTok, char(','))),
              seq2(ref1(hiddenTok, char(',')).optional(), char(')')),
            ).map3((_, list, _) => list.elements),
          )
          .skip(after: ref0(ws))
          .map3(
            (_, _, indexes) =>
                (GrammarExpr e) => PermuteExpr(e, indexes),
          );

  // ---------------------------------------------------------------------------
  // Host-Language Actions (@map, @where, @cast, @castList, @constant, @callCC)
  // ---------------------------------------------------------------------------

  Parser<GrammarExpr Function(GrammarExpr)> actionOp() => [
    ref0(mapActionOp),
    ref0(whereActionOp),
    ref0(simpleActionOp),
  ].toChoiceParser();

  Parser<GrammarExpr Function(GrammarExpr)> mapActionOp() =>
      seq3(char('@'), string('map').skip(after: word().not()), ref0(mapArgs))
          .skip(after: ref0(ws))
          .map3(
            (_, _, parsed) =>
                (GrammarExpr e) =>
                    ActionExpr(e, ActionKind.map, parsed.$1, arity: parsed.$2),
          );

  Parser<(TargetCode, int?)> mapArgs() =>
      seq3(
        ref1(hiddenTok, char('(')),
        ref0(mapArg).plusSeparated(ref1(hiddenTok, char(','))),
        seq2(ref1(hiddenTok, char(',')).optional(), char(')')),
      ).map3((_, list, _) {
        final codeEntries = <(String?, String)>[];
        int? arity;
        for (final (key, val) in list.elements) {
          if (key == 'arity' && val is int) {
            arity = val;
          } else if (val is String) {
            codeEntries.add((key, val));
          }
        }
        return (_buildTargetCode(codeEntries), arity);
      });

  Parser<(String?, Object)> mapArg() => [
    seq3(
      string('arity').skip(after: word().not()).skip(after: ref0(hidden)),
      ref1(hiddenTok, char(':')),
      ref1(hiddenTok, ref0(integer)),
    ).map3((_, _, n) => ('arity', n as Object)),
    ref0(codeArg).map((pair) => (pair.$1, pair.$2 as Object)),
  ].toChoiceParser();

  Parser<GrammarExpr Function(GrammarExpr)> whereActionOp() =>
      seq3(
            char('@'),
            string('where').skip(after: word().not()),
            ref0(whereArgs),
          )
          .skip(after: ref0(ws))
          .map3(
            (_, _, parsed) =>
                (GrammarExpr e) => ActionExpr(
                  e,
                  ActionKind.where,
                  parsed.$1,
                  message: parsed.$2,
                ),
          );

  Parser<(TargetCode, String?)> whereArgs() =>
      seq3(
        ref1(hiddenTok, char('(')),
        ref0(codeArg).plusSeparated(ref1(hiddenTok, char(','))),
        seq2(ref1(hiddenTok, char(',')).optional(), char(')')),
      ).map3((_, list, _) {
        final codeEntries = <(String?, String)>[];
        String? message;
        for (final (key, val) in list.elements) {
          if (key == 'message') {
            message = val;
          } else {
            codeEntries.add((key, val));
          }
        }
        return (_buildTargetCode(codeEntries), message);
      });

  Parser<GrammarExpr Function(GrammarExpr)> simpleActionOp() =>
      seq3(
        char('@'),
        [
          string('castList'),
          string('constant'),
          string('callCC'),
          string('cast'),
        ].toChoiceParser().skip(after: word().not()),
        ref0(codeArgs),
      ).skip(after: ref0(ws)).map3((_, name, code) {
        final kind = switch (name) {
          'castList' => ActionKind.castList,
          'constant' => ActionKind.constant,
          'callCC' => ActionKind.callCC,
          'cast' => ActionKind.cast,
          _ => throw FormatException('Unknown action @$name'),
        };
        return (GrammarExpr e) => ActionExpr(e, kind, code);
      });

  // ---------------------------------------------------------------------------
  // Structural Modifiers (@trim, @flatten, @token, @end, @skip, @label, @lazy, @greedy)
  // ---------------------------------------------------------------------------

  Parser<GrammarExpr Function(GrammarExpr)> modifierOp() =>
      seq3(
        char('@'),
        ref0(modifierName),
        ref0(modifierArgs).optional(),
      ).skip(after: ref0(ws)).map3((_, name, rawArgs) {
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
      .plusSeparated(ref1(hiddenTok, char(',')))
      .map((list) => list.elements)
      .skip(
        before: ref1(hiddenTok, char('(')),
        after: seq2(ref0(hidden), char(')')),
      );

  Parser<(String?, GrammarExpr)> modifierArg() => seq2(
    seq2(
      ref1(hiddenTokString, ref0(identifier)),
      ref1(hiddenTok, char(':')),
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

  // ---------------------------------------------------------------------------
  // Primary Expressions & Terminals
  // ---------------------------------------------------------------------------

  /// Primary expressions.
  Parser<GrammarExpr> primary() => [
    ref0(grouped),
    ref0(stringLiteral),
    ref0(charClass),
    ref0(failureExpr),
    ref0(builtinTerminal),
    ref0(ruleCall),
  ].toChoiceParser();

  Parser<GrammarExpr> grouped() => ref0(choice).skip(
    before: ref1(wsTok, char('(')),
    after: seq2(ref0(hidden), char(')')).skip(after: ref0(ws)),
  );

  Parser<GrammarExpr> stringLiteral() =>
      seq2(ref0(pegString), char('i').optional())
          .skip(after: ref0(ws))
          .map2(
            (value, flag) => StringLiteralExpr(value, ignoreCase: flag != null),
          );

  Parser<String> pegString() => [
    ref0(tripleSingleQuoted),
    ref0(tripleDoubleQuoted),
    ref0(singleQuoted),
    ref0(doubleQuoted),
  ].toChoiceParser();

  Parser<String> tripleSingleQuoted() => seq3(
    string("'''"),
    [string('\r\n'), char('\n')].toChoiceParser().optional(),
    ref0(tripleSingleChar).star(),
  ).skip(after: string("'''")).map3((_, _, chars) => chars.join());

  Parser<String> tripleSingleChar() => [
    ref0(escapeSequence),
    seq2(string("'''").not(), any()).map2((_, ch) => ch),
  ].toChoiceParser();

  Parser<String> tripleDoubleQuoted() => seq3(
    string('"""'),
    [string('\r\n'), char('\n')].toChoiceParser().optional(),
    ref0(tripleDoubleChar).star(),
  ).skip(after: string('"""')).map3((_, _, chars) => chars.join());

  Parser<String> tripleDoubleChar() => [
    ref0(escapeSequence),
    seq2(string('"""').not(), any()).map2((_, ch) => ch),
  ].toChoiceParser();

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
    wsTokString,
    ref0(charClassItem)
        .plusString(message: 'character class content expected')
        .skip(before: char('['), after: char(']')),
  ).map(CharClassExpr.new);

  Parser<String> charClassItem() => [
    seq2(char(r'\'), any()).flatten(message: 'escape expected'),
    noneOf(']'),
  ].toChoiceParser();

  Parser<void> identBoundary() => [word(), char('-')].toChoiceParser().not();

  Parser<GrammarExpr> failureExpr() => seq2(
    string('failure')
        .skip(after: ref0(identBoundary))
        .skip(after: ref0(hidden)),
    ref1(
      hiddenTokString,
      ref0(pegString),
    ).skip(before: ref1(hiddenTok, char('(')), after: ref1(wsTok, char(')'))),
  ).map2((_, message) => FailureExpr(message));

  Parser<GrammarExpr> builtinTerminal() =>
      ref1(
            wsTokString,
            [for (final name in _builtins.keys) string(name)]
                .toChoiceParser()
                .skip(after: ref0(identBoundary)),
          )
          .skip(before: ref0(ruleHeaderLookahead).not())
          .map((name) => BuiltinCharExpr(_builtins[name] ?? BuiltinChar.any));

  Parser<GrammarExpr> ruleCall() =>
      seq2(ref0(identifier), ref0(argList).optional())
          .skip(before: ref0(ruleHeaderLookahead).not(), after: ref0(ws))
          .map2((name, args) => RefExpr(name, arguments: args ?? const []));

  Parser<List<GrammarExpr>> argList() => ref0(choice)
      .plusSeparated(ref1(hiddenTok, char(',')))
      .map((list) => list.elements)
      .skip(
        before: ref1(hiddenTok, char('(')),
        after: seq2(ref0(hidden), char(')')),
      );

  Parser<String> identifier() => seq2(
    [letter(), char('_')].toChoiceParser(),
    [word(), char('-')].toChoiceParser().starString(),
  ).flatten(message: 'identifier expected');

  Parser<int> integer() =>
      digit().plusString(message: 'integer expected').map(int.parse);

  Parser<int> signedInteger() => seq2(
    char('-').optional(),
    digit().plusString(message: 'integer expected'),
  ).map2((sign, digits) => int.parse(sign == null ? digits : '-$digits'));
}

TargetCode _buildTargetCode(List<(String?, String)> entries) {
  String? defaultValue;
  final byLanguage = <String, String>{};
  for (final (key, val) in entries) {
    if (key == null) {
      defaultValue = val;
    } else {
      byLanguage[key.toLowerCase()] = val;
    }
  }
  return TargetCode(defaultValue: defaultValue, byLanguage: byLanguage);
}

bool _hasBlankLine(String ws) {
  var newlines = 0;
  var i = 0;
  while (i < ws.length) {
    final c = ws.codeUnitAt(i++);
    if (c == 0x0D) {
      if (i < ws.length && ws.codeUnitAt(i) == 0x0A) i++;
      if (++newlines >= 2) return true;
    } else if (c == 0x0A) {
      if (++newlines >= 2) return true;
    }
  }
  return false;
}

(List<String>, List<String>) _splitCommentsAtLastBlankLine(
  List<String?> items,
) {
  var lastBlank = -1;
  for (var i = 0; i < items.length; i++) {
    if (items[i] == null) lastBlank = i;
  }
  if (lastBlank < 0) {
    return (const [], [for (final item in items) ?item]);
  }
  final before = <String>[];
  final after = <String>[];
  for (var i = 0; i < items.length; i++) {
    final item = items[i];
    if (item != null) {
      if (i < lastBlank) {
        before.add(item);
      } else {
        after.add(item);
      }
    }
  }
  return (before, after);
}

String _cleanLineComment(String raw) {
  final trimmedRight = raw.trimRight();
  return trimmedRight.startsWith(' ')
      ? trimmedRight.substring(1)
      : trimmedRight;
}

String _cleanBlockComment(String raw) {
  final lines = raw.split('\n');
  if (lines.length == 1) return raw.trim();
  final cleaned = <String>[];
  for (final line in lines) {
    var s = line.trim();
    if (s.startsWith('*')) {
      s = s.substring(1);
      if (s.startsWith(' ')) s = s.substring(1);
    }
    cleaned.add(s);
  }
  while (cleaned.isNotEmpty && cleaned.first.isEmpty) {
    cleaned.removeAt(0);
  }
  while (cleaned.isNotEmpty && cleaned.last.isEmpty) {
    cleaned.removeLast();
  }
  return cleaned.join('\n');
}

GrammarRule _resolveShadowedNames(
  GrammarRule rule,
  Set<String> declaredRuleNames,
) {
  final shadowed = <String>{
    for (final p in rule.parameters)
      if (_builtins.containsKey(p.name)) p.name,
    for (final name in declaredRuleNames)
      if (_builtins.containsKey(name)) name,
  };
  if (shadowed.isEmpty) return rule;
  // Avoid turning a delegating rule such as `newline <- newline` into direct
  // left recursion when its body is the identically named built-in terminal.
  if (rule.expression case BuiltinCharExpr(:final kind)
      when rule.parameters.isEmpty && kind.name == rule.name) {
    return rule;
  }
  return rule.copyWith(
    expression: _replaceShadowedBuiltins(rule.expression, shadowed),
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
  PickExpr(:final child, :final index) => PickExpr(
    _replaceShadowedBuiltins(child, shadowed),
    index,
  ),
  PermuteExpr(:final child, :final indexes) => PermuteExpr(
    _replaceShadowedBuiltins(child, shadowed),
    indexes,
  ),
  CommentExpr(:final child, :final comment) => CommentExpr(
    _replaceShadowedBuiltins(child, shadowed),
    comment,
  ),
  ActionExpr(
    :final child,
    :final kind,
    :final code,
    :final arity,
    :final message,
  ) =>
    ActionExpr(
      _replaceShadowedBuiltins(child, shadowed),
      kind,
      code,
      arity: arity,
      message: message,
    ),
  _ => expr,
};
