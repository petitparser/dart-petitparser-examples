import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';

import '../model.dart';

/// Parses Workbench PEG/EBNF grammar source into a [GrammarModel].
///
/// Throws a [ParserException] if [input] is not a valid grammar.
GrammarModel parsePeg(String input, {String name = 'Grammar'}) {
  final parsed = pegParser.parse(input).value;
  final resolvedName =
      parsed.definitionName ?? (name != 'Grammar' ? name : parsed.name);
  return parsed.copyWith(name: resolvedName);
}

/// Default compiled (and optimized) parser for the Workbench PEG/EBNF syntax.
final Parser<GrammarModel> pegParser = optimize(PegGrammarDefinition().build());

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

/// Grammar definition for the PetitParser Workbench PEG/EBNF notation (v1).
///
/// Supports native file declarations (`grammar Name(lang)`, `header { ... }`,
/// `member { ... }`), typed/generic/parameterized rules
/// (`name<T>(param: Type): ReturnType = expr`), ordered choice (`/`),
/// sequences, lookahead (`&`, `!`), quantifiers (`*`, `+`, `?`, `{n}`,
/// `{m,n}`, `{m,}`), separated lists (`elem % sep`, `%+`, `%{m,n}`),
/// dot-chained modifiers and combinators (`.trim(...)`, `.flatten(...)`,
/// `.token()`, `.end(...)`, `.skip(before: ..., after: ...)`, `.label(...)`,
/// `.pick(...)`, `.permute(...)`, `.lazy(...)`, `.greedy(...)`,
/// `.starString(...)`, `.plusString(...)`, `.timesString(...)`,
/// `.repeatString(...)`), host-language actions (`.map { ... }`,
/// `.where({ ... }, message: '...')`, `.cast<T>()`, `.castList<T>()`,
/// `.constant { ... }`, `.callCC { ... }`), string literals with optional `i`
/// suffix, character classes (`[a-z]`, `[^"\\]`), built-ins, `failure('msg')`,
/// and preserved `//` and `/* ... */` comments.
class PegGrammarDefinition extends GrammarDefinition<GrammarModel> {
  @override
  Parser<GrammarModel> start() =>
      seq3(
        ref0(_fileDeclEntry).star(),
        ref0(rule).plus(),
        ref0(trivia),
      ).end().map3((fileEntries, rawRules, _) {
        String? definitionName;
        String? language;
        final headers = <String>[];
        final members = <String>[];
        final fileComments = <String>[];

        for (final (leading, decl) in fileEntries) {
          for (final item in leading) {
            if (item != null) fileComments.add(item);
          }
          switch (decl) {
            case _GrammarHeaderDecl(:final name, :final lang):
              if (name != null) definitionName = name;
              if (lang != null) language = lang;
            case _CodeSectionDecl(kind: 'header', :final code):
              headers.add(code);
            case _CodeSectionDecl(kind: 'member', :final code):
              members.add(code);
            default:
              break;
          }
        }

        final declaredRuleNames = {for (final (_, r, _) in rawRules) r.name};
        final rules = <GrammarRule>[];
        for (var i = 0; i < rawRules.length; i++) {
          final (leading, rule, trailingComment) = rawRules[i];
          final List<String> docParts;
          if (i == 0) {
            final (beforeBlank, afterBlank) = _splitCommentsAtLastBlankLine(
              leading,
            );
            fileComments.addAll(beforeBlank);
            docParts = [...afterBlank];
          } else {
            docParts = [for (final item in leading) ?item];
          }
          if (trailingComment != null) {
            docParts.add(trailingComment);
          }
          final ruleDoc = docParts.isEmpty ? null : docParts.join('\n');
          rules.add(
            _resolveShadowedNames(
              rule.copyWith(docComment: ruleDoc),
              declaredRuleNames,
            ),
          );
        }

        final grammarDoc = fileComments.isEmpty
            ? null
            : fileComments.join('\n');
        return GrammarModel(
          name: definitionName ?? 'Grammar',
          definitionName: definitionName,
          language: language,
          headers: headers,
          members: members,
          docComment: grammarDoc,
          rules: rules,
        );
      });

  // ---------------------------------------------------------------------------
  // Whitespace & Comments
  // ---------------------------------------------------------------------------

  /// Horizontal whitespace (space or tab only — does not cross line endings).
  Parser<void> hws() => anyOf(' \t').star();

