import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart' show optimize;

import 'escaping.dart';
import 'model.dart';

/// Imports an ANTLR4 (`.g4`) grammar subset into a [GrammarModel].
///
/// Supports `grammar`/`lexer grammar`/`parser grammar` headers, parser rules,
/// lexer rules (including `fragment`), alternations (`|`), sequences,
/// quantifiers (`*`, `+`, `?`, `*?`, `+?`, `??`), character sets (`[...]`),
/// character ranges (`'a'..'z'`), negation (`~`), wildcard (`.`), `EOF`,
/// labeled alternatives (`#Label`), element labels (`a=expr`, `a+=expr`),
/// lexer commands (`-> skip`, `-> channel(...)`), and skips target-language
/// actions (`{...}`) and grammar directives (`options`, `tokens`, `@members`).
///
/// ANTLR4-style direct left recursion (such as `expr : expr '+' expr | INT;`)
/// is preserved verbatim so it surfaces immediately in the Cycles and Linter
/// views.
GrammarModel importAntlrGrammar(String source, {String name = 'AntlrGrammar'}) {
  final result = _antlrParser.parse(source);
  if (result is Failure) {
    return GrammarModel(
      name: name,
      rules: const [],
      diagnostics: [
        GrammarDiagnostic(
          DiagnosticSeverity.error,
          'ANTLR4 parse error at ${result.toPositionString()}: '
          '${result.message}',
        ),
      ],
    );
  }
  final model = result.value;
  return model.name == 'AntlrGrammar' && name != 'AntlrGrammar'
      ? model.copyWith(name: name)
      : model;
}

final Parser<GrammarModel> _antlrParser = optimize(
  AntlrGrammarDefinition().build(),
);

final class _ParsedAntlrFile {
  const new({this.grammarName, required this.items});
  final String? grammarName;
  final List<_AntlrItem> items;
}

sealed class _AntlrItem {
  const new();
}

final class _AntlrRuleItem extends _AntlrItem {
  const new({
    required this.name,
    required this.expression,
    required this.isFragment,
    this.lexerCommand,
  });

  final String name;
  final GrammarExpr expression;
  final bool isFragment;
  final String? lexerCommand;
}

final class _AntlrSkippedDirective extends _AntlrItem {
  const new(this.kind);
  final String kind;
}

/// PetitParser grammar definition for an ANTLR4 (`.g4`) subset.
class AntlrGrammarDefinition extends GrammarDefinition<GrammarModel> {
  @override
  Parser<GrammarModel> start() =>
      seq4(
        ref0(hidden),
        ref0(grammarHeader).optional(),
        ref0(_topLevelItem).star(),
        ref0(hidden),
      ).end().map4(
        (_, header, items, _) => _buildAntlrModel(
          _ParsedAntlrFile(grammarName: header, items: items),
          fallbackName: 'AntlrGrammar',
        ),
      );

  Parser<void> lineComment() =>
      seq2(string('//'), pattern('^\r\n').starString());

  Parser<void> blockComment() =>
      seq3(string('/*'), any().starLazy(string('*/')), string('*/'));

  Parser<void> hidden() => [
    whitespace(),
    ref0(lineComment),
    ref0(blockComment),
  ].toChoiceParser().star();

  Parser<T> tok<T>(Parser<T> p) => p.skip(after: ref0(hidden));

  Parser<String> kw(String word) =>
      string(word).skip(after: wordChar().not()).skip(after: ref0(hidden));

  Parser<String> wordChar() => [word(), char(r'$')].toChoiceParser();

  Parser<String> grammarHeader() => seq4(
    [ref1(kw, 'lexer'), ref1(kw, 'parser')].toChoiceParser().optional(),
    ref1(kw, 'grammar'),
    tok(ref0(identifier)),
    tok(char(';')),
  ).map4((_, _, name, _) => name);

  Parser<_AntlrItem> _topLevelItem() => [
    ref0(_optionsBlock),
    ref0(_tokensOrChannelsBlock),
    ref0(_importDirective),
    ref0(_namedAction),
    ref0(_modeDeclaration),
    ref0(_ruleSpec),
  ].toChoiceParser();

  Parser<_AntlrItem> _optionsBlock() => seq2(
    ref1(kw, 'options'),
    ref0(balancedBraces),
  ).map2((_, _) => const _AntlrSkippedDirective('options'));

  Parser<_AntlrItem> _tokensOrChannelsBlock() => seq2(
    [ref1(kw, 'tokens'), ref1(kw, 'channels')].toChoiceParser(),
    ref0(balancedBraces),
  ).map2((kind, _) => _AntlrSkippedDirective(kind));

  Parser<_AntlrItem> _importDirective() => seq3(
    ref1(kw, 'import'),
    pattern('^;').starString(),
    ref1(tok, char(';')),
  ).map3((_, _, _) => const _AntlrSkippedDirective('import'));