  /// Pure whitespace including line endings (without comments).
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
    string('//'),
    pattern('^\r\n').starString(),
  ).map2((_, body) => _cleanLineComment(body));

  Parser<String> blockComment() => seq3(
    string('/*'),
    any().starLazy(string('*/')).flatten(message: 'block comment body'),
    string('*/'),
  ).map3((_, body, _) => _cleanBlockComment(body));

  Parser<T> hwsTok<T>(Parser<T> parser) => parser.skip(after: ref0(hws));

  Parser<T> wsTok<T>(Parser<T> parser) => parser.skip(after: ref0(ws));

  Parser<T> hiddenTok<T>(Parser<T> parser) => parser.skip(after: ref0(hidden));

  // ---------------------------------------------------------------------------
  // File-level Declarations (grammar / header / member)
  // ---------------------------------------------------------------------------

  Parser<(List<String?>, _FileDecl)> _fileDeclEntry() =>
      seq2(ref0(trivia), ref0(_fileDecl));

  Parser<_FileDecl> _fileDecl() =>
      [ref0(_grammarDecl), ref0(_headerOrMemberDecl)].toChoiceParser();

  /// `grammar Name` or `grammar Name(dart)` or `grammar (dart)`.
  ///
  /// Uses negative lookahead for [ruleHeaderLookahead] so rules named
  /// `grammar = ...`, `grammar(x) = ...`, or `grammar: Type = ...` still parse
  /// cleanly as production rules.
  Parser<_FileDecl> _grammarDecl() =>
      seq2(
            string('grammar')
                .skip(after: ref0(identBoundary))
                .skip(after: ref0(hws)),
            [
              seq2(
                hwsTok(ref0(identifier)),
                ref0(grammarLangArg).optional(),
              ).map2(
                (name, lang) => _GrammarHeaderDecl(name: name, lang: lang),
              ),
              ref0(grammarLangArg)
                  .map((lang) => _GrammarHeaderDecl(lang: lang)),
            ].toChoiceParser(),
          )
          .skip(
            before: ref0(ruleHeaderLookahead).not(),
            after: seq2(ref0(hws), char(';')).optional(),
          )
          .map2((_, decl) => decl);

  Parser<String> grammarLangArg() => seq3(
    hiddenTok(char('(')),
    seq2(
      seq2(
        string('language')
            .skip(after: ref0(identBoundary))
            .skip(after: ref0(hidden)),
        hiddenTok(char(':')),
      ).optional(),
      [
        ref0(pegString),
        ref0(identifier),
      ].toChoiceParser().skip(after: ref0(hidden)),
    ).map2((_, lang) => lang.trim().toLowerCase()),
    hwsTok(char(')')),
  ).map3((_, lang, _) => lang);

  /// `header { ... }` or `member { ... }` (also accepts quoted string fallback
  /// for unbalanced or CR-containing blocks).
  Parser<_FileDecl> _headerOrMemberDecl() => seq2(
    [string('header'), string('member')]
        .toChoiceParser()
        .skip(after: ref0(identBoundary))
        .skip(after: ref0(hidden)),
    ref0(codeValue),
  ).skip(after: ref0(hws)).map2(_CodeSectionDecl.new);

  // ---------------------------------------------------------------------------
  // Balanced Code Blocks & Type Annotations
  // ---------------------------------------------------------------------------

  /// Balanced host-language `{ ... }` code block supporting nested braces,
  /// comments, and single/double/triple/raw string literals.
  Parser<String> codeBlock() =>
      ref0(rawCodeBlock).map(_extractCodeBlockContent);

  Parser<String> rawCodeBlock() => seq3(
    char('{'),
    ref0(codeBlockAtom).star(),
    char('}'),
  ).flatten(message: 'code block expected');

  Parser<void> codeBlockAtom() => [
    ref0(rawCodeBlock),
    seq2(string('//'), pattern('^\r\n').starString()),
    seq3(string('/*'), any().starLazy(string('*/')), string('*/')),
    ref0(hostString),
    word().plus(),
    noneOf('{}'),
  ].toChoiceParser();

  Parser<void> hostString() => [
    seq3(string("r'''"), any().starLazy(string("'''")), string("'''")),
    seq3(string('r"""'), any().starLazy(string('"""')), string('"""')),
    seq3(string("r'"), noneOf("'").starString(), char("'")),
    seq3(string('r"'), noneOf('"').starString(), char('"')),
    seq3(
      string("'''"),
      [
        seq2(char(r'\'), any()),
        seq2(char(r'$'), ref0(rawCodeBlock)),
        seq2(string("'''").not(), any()),
      ].toChoiceParser().star(),
      string("'''"),
    ),
    seq3(
      string('"""'),
      [
        seq2(char(r'\'), any()),
        seq2(char(r'$'), ref0(rawCodeBlock)),
        seq2(string('"""').not(), any()),
      ].toChoiceParser().star(),
      string('"""'),
    ),
    seq3(
      char("'"),
      [
        seq2(char(r'\'), any()),
        seq2(char(r'$'), ref0(rawCodeBlock)),
        noneOf(r"'\"),
      ].toChoiceParser().star(),
      char("'"),
    ),
    seq3(
      char('"'),
      [
        seq2(char(r'\'), any()),
        seq2(char(r'$'), ref0(rawCodeBlock)),
        noneOf(r'"\'),
      ].toChoiceParser().star(),
      char('"'),
    ),
  ].toChoiceParser();

  /// Balanced `< ... >` generic type list, returning the inner trimmed text.
  Parser<String> angleGroup() =>
      ref0(rawAngleGroup).map((s) => s.substring(1, s.length - 1).trim());

  Parser<String> rawAngleGroup() => seq3(
    char('<'),
    [ref0(rawAngleGroup), noneOf('<>')].toChoiceParser().star(),
    char('>'),
  ).flatten(message: 'generic type expected');

  Parser<void> rawParenGroup() => seq3(
    char('('),
    [ref0(rawParenGroup), noneOf('()')].toChoiceParser().star(),
    char(')'),
  );

  Parser<void> rawBracketGroup() => seq3(
    char('['),
    [ref0(rawBracketGroup), noneOf('[]')].toChoiceParser().star(),
    char(']'),
  );

  Parser<String> paramTypeExpr() =>
      [
            ref0(rawAngleGroup),
            ref0(rawParenGroup),
            ref0(rawCodeBlock),
            ref0(rawBracketGroup),
            noneOf('<>{}[](),'),
          ]
          .toChoiceParser()
          .plus()
          .flatten(message: 'type expected')
          .map((s) => s.trim());

  Parser<String> returnTypeExpr() =>
      [
            ref0(rawAngleGroup),
            ref0(rawParenGroup),
            ref0(rawCodeBlock),
            ref0(rawBracketGroup),
            noneOf('<>{}[]()=\r\n'),
          ]
          .toChoiceParser()
          .plus()
          .flatten(message: 'return type expected')
          .map((s) => s.trim());

  // ---------------------------------------------------------------------------
  // Rules
  // ---------------------------------------------------------------------------

  /// Rule definition:
  /// `name (<Generic>)? ( '(' params ')' )? (':' ReturnType)? '=' expr ';'? ('//' trailing)?`
  Parser<(List<String?>, GrammarRule, String?)> rule() =>
      seq9(
        ref0(trivia),
        ref1(hwsTok, ref0(identifier)),
        ref1(hwsTok, ref0(angleGroup)).optional(),
        ref0(paramList).optional(),
        ref0(returnTypeAnnotation).optional(),
        ref1(wsTok, char('=')),
        ref0(choice),
        seq2(ref0(hws), char(';')).skip(after: ref0(hws)).optional(),
        seq2(ref0(hws), ref0(lineComment)).map2((_, c) => c).optional(),
      ).map9(
        (leading, name, generic, params, retType, _, expr, _, trailing) => (
          leading,
          GrammarRule(
            name: name,
            parameters: params ?? const [],
            expression: expr,
            type: retType,
            generic: generic,
          ),
          trailing,
        ),
      );

  Parser<String> returnTypeAnnotation() => seq2(
    ref1(hwsTok, char(':')),
    ref1(hwsTok, ref0(returnTypeExpr)),
  ).map2((_, type) => type);

  Parser<List<GrammarParameter>> paramList() => seq3(
    ref1(hiddenTok, char('(')),
    ref0(paramDecl).plusSeparated(ref1(hiddenTok, char(','))),
    seq2(ref1(hiddenTok, char(',')).optional(), ref1(hwsTok, char(')'))),
  ).map3((_, list, _) => list.elements);

  Parser<GrammarParameter> paramDecl() => seq2(
    ref1(hiddenTok, ref0(identifier)),
    seq2(
      ref1(hiddenTok, char(':')),
      ref1(hiddenTok, ref0(paramTypeExpr)),
    ).map2((_, type) => type).optional(),
  ).map2((name, type) => GrammarParameter(name, type: type));

  /// Lookahead recognizing the start of a new rule definition so sequences
  /// terminate cleanly at line boundaries without requiring semicolons.
  Parser<void> ruleHeaderLookahead() => seq5(
    ref1(hwsTok, ref0(identifier)),
    ref1(hwsTok, ref0(angleGroup)).optional(),
    ref0(paramList).optional(),
    ref0(returnTypeAnnotation).optional(),
    char('='),
  );

  // ---------------------------------------------------------------------------
  // Expressions
  // ---------------------------------------------------------------------------

  /// Choice separator (`/`) preserving any leading comments for the following
  /// branch.
  Parser<List<String>> choiceSep() => seq2(
    ref0(trivia),
    char('/'),
  ).skip(after: ref0(ws)).map2((items, _) => [for (final s in items) ?s]);

  /// Ordered choice: `sequence ( '/' sequence )*`.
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

  /// Sequence: one or more prefix expressions separated by optional whitespace.
  Parser<GrammarExpr> sequence() =>
      seq2(
        ref0(prefix),
        seq2(ref0(ws), ref0(prefix)).map2((_, expr) => expr).star(),
      ).map2(
        (first, rest) => rest.isEmpty ? first : SequenceExpr([first, ...rest]),
      );

  /// Optional inline comment(s) preceding an expression item (stopping cleanly
  /// before any new rule header).
  Parser<List<String>> inlineComments() =>
      [ref0(lineComment), ref0(blockComment)]
          .toChoiceParser()
          .skip(after: ref0(ws))
          .star()
          .skip(after: ref0(ruleHeaderLookahead).not());

  /// Prefix lookahead (`&expr`, `!expr`) or separated/postfix expression, with
  /// optional leading inline comment(s).
  Parser<GrammarExpr> prefix() =>
      seq2(ref0(inlineComments), ref0(prefixBody)).map2(
        (comments, expr) =>
            comments.isEmpty ? expr : CommentExpr(expr, comments.join('\n')),
      );

  Parser<GrammarExpr> prefixBody() => [
    seq2(
      ref1(hwsTok, char('&')),
      ref0(prefix),
    ).map2((_, expr) => LookaheadExpr(expr, positive: true)),
    seq2(
      ref1(hwsTok, char('!')),
      ref0(prefix),
    ).map2((_, expr) => LookaheadExpr(expr, positive: false)),
    ref0(separated),
  ].toChoiceParser();

  /// Separated list (`elem % sep`, `elem %+ sep`, `elem %{m,n} sep`).
  ///
  /// Binds looser than postfix so `item %+ ','.trim()` parses without parens.
  Parser<GrammarExpr> separated() => seq2(
    ref0(postfix),
    ref0(separatedOp).star(),
  ).map2((expr, ops) => ops.fold(expr, (current, op) => op(current)));

  Parser<GrammarExpr Function(GrammarExpr)> separatedOp() =>
      seq3(
        char('%').skip(before: ref0(hidden)),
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
        ref0(postfix).skip(before: ref0(hidden)),
      ).map3((_, bounds, sep) {
        final min = bounds?.$1 ?? 0;
        final max = bounds?.$2;
        return (GrammarExpr e) => SeparatedExpr(e, sep, min: min, max: max);
      });

  /// Postfix operators: quantifiers and dot-chained modifiers/actions.
  Parser<GrammarExpr> postfix() => seq2(
    ref0(primary),
    ref0(postfixOp).star(),
  ).map2((expr, ops) => ops.fold(expr, (current, op) => op(current)));

  Parser<GrammarExpr Function(GrammarExpr)> postfixOp() => [
    ref1(hwsTok, char('*')).map(
      (_) =>
          (GrammarExpr e) => RepeatExpr(e, 0, null),
    ),
    ref1(hwsTok, char('+')).map(
      (_) =>
          (GrammarExpr e) => RepeatExpr(e, 1, null),
    ),
    ref1(hwsTok, char('?')).map(
      (_) =>
          (GrammarExpr e) => OptionalExpr(e),
    ),
    ref0(repeatRangeOp),
    ref0(dotOp),
  ].toChoiceParser();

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
        ref1(hwsTok, char('}')),
      ).map3((_, bounds, _) {
        final (min, maxPart) = bounds;
        if (maxPart == null) {
          return (GrammarExpr e) => RepeatExpr(e, min, min);
        }
        final (_, max) = maxPart;
        return (GrammarExpr e) => RepeatExpr(e, min, max);
      });

  // ---------------------------------------------------------------------------
  // Dot-chained Modifiers, Combinators & Actions
  // ---------------------------------------------------------------------------

  Parser<GrammarExpr Function(GrammarExpr)> dotOp() => [
    ref0(pickOp),
    ref0(permuteOp),
    ref0(optionalWithOp),
    ref0(failureJoinerOp),
    ref0(trailingOp),
    ref0(castActionOp),
    ref0(mapActionOp),
    ref0(whereActionOp),
    ref0(blockActionOp),
    ref0(stringRepeatOp),
    ref0(modifierOp),
  ].toChoiceParser().skip(before: seq2(ref0(hidden), char('.')));

  /// `.optionalWith { ... }` or `.optionalWith(...)`.
  Parser<GrammarExpr Function(GrammarExpr)> optionalWithOp() =>
      seq2(
            string('optionalWith')
                .skip(after: ref0(identBoundary))
                .skip(after: ref0(hws)),
            [
              ref0(codeBlock),
              seq3(
                ref1(hiddenTok, char('(')),
                ref1(hiddenTok, ref0(codeValue)),
                seq2(ref1(hiddenTok, char(',')).optional(), char(')')),
              ).map3((_, code, _) => code),
            ].toChoiceParser(),
          )
          .skip(after: ref0(hws))
          .map2(
            (_, code) =>
                (GrammarExpr e) => OptionalExpr(e, defaultValue: code),
          );

  /// `.failureJoiner(selectLast | selectFirst | selectFarthest | selectFarthestJoined)`.
  Parser<GrammarExpr Function(GrammarExpr)> failureJoinerOp() =>
      seq2(
            string('failureJoiner').skip(after: ref0(identBoundary)),
            seq3(
              ref1(hiddenTok, char('(')),
              ref1(
                hiddenTok,
                [
                  string('selectFarthestJoined')
                      .map((_) => ChoiceFailureJoiner.selectFarthestJoined),
                  string('selectFarthest')
                      .map((_) => ChoiceFailureJoiner.selectFarthest),
                  string('selectFirst')
                      .map((_) => ChoiceFailureJoiner.selectFirst),
                  string('selectLast')
                      .map((_) => ChoiceFailureJoiner.selectLast),
                ].toChoiceParser().skip(after: ref0(identBoundary)),
              ),
              char(')'),
            ).map3((_, joiner, _) => joiner),
          )
          .skip(after: ref0(hws))
          .map2(
            (_, joiner) =>
                (GrammarExpr e) => e is ChoiceExpr
                ? ChoiceExpr(e.children, failureJoiner: joiner)
                : ChoiceExpr([e], failureJoiner: joiner),
          );

  /// `.trailing()` marks a [SeparatedExpr] as accepting an optional trailing
  /// separator after its last element.
  Parser<GrammarExpr Function(GrammarExpr)> trailingOp() =>
      seq2(
            string('trailing').skip(after: ref0(identBoundary)),
            seq2(ref1(hiddenTok, char('(')), char(')')),
          )
          .skip(after: ref0(hws))
          .map(
            (_) =>
                (GrammarExpr e) => e is SeparatedExpr
                ? SeparatedExpr(
                    e.element,
                    e.separator,
                    min: e.min,
                    max: e.max,
                    optionalSeparatorAtEnd: true,
                  )
                : e,
          );

  Parser<GrammarExpr Function(GrammarExpr)> pickOp() =>
      seq2(
            string('pick').skip(after: ref0(identBoundary)),
            ref0(signedInteger).skip(
              before: ref1(hiddenTok, char('(')),
              after: seq2(ref0(hidden), char(')')),
            ),
          )
          .skip(after: ref0(hws))
          .map2(
            (_, index) =>
                (GrammarExpr e) => PickExpr(e, index),
          );

  Parser<GrammarExpr Function(GrammarExpr)> permuteOp() =>
      seq2(
            string('permute').skip(after: ref0(identBoundary)),
            seq3(
              ref1(hiddenTok, char('(')),
              ref0(permuteIndexList),
              seq2(ref0(hidden), char(')')),
            ).map3((_, indexes, _) => indexes),
          )
          .skip(after: ref0(hws))
          .map2(
            (_, indexes) =>
                (GrammarExpr e) => PermuteExpr(e, indexes),
          );

  Parser<List<int>> permuteIndexList() => [
    seq3(
      ref1(hiddenTok, char('[')),
      ref0(signedInteger)
          .skip(after: ref0(hidden))
          .plusSeparated(ref1(hiddenTok, char(','))),
      seq2(ref1(hiddenTok, char(',')).optional(), char(']')),
    ).map3((_, list, _) => list.elements),
    seq2(
      ref0(signedInteger)
          .skip(after: ref0(hidden))
          .plusSeparated(ref1(hiddenTok, char(','))),
      ref1(hiddenTok, char(',')).optional(),
    ).map2((list, _) => list.elements),
  ].toChoiceParser();

  /// `.cast<T>()` and `.castList<T>()`.
  Parser<GrammarExpr Function(GrammarExpr)> castActionOp() =>
      seq3(
        [
          string('castList'),
          string('cast'),
        ].toChoiceParser().skip(after: ref0(identBoundary)),
        ref1(hiddenTok, ref0(angleGroup)),
        seq2(ref1(hiddenTok, char('(')), char(')')),
      ).skip(after: ref0(hws)).map3((name, typeText, _) {
        final kind = name == 'castList' ? ActionKind.castList : ActionKind.cast;
        return (GrammarExpr e) => ActionExpr(e, kind, typeText);
      });

  /// Code argument inside an action: either `{ ... }` or a string literal.
  Parser<String> codeValue() =>
      [ref0(codeBlock), ref0(pegString)].toChoiceParser();

  /// `.map { ... }`, `.map({ ... })`, `.map({ ... }, arity: 2)`, or
  /// `.map(arity: 2) { ... }`.
  Parser<GrammarExpr Function(GrammarExpr)> mapActionOp() =>
      seq2(
        string('map').skip(after: ref0(identBoundary)).skip(after: ref0(hws)),
        [
          ref0(codeBlock).map((code) => (code, null as int?)),
          seq2(
            ref0(mapParenArgs),
            ref0(codeBlock).skip(before: ref0(hws)).optional(),
          ).map2((parsed, trailingBlock) {
            final (parenCode, arity) = parsed;
            return (parenCode ?? trailingBlock ?? '', arity);
          }),
        ].toChoiceParser(),
      ).skip(after: ref0(hws)).map2((_, parsed) {
        final (code, arity) = parsed;
        return (GrammarExpr e) =>
            ActionExpr(e, ActionKind.map, code, arity: arity);
      });

  Parser<(String?, int?)> mapParenArgs() =>
      seq3(
        ref1(hiddenTok, char('(')),
        ref0(mapArg).plusSeparated(ref1(hiddenTok, char(','))),
        seq2(ref1(hiddenTok, char(',')).optional(), char(')')),
      ).map3((_, list, _) {
        String? code;
        int? arity;
        for (final (key, val) in list.elements) {
          if (key == 'arity' && val is int) {
            arity = val;
          } else if (val is String) {
            code = val;
          }
        }
        return (code, arity);
      });

  Parser<(String?, Object)> mapArg() => [
    seq3(
      string('arity')
          .skip(after: ref0(identBoundary))
          .skip(after: ref0(hidden)),
      ref1(hiddenTok, char(':')),
      ref1(hiddenTok, ref0(integer)),
    ).map3((_, _, n) => ('arity', n as Object)),
    ref1(hiddenTok, ref0(codeValue)).map((code) => (null, code as Object)),
  ].toChoiceParser();

  /// `.where { ... }`, `.where({ ... })`, `.where({ ... }, message: '...')`, or
  /// `.where(message: '...') { ... }`.
  Parser<GrammarExpr Function(GrammarExpr)> whereActionOp() =>
      seq2(
        string('where').skip(after: ref0(identBoundary)).skip(after: ref0(hws)),
        [
          ref0(codeBlock).map((code) => (code, null as String?)),
          seq2(
            ref0(whereParenArgs),
            ref0(codeBlock).skip(before: ref0(hws)).optional(),
          ).map2((parsed, trailingBlock) {
            final (parenCode, message) = parsed;
            return (parenCode ?? trailingBlock ?? '', message);
          }),
        ].toChoiceParser(),
      ).skip(after: ref0(hws)).map2((_, parsed) {
        final (code, message) = parsed;
        return (GrammarExpr e) =>
            ActionExpr(e, ActionKind.where, code, message: message);
      });

  Parser<(String?, String?)> whereParenArgs() =>
      seq3(
        ref1(hiddenTok, char('(')),
        ref0(whereArg).plusSeparated(ref1(hiddenTok, char(','))),
        seq2(ref1(hiddenTok, char(',')).optional(), char(')')),
      ).map3((_, list, _) {
        String? code;
        String? message;
        for (final (key, val) in list.elements) {
          if (key == 'message') {
            message = val;
          } else {
            code = val;
          }
        }
        return (code, message);
      });

  Parser<(String?, String)> whereArg() => [
    seq3(
      string('message')
          .skip(after: ref0(identBoundary))
          .skip(after: ref0(hidden)),
      hiddenTok(char(':')),
      hiddenTok(ref0(pegString)),
    ).map3((_, _, msg) => ('message', msg)),
    hiddenTok(ref0(codeValue)).map((code) => (null, code)),
  ].toChoiceParser();

  /// `.constant { ... }` / `.constant({ ... })` and
  /// `.callCC { ... }` / `.callCC({ ... })`.
  Parser<GrammarExpr Function(GrammarExpr)> blockActionOp() =>
      seq2(
        [string('constant'), string('callCC')]
            .toChoiceParser()
            .skip(after: ref0(identBoundary))
            .skip(after: ref0(hws)),
        [
          ref0(codeBlock),
          seq3(
            ref1(hiddenTok, char('(')),
            ref1(hiddenTok, ref0(codeValue)),
            seq2(ref1(hiddenTok, char(',')).optional(), char(')')),
          ).map3((_, code, _) => code),
        ].toChoiceParser(),
      ).skip(after: ref0(hws)).map2((name, code) {
        final kind = name == 'constant'
            ? ActionKind.constant
            : ActionKind.callCC;
        return (GrammarExpr e) => ActionExpr(e, kind, code);
      });

  /// `.starString(...)`, `.plusString(...)`, `.timesString(n, ...)`,
  /// `.repeatString(min, max, ...)`.
  Parser<GrammarExpr Function(GrammarExpr)> stringRepeatOp() => [
    seq2(
      [
        string('starString'),
        string('plusString'),
      ].toChoiceParser().skip(after: ref0(identBoundary)),
      ref0(optionalMessageArgs),
    ).skip(after: ref0(hws)).map2((name, message) {
      final min = name == 'plusString' ? 1 : 0;
      return (GrammarExpr e) =>
          RepeatExpr(e, min, null, asString: true, message: message);
    }),
    seq2(
      string('timesString').skip(after: ref0(identBoundary)),
      ref0(timesStringArgs),
    ).skip(after: ref0(hws)).map2((_, parsed) {
      final (count, message) = parsed;
      return (GrammarExpr e) =>
          RepeatExpr(e, count, count, asString: true, message: message);
    }),
    seq2(
      string('repeatString').skip(after: ref0(identBoundary)),
      ref0(repeatStringArgs),
    ).skip(after: ref0(hws)).map2((_, parsed) {
      final (min, max, message) = parsed;
      return (GrammarExpr e) =>
          RepeatExpr(e, min, max, asString: true, message: message);
    }),
  ].toChoiceParser();

  Parser<String?> optionalMessageArgs() => seq3(
    hiddenTok(char('(')),
    seq2(
      seq2(
        string('message')
            .skip(after: ref0(identBoundary))
            .skip(after: ref0(hidden)),
        hiddenTok(char(':')),
      ).optional(),
      hiddenTok(ref0(pegString)),
    ).map2((_, msg) => msg).optional(),
    seq2(hiddenTok(char(',')).optional(), char(')')),
  ).map3((_, msg, _) => msg);

  Parser<(int, String?)> timesStringArgs() => seq3(
    hiddenTok(char('(')),
    seq2(
      hiddenTok(ref0(integer)),
      seq2(
        hiddenTok(char(',')),
        seq2(
          seq2(
            string('message')
                .skip(after: ref0(identBoundary))
                .skip(after: ref0(hidden)),
            hiddenTok(char(':')),
          ).optional(),
          hiddenTok(ref0(pegString)),
        ).map2((_, msg) => msg),
      ).map2((_, msg) => msg).optional(),
    ),
    seq2(hiddenTok(char(',')).optional(), char(')')),
  ).map3((_, pair, _) => pair);

  Parser<(int, int?, String?)> repeatStringArgs() => seq3(
    hiddenTok(char('(')),
    seq3(
      hiddenTok(ref0(integer)),
      seq2(
        hiddenTok(char(',')),
        [
          string('unbounded')
              .skip(after: ref0(identBoundary))
              .skip(after: ref0(hidden))
              .map((_) => null as int?),
          hiddenTok(ref0(integer)).map((n) => n as int?),
        ].toChoiceParser(),
      ).map2((_, max) => max).optional(),
      seq2(
        hiddenTok(char(',')),
        seq2(
          seq2(
            string('message')
                .skip(after: ref0(identBoundary))
                .skip(after: ref0(hidden)),
            hiddenTok(char(':')),
          ).optional(),
          hiddenTok(ref0(pegString)),
        ).map2((_, msg) => msg),
      ).map2((_, msg) => msg).optional(),
    ),
    seq2(hiddenTok(char(',')).optional(), char(')')),
  ).map3((_, triple, _) => triple);

  /// Structural modifiers: `.trim(...)`, `.flatten(...)`, `.token()`,
  /// `.end(...)`, `.skip(...)`, `.label(...)`, `.lazy(...)`, `.greedy(...)`.
  Parser<GrammarExpr Function(GrammarExpr)> modifierOp() =>
      seq2(
        ref0(modifierName),
        ref0(modifierParenArgs),
      ).skip(after: ref0(hws)).map2((name, args) {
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
          _ => throw FormatException('Unknown modifier .$name()'),
        };
      });

  Parser<List<(String?, GrammarExpr)>> modifierParenArgs() => seq3(
    ref1(hiddenTok, char('(')),
    ref0(modifierArg)
        .plusSeparated(ref1(hiddenTok, char(',')))
        .map((list) => list.elements)
        .optional(),
    seq2(ref1(hiddenTok, char(',')).optional(), char(')')),
  ).map3((_, args, _) => args ?? const <(String?, GrammarExpr)>[]);

  Parser<(String?, GrammarExpr)> modifierArg() => seq2(
    seq2(
      hiddenTok(ref0(identifier)),
      hiddenTok(char(':')),
    ).map2((name, _) => name).optional(),
    ref0(choice).skip(after: ref0(hidden)),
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
  ].toChoiceParser().skip(after: ref0(identBoundary));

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
    after: seq2(ref0(hidden), char(')')).skip(after: ref0(hws)),
  );

  Parser<GrammarExpr> stringLiteral() =>
      seq2(ref0(pegString), char('i').optional())
          .skip(after: ref0(hws))
          .map2(
            (value, flag) => StringLiteralExpr(value, ignoreCase: flag != null),
          );

  Parser<String> pegString() =>
      [ref0(singleQuoted), ref0(doubleQuoted)].toChoiceParser();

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
    seq3(
      string(r'\u{'),
      pattern('0-9A-Fa-f')
          .repeatString(1, 6, message: '1-6 hex digits expected'),
      char('}'),
    ).map3((_, hex, _) => String.fromCharCode(int.parse(hex, radix: 16))),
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

  Parser<GrammarExpr> charClass() => hwsTok(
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
      hiddenTok,
      ref0(pegString),
    ).skip(before: ref1(hiddenTok, char('(')), after: ref1(hwsTok, char(')'))),
  ).map2((_, message) => FailureExpr(message));

  Parser<GrammarExpr> builtinTerminal() =>
      ref1(
            hwsTok,
            [for (final name in _builtins.keys) string(name)]
                .toChoiceParser()
                .skip(after: ref0(identBoundary)),
          )
          .skip(before: ref0(ruleHeaderLookahead).not())
          .map((name) => BuiltinCharExpr(_builtins[name] ?? BuiltinChar.any));

  Parser<GrammarExpr> ruleCall() =>
      seq2(ref0(identifier), ref0(argList).optional())
          .skip(before: ref0(ruleHeaderLookahead).not(), after: ref0(hws))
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

sealed class _FileDecl {
  const new();
}

final class _GrammarHeaderDecl extends _FileDecl {
  const new({this.name, this.lang});
  final String? name;
  final String? lang;
}

final class _CodeSectionDecl extends _FileDecl {
  const new(this.kind, this.code);
  final String kind;
  final String code;
}

String _extractCodeBlockContent(String raw) {
  final inner = raw.substring(1, raw.length - 1);
  if (!inner.contains('\n')) {
    return inner.trim();
  }
  var body = inner;
  if (body.startsWith('\r\n')) {
    body = body.substring(2);
  } else if (body.startsWith('\n')) {
    body = body.substring(1);
  }
  final lines = body.split('\n');
  // Strip trailing blank/indent-only closing line before `}`.
  if (lines.isNotEmpty && lines.last.trim().isEmpty) {
    lines.removeLast();
  }
  // Compute minimum leading space/tab indentation across non-empty lines.
  int? minIndent;
  for (final rawLine in lines) {
    final line = rawLine.endsWith('\r')
        ? rawLine.substring(0, rawLine.length - 1)
        : rawLine;
    if (line.trim().isEmpty) continue;
    var indent = 0;
    while (indent < line.length &&
        (line.codeUnitAt(indent) == 0x20 || line.codeUnitAt(indent) == 0x09)) {
      indent++;
    }
    if (minIndent == null || indent < minIndent) {
      minIndent = indent;
    }
  }
  final strip = minIndent ?? 0;
  return [
    for (final rawLine in lines)
      () {
        final line = rawLine.endsWith('\r')
            ? rawLine.substring(0, rawLine.length - 1)
            : rawLine;
        if (line.trim().isEmpty) return '';
        return line.length >= strip ? line.substring(strip) : line;
      }(),
  ].join('\n');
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

bool _isBuiltinWrapperExpr(GrammarExpr expr, String builtinName) =>
    switch (expr) {
      BuiltinCharExpr(:final kind) => kind.name == builtinName,
      ModifierExpr(:final child) ||
      CommentExpr(:final child) ||
      ActionExpr(:final child) ||
      OptionalExpr(:final child) ||
      RepeatExpr(:final child) ||
      LookaheadExpr(:final child) => _isBuiltinWrapperExpr(child, builtinName),
      _ => false,
    };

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
  // Avoid turning a delegating or wrapped built-in rule such as
  // `newline = newline` or `digit = digit.trim()` into direct left recursion.
  final keepOwnBuiltin =
      rule.parameters.isEmpty &&
      _builtins.containsKey(rule.name) &&
      _isBuiltinWrapperExpr(rule.expression, rule.name);
  if (keepOwnBuiltin && shadowed.length == 1) {
    return rule;
  }
  return rule.copyWith(
    expression: transformExpr(
      rule.expression,
      (node) => switch (node) {
        BuiltinCharExpr(:final kind)
            when shadowed.contains(kind.name) &&
                !(keepOwnBuiltin && kind.name == rule.name) =>
          RefExpr(kind.name),
        _ => node,
      },
    ),
  );
}