  Parser<_AntlrItem> _namedAction() => seq4(
    char('@'),
    seq2(ref0(identifier), string('::')).optional(),
    tok(ref0(identifier)),
    ref0(balancedBraces),
  ).map4((_, _, name, _) => _AntlrSkippedDirective('@$name'));

  Parser<_AntlrItem> _modeDeclaration() => seq3(
    ref1(kw, 'mode'),
    tok(ref0(identifier)),
    tok(char(';')),
  ).map3((_, name, _) => _AntlrSkippedDirective('mode $name'));

  /// Parser or lexer rule:
  /// `fragment? name rulePrequel* ':' altList ';'`.
  Parser<_AntlrItem> _ruleSpec() =>
      seq6(
        ref1(kw, 'fragment').optional(),
        tok(ref0(identifier)),
        ref0(rulePrequel).star(),
        tok(char(':')),
        ref0(altList),
        tok(char(';')),
      ).map6((frag, name, _, _, body, _) {
        final (expr, lexerCmd) = body;
        return _AntlrRuleItem(
          name: name,
          expression: expr,
          isFragment: frag != null,
          lexerCommand: lexerCmd,
        );
      });

  Parser<void> rulePrequel() => [
    ref0(balancedBrackets),
    seq2(ref1(kw, 'returns'), ref0(balancedBrackets)),
    seq2(ref1(kw, 'locals'), ref0(balancedBrackets)),
    seq2(
      ref1(kw, 'throws'),
      ref1(tok, ref0(identifier)).plusSeparated(ref1(tok, char(','))),
    ),
    seq2(ref1(kw, 'options'), ref0(balancedBraces)),
    ref0(_namedAction),
  ].toChoiceParser();

  /// Alternation of labeled or lexer-commanded alternatives.
  Parser<(GrammarExpr, String?)> altList() =>
      ref0(labeledAlt).plusSeparated(ref1(tok, char('|'))).map((sep) {
        final exprs = <GrammarExpr>[];
        String? lexerCmd;
        for (final (expr, cmd) in sep.elements) {
          exprs.add(expr);
          lexerCmd ??= cmd;
        }
        final combined = exprs.length == 1 ? exprs.first : ChoiceExpr(exprs);
        return (combined, lexerCmd);
      });

  Parser<(GrammarExpr, String?)> labeledAlt() =>
      seq3(
        ref0(element).star(),
        ref0(lexerCommand).optional(),
        seq2(ref1(tok, char('#')), ref1(tok, ref0(identifier))).optional(),
      ).map3((elements, cmd, _) {
        final filtered = _attachLazyLimits([for (final e in elements) ?e]);
        final expr = switch (filtered.length) {
          0 => const BuiltinCharExpr(BuiltinChar.epsilon),
          1 => filtered.first,
          _ => SequenceExpr(filtered),
        };
        return (expr, cmd);
      });

  Parser<String> lexerCommand() => seq2(
    ref1(tok, string('->')),
    ref0(lexerCommandItem).plusSeparated(ref1(tok, char(','))).flatten(),
  ).map2((_, cmd) => cmd.trim());

  Parser<void> lexerCommandItem() => seq2(
    ref1(tok, ref0(identifier)),
    seq3(
      ref1(tok, char('(')),
      pattern('^()').starString(),
      ref1(tok, char(')')),
    ).optional(),
  );

  /// Sequence element: action block, element options (`<assoc=right>`), or
  /// labeled/quantified atom.
  Parser<GrammarExpr?> element() => [
    seq2(
      ref0(balancedBraces),
      ref1(tok, char('?')).optional(),
    ).map((_) => null),
    ref0(elementOptions).map((_) => null),
    seq3(
      ref0(elementLabel).optional(),
      ref0(atom),
      ref0(ebnfSuffix).optional(),
    ).map3((_, expr, suffix) => suffix == null ? expr : suffix(expr)),
  ].toChoiceParser();

  Parser<void> elementOptions() => seq3(
    ref1(tok, char('<')),
    pattern('^>').starString(),
    ref1(tok, char('>')),
  );

  Parser<void> elementLabel() => seq2(
    ref1(tok, ref0(identifier)),
    ref1(tok, [string('+='), char('=')].toChoiceParser()),
  );

  Parser<GrammarExpr Function(GrammarExpr)> ebnfSuffix() => [
    seq2(char('*'), char('?').optional())
        .skip(after: ref0(hidden))
        .map2(
          (_, nonGreedy) =>
              (GrammarExpr e) => RepeatExpr(
                e,
                0,
                null,
                mode: nonGreedy != null
                    ? RepeatMode.lazy
                    : RepeatMode.possessive,
              ),
        ),
    seq2(char('+'), char('?').optional())
        .skip(after: ref0(hidden))
        .map2(
          (_, nonGreedy) =>
              (GrammarExpr e) => RepeatExpr(
                e,
                1,
                null,
                mode: nonGreedy != null
                    ? RepeatMode.lazy
                    : RepeatMode.possessive,
              ),
        ),
    seq2(char('?'), char('?').optional())
        .skip(after: ref0(hidden))
        .map(
          (_) =>
              (GrammarExpr e) => OptionalExpr(e),
        ),
  ].toChoiceParser();

  Parser<GrammarExpr> atom() => [
    ref0(notSet),
    ref0(charRange),
    ref0(grouped),
    ref0(lexerCharSet),
    ref0(stringLiteral),
    ref1(tok, char('.')).map((_) => const BuiltinCharExpr(BuiltinChar.any)),
    ref0(ruleRef),
  ].toChoiceParser();

  /// Negated set: `~'a'`, `~[a-z]`, or `~('a' | 'b')`.
  Parser<GrammarExpr> notSet() =>
      seq2(
        ref1(tok, char('~')),
        [
          ref0(lexerCharSet),
          ref0(charRange),
          ref0(stringLiteral),
          ref0(grouped),
          ref0(ruleRef),
        ].toChoiceParser(),
      ).map2((_, inner) {
        if (inner is StringLiteralExpr && inner.value.length == 1) {
          return CharClassExpr('^${escapeCharClassString(inner.value)}');
        }
        if (inner is CharClassExpr && !inner.pattern.startsWith('^')) {
          return CharClassExpr('^${inner.pattern}');
        }
        return SequenceExpr([
          LookaheadExpr(inner, positive: false),
          const BuiltinCharExpr(BuiltinChar.any),
        ]);
      });

  /// Character range: `'a'..'z'`.
  Parser<GrammarExpr> charRange() =>
      seq3(
        ref1(tok, ref0(rawStringLiteral)),
        ref1(tok, string('..')),
        ref1(tok, ref0(rawStringLiteral)),
      ).map3((start, _, end) {
        if (start.length == 1 && end.length == 1) {
          return CharClassExpr(
            '${escapeCharClassString(start)}-${escapeCharClassString(end)}',
          );
        }
        return StringLiteralExpr(start);
      });

  /// Parenthesized subrule: `( alt1 | alt2 )`.
  Parser<GrammarExpr> grouped() =>
      ref0(altList)
          .skip(before: ref1(tok, char('(')), after: ref1(tok, char(')')))
          .map((pair) => pair.$1);

  /// Lexer character set: `[a-zA-Z_]` (supports `\n`, `\r`, `\t`, `\uXXXX`).
  ///
  /// In ANTLR4, `^` inside `[...]` is a literal character (negation uses
  /// `~[...]`), so a leading `^` is escaped to `\^` for PEG/PetitParser.
  Parser<GrammarExpr> lexerCharSet() => tok(
    ref0(charSetItem)
        .plusString(message: 'character set expected')
        .skip(before: char('['), after: char(']')),
  ).map((raw) => CharClassExpr(raw.startsWith('^') ? '\\$raw' : raw));

  Parser<String> charSetItem() =>
      [seq2(char(r'\'), any()).flatten(), noneOf(']')].toChoiceParser();

  Parser<GrammarExpr> stringLiteral() =>
      tok(ref0(rawStringLiteral)).map(StringLiteralExpr.new);

  Parser<String> rawStringLiteral() =>
      ref0(stringChar)
          .star()
          .map((c) => c.join())
          .skip(before: char("'"), after: char("'"));

  Parser<String> stringChar() => [
    seq3(string(r'\u{'), pattern('0-9A-Fa-f').plusString(), char('}')).map3((
      _,
      hex,
      _,
    ) {
      final code = int.tryParse(hex, radix: 16);
      if (code == null || code < 0 || code > 0x10FFFF) {
        return '\\u{$hex}';
      }
      return String.fromCharCode(code);
    }),
    seq2(
      string(r'\u'),
      pattern('0-9A-Fa-f').timesString(4),
    ).map2((_, hex) => String.fromCharCode(int.parse(hex, radix: 16))),
    seq2(char(r'\'), any()).map2(
      (_, ch) => switch (ch) {
        'n' => '\n',
        'r' => '\r',
        't' => '\t',
        'b' => '\b',
        'f' => '\f',
        _ => ch,
      },
    ),
    noneOf(r"'\"),
  ].toChoiceParser();

  /// Rule or token reference (parser rule calls may attach `[args]` with no
  /// intervening whitespace, so lexer rules like `LETTER [a-z]*` never swallow
  /// the following character set).
  Parser<GrammarExpr> ruleRef() => [
    seq2(
      ref0(lowerIdentifier),
      ref0(balancedBrackets).optional(),
    ).skip(after: ref0(hidden)).map2((name, _) => RefExpr(name)),
    tok(ref0(upperIdentifier)).map(
      (name) => name == 'EOF'
          ? const BuiltinCharExpr(BuiltinChar.eof)
          : RefExpr(name),
    ),
  ].toChoiceParser();

  Parser<String> lowerIdentifier() => seq2(
    [lowercase(), char('_')].toChoiceParser(),
    word().starString(),
  ).flatten(message: 'ANTLR4 parser rule name expected');

  Parser<String> upperIdentifier() => seq2(
    uppercase(),
    word().starString(),
  ).flatten(message: 'ANTLR4 token name expected');

  Parser<String> identifier() => seq2(
    [letter(), char('_')].toChoiceParser(),
    word().starString(),
  ).flatten(message: 'ANTLR4 identifier expected');

  /// Balanced `{ ... }` block (for options, tokens, actions, predicates).
  Parser<void> balancedBraces() => seq3(
    char('{'),
    [
      ref0(balancedBraces),
      ref0(lineComment),
      ref0(blockComment),
      ref0(rawStringLiteral),
      seq3(
        char('"'),
        [seq2(char(r'\'), any()), noneOf(r'"\')].toChoiceParser().star(),
        char('"'),
      ),
      noneOf('{}'),
    ].toChoiceParser().star(),
    char('}'),
  ).skip(after: ref0(hidden));

  /// Balanced `[ ... ]` block (for rule arguments / returns / locals).
  Parser<void> balancedBrackets() => seq3(
    char('['),
    [
      ref0(balancedBrackets),
      ref0(rawStringLiteral),
      seq3(
        char('"'),
        [seq2(char(r'\'), any()), noneOf(r'"\')].toChoiceParser().star(),
        char('"'),
      ),
      seq2(char(r'\'), any()),
      noneOf('[]'),
    ].toChoiceParser().star(),
    char(']'),
  ).skip(after: ref0(hidden));
}

/// Attaches the immediately following sequence element as the `limit` of any
/// ANTLR4 non-greedy repeater (`.*?`, `.+?`) so patterns such as `'//' .*? '\n'`
/// and `'/*' .*? '*/'` stop at their delimiter rather than EOF.
List<GrammarExpr> _attachLazyLimits(List<GrammarExpr> items) {
  if (items.length < 2) return items;
  final result = List<GrammarExpr>.of(items);
  for (var i = 0; i < result.length - 1; i++) {
    final item = result[i];
    if (item is RepeatExpr &&
        item.mode != RepeatMode.possessive &&
        item.limit == null) {
      result[i] = RepeatExpr(
        item.child,
        item.min,
        item.max,
        mode: item.mode,
        limit: result[i + 1],
      );
    }
  }
  return result;
}

GrammarModel _buildAntlrModel(
  _ParsedAntlrFile parsed, {
  required String fallbackName,
}) {
  final diagnostics = <GrammarDiagnostic>[];
  final rules = <GrammarRule>[];
  String? firstNonFragment;
  final skippedDirectives = <String>[];
  final skippedLexerCommands = <String>[];

  for (final item in parsed.items) {
    switch (item) {
      case _AntlrSkippedDirective(:final kind):
        if (!skippedDirectives.contains(kind)) {
          skippedDirectives.add(kind);
        }
      case _AntlrRuleItem(
        :final name,
        :final expression,
        :final isFragment,
        :final lexerCommand,
      ):
        if (lexerCommand != null) {
          skippedLexerCommands.add('$name -> $lexerCommand');
        }
        if (!isFragment) {
          firstNonFragment ??= name;
        }
        rules.add(GrammarRule(name: name, expression: expression));
    }
  }

  if (skippedDirectives.isNotEmpty) {
    diagnostics.add(
      GrammarDiagnostic(
        DiagnosticSeverity.info,
        'Skipped ANTLR4 directive(s): ${skippedDirectives.join(', ')}.',
      ),
    );
  }
  if (skippedLexerCommands.isNotEmpty) {
    diagnostics.add(
      GrammarDiagnostic(
        DiagnosticSeverity.info,
        'Stripped ANTLR4 lexer command(s): ${skippedLexerCommands.join(', ')}.',
      ),
    );
  }
  if (rules.isEmpty) {
    diagnostics.add(
      const GrammarDiagnostic(
        DiagnosticSeverity.error,
        'No ANTLR4 rules found in input.',
      ),
    );
  }

  return GrammarModel(
    name: parsed.grammarName ?? fallbackName,
    rules: rules,
    startRule: firstNonFragment ?? rules.firstOrNull?.name,
    diagnostics: diagnostics,
  );
}
