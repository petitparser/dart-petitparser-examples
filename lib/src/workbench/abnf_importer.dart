import 'package:petitparser/petitparser.dart';

import 'model.dart';

/// Imports an RFC 5234 (and RFC 7405) ABNF grammar into a [GrammarModel].
///
/// Supports rule definitions (`=`), incremental alternatives (`=/`), folded
/// continuation lines, `;` comments, repetitions (`*`, `1*`, `n*m`, `n`),
/// optional groups (`[...]`), groups (`(...)`), case-insensitive strings
/// (`"..."`, `%i"..."`), RFC 7405 case-sensitive strings (`%s"..."`), numeric
/// terminals/concatenations/ranges (`%x`, `%d`, `%b`), prose values
/// (`<...>`), and automatic injection of referenced RFC 5234 Core Rules
/// (`ALPHA`, `DIGIT`, `HEXDIG`, `SP`, `CRLF`, `WSP`, etc.).
GrammarModel importAbnfGrammar(String source, {String name = 'AbnfGrammar'}) {
  final dedented = _dedentAbnf(source);
  final result = _abnfParser.parse(dedented);
  if (result is Failure) {
    return GrammarModel(
      name: name,
      rules: const [],
      diagnostics: [
        ImportDiagnostic(
          DiagnosticSeverity.error,
          'ABNF parse error at ${result.toPositionString()}: ${result.message}',
        ),
      ],
    );
  }
  return result.value.copyWith(name: name);
}

/// Strips uniform leading horizontal whitespace shared by all non-blank lines
/// (such as the 3-space margin used in IETF RFC plain-text documents) while
/// preserving relative indentation for folded continuation lines.
String _dedentAbnf(String source) {
  final lines = source.split('\n');
  int? minIndent;
  for (final line in lines) {
    final stripped = line.endsWith('\r')
        ? line.substring(0, line.length - 1)
        : line;
    if (stripped.trim().isEmpty) continue;
    var indent = 0;
    while (indent < stripped.length &&
        (stripped.codeUnitAt(indent) == 0x20 ||
            stripped.codeUnitAt(indent) == 0x09)) {
      indent++;
    }
    if (minIndent == null || indent < minIndent) {
      minIndent = indent;
    }
    if (minIndent == 0) return source;
  }
  if (minIndent == null || minIndent == 0) return source;
  return [
    for (final line in lines)
      if (line.length >= minIndent) line.substring(minIndent) else line,
  ].join('\n');
}

final Parser<GrammarModel> _abnfParser = AbnfGrammarDefinition().build();

final class _RawAbnfRule {
  const new({
    required this.name,
    required this.incremental,
    required this.expression,
  });

  final String name;
  final bool incremental;
  final GrammarExpr expression;
}

/// Sentinel expression for ABNF `<prose-val>` before diagnostic emission.
final class _ProsePlaceholder {
  static const prefix = '__abnf_prose__:';
}

/// PetitParser grammar definition for RFC 5234 / RFC 7405 ABNF.
class AbnfGrammarDefinition extends GrammarDefinition<GrammarModel> {
  @override
  Parser<GrammarModel> start() => seq3(
    ref0(blankOrCommentLine).star(),
    ref0(_rule).star(),
    ref0(blankOrCommentLine).star(),
  ).end().map3((_, rules, _) => _buildAbnfModel(rules, name: 'AbnfGrammar'));

  /// Horizontal whitespace (space or tab).
  Parser<void> wsp() => anyOf(' \t');

  /// Line terminator (`\r\n`, `\n`, or `\r`).
  Parser<void> crlf() =>
      [string('\r\n'), char('\n'), char('\r')].toChoiceParser();

  /// Comment starting with `;` through end of line (excluding newline).
  Parser<void> comment() => seq2(char(';'), pattern('^\r\n').starString());

  /// Optional comment followed by a line ending.
  Parser<void> cNl() => seq2(
    ref0(wsp).star(),
    [seq2(ref0(comment), ref0(crlf)), ref0(crlf)].toChoiceParser(),
  );

  /// Blank or comment-only line.
  Parser<void> blankOrCommentLine() => seq2(
    ref0(wsp).star(),
    [
      seq2(ref0(comment), [ref0(crlf), endOfInput()].toChoiceParser()),
      ref0(crlf),
    ].toChoiceParser(),
  );

  /// Comment-or-whitespace allowed inside a rule (including folded
  /// continuation lines indented by horizontal whitespace).
  Parser<void> cWsp() =>
      [ref0(wsp), seq2(ref0(cNl), ref0(wsp).plus())].toChoiceParser();

  Parser<void> optCwsp() => ref0(cWsp).star();

  /// A single ABNF rule: `rulename *c-wsp ("=/" / "=") *c-wsp elements`.
  Parser<_RawAbnfRule> _rule() =>
      seq5(
            ref0(ruleName),
            ref0(optCwsp),
            [string('=/'), char('=')].toChoiceParser(),
            ref0(optCwsp),
            ref0(alternation),
          )
          .skip(after: ref0(ruleEnd))
          .map5(
            (name, _, op, _, expr) => _RawAbnfRule(
              name: name,
              incremental: op == '=/',
              expression: expr,
            ),
          );

  /// Terminates a rule (trailing spaces/comments + newline or EOF + blank lines).
  Parser<void> ruleEnd() => seq3(
    ref0(wsp).star(),
    ref0(comment).optional(),
    [
      seq2(ref0(crlf), ref0(blankOrCommentLine).star()),
      endOfInput(),
    ].toChoiceParser(),
  );

  /// Lookahead recognizing the start of a new rule definition so multi-line
  /// expressions stop cleanly at unindented rules.
  Parser<void> newRuleLookahead() => seq3(
    ref0(ruleName),
    ref0(optCwsp),
    [string('=/'), char('=')].toChoiceParser(),
  );

  /// `alternation = concatenation *(*c-wsp "/" *c-wsp concatenation)`
  Parser<GrammarExpr> alternation() =>
      ref0(concatenation)
          .plusSeparated(seq3(ref0(optCwsp), char('/'), ref0(optCwsp)))
          .map(
            (list) => list.elements.length == 1
                ? list.elements.first
                : ChoiceExpr(list.elements),
          );

  /// `concatenation = repetition *(1*c-wsp repetition)`
  Parser<GrammarExpr> concatenation() => ref0(repetition)
      .plusSeparated(
        ref0(cWsp).plus().skip(after: ref0(newRuleLookahead).not()),
      )
      .map(
        (list) => list.elements.length == 1
            ? list.elements.first
            : SequenceExpr(list.elements),
      );

  /// `repetition = [repeat] element`
  Parser<GrammarExpr> repetition() =>
      seq2(ref0(repeat).optional(), ref0(element)).map2((bounds, elem) {
        if (bounds == null) return elem;
        final (min, max) = bounds;
        if (min == 0 && max == 1) return OptionalExpr(elem);
        if (min == 1 && max == 1) return elem;
        return RepeatExpr(elem, min, max);
      });

  /// `repeat = *DIGIT "*" *DIGIT / 1*DIGIT`
  Parser<(int, int?)> repeat() => [
    seq3(digit().starString(), char('*'), digit().starString()).map3((
      minStr,
      _,
      maxStr,
    ) {
      final min = minStr.isEmpty ? 0 : int.parse(minStr);
      final max = maxStr.isEmpty ? null : int.parse(maxStr);
      return (min, max);
    }),
    digit().plusString().map((s) {
      final n = int.parse(s);
      return (n, n);
    }),
  ].toChoiceParser();

  /// `element = rulename / group / option / char-val / num-val / prose-val`
  Parser<GrammarExpr> element() => [
    ref0(group),
    ref0(option),
    ref0(charVal),
    ref0(numVal),
    ref0(proseVal),
    ref0(ruleName).map(RefExpr.new),
  ].toChoiceParser();

  /// `group = "(" *c-wsp alternation *c-wsp ")"`
  Parser<GrammarExpr> group() => ref0(alternation).skip(
    before: seq2(char('('), ref0(optCwsp)),
    after: seq2(ref0(optCwsp), char(')')),
  );

  /// `option = "[" *c-wsp alternation *c-wsp "]"`
  Parser<GrammarExpr> option() => ref0(alternation)
      .skip(
        before: seq2(char('['), ref0(optCwsp)),
        after: seq2(ref0(optCwsp), char(']')),
      )
      .map(OptionalExpr.new);

  /// `char-val = ["%i" / "%s"] DQUOTE *(%x20-21 / %x23-7E) DQUOTE`
  Parser<GrammarExpr> charVal() =>
      seq2(
        [
          string('%s', ignoreCase: true).map((_) => false),
          string('%i', ignoreCase: true).map((_) => true),
        ].toChoiceParser().optional(),
        pattern('^"\r\n')
            .starString()
            .skip(before: char('"'), after: char('"')),
      ).map2((explicitIgnoreCase, text) {
        final hasLetters = RegExp('[A-Za-z]').hasMatch(text);
        final ignoreCase = (explicitIgnoreCase ?? true) && hasLetters;
        return StringLiteralExpr(text, ignoreCase: ignoreCase);
      });

  /// `num-val = "%" (bin-val / dec-val / hex-val)`
  Parser<GrammarExpr> numVal() =>
      [ref0(hexVal), ref0(decVal), ref0(binVal)].toChoiceParser();

  Parser<GrammarExpr> hexVal() =>
      _radixVal(prefix: 'x', digitParser: pattern('0-9A-Fa-f'), radix: 16);

  Parser<GrammarExpr> decVal() =>
      _radixVal(prefix: 'd', digitParser: digit(), radix: 10);

  Parser<GrammarExpr> binVal() =>
      _radixVal(prefix: 'b', digitParser: pattern('01'), radix: 2);

  Parser<GrammarExpr> _radixVal({
    required String prefix,
    required Parser<String> digitParser,
    required int radix,
  }) {
    final number = digitParser.plusString().map(
      (s) => int.parse(s, radix: radix),
    );
    return seq3(
      string('%$prefix', ignoreCase: true),
      number,
      [
        seq2(char('-'), number).map2((_, end) => _NumTailRange(end)),
        seq2(
          char('.'),
          number,
        ).map2((_, next) => next).plus().map(_NumTailConcat.new),
      ].toChoiceParser().optional(),
    ).map3((_, first, tail) {
      if (tail is _NumTailRange) {
        return _buildAbnfRangeExpr(first, tail.end);
      }
      if (tail is _NumTailConcat) {
        return StringLiteralExpr(String.fromCharCodes([first, ...tail.codes]));
      }
      return StringLiteralExpr(String.fromCharCode(first));
    });
  }

  /// `prose-val = "<" *(%x20-3D / %x3F-7E) ">"`
  Parser<GrammarExpr> proseVal() =>
      pattern('^>\r\n')
          .starString()
          .skip(before: char('<'), after: char('>'))
          .map((text) => RefExpr('${_ProsePlaceholder.prefix}$text'));

  /// `rulename = ALPHA *(ALPHA / DIGIT / "-")`
  Parser<String> ruleName() => seq2(
    letter(),
    [letter(), digit(), char('-')].toChoiceParser().starString(),
  ).flatten(message: 'ABNF rule name expected');
}

sealed class _NumTail {
  const new();
}

final class _NumTailRange extends _NumTail {
  const new(this.end);
  final int end;
}

final class _NumTailConcat extends _NumTail {
  const new(this.codes);
  final List<int> codes;
}

GrammarModel _buildAbnfModel(
  List<_RawAbnfRule> rawRules, {
  required String name,
}) {
  final diagnostics = <ImportDiagnostic>[];
  if (rawRules.isEmpty) {
    return GrammarModel(
      name: name,
      rules: const [],
      diagnostics: const [
        ImportDiagnostic(
          DiagnosticSeverity.error,
          'No ABNF rules found in input.',
        ),
      ],
    );
  }

  // ABNF rule names are case-insensitive; preserve the casing of the first
  // definition for each rule and merge `=/` incremental alternatives.
  final canonicalNames = <String, String>{};
  final ruleBodies = <String, GrammarExpr>{};
  final ruleOrder = <String>[];

  for (final raw in rawRules) {
    final lower = raw.name.toLowerCase();
    final canonical = canonicalNames.putIfAbsent(lower, () => raw.name);
    final existing = ruleBodies[canonical];
    if (existing == null) {
      ruleOrder.add(canonical);
      ruleBodies[canonical] = raw.expression;
    } else if (raw.incremental) {
      final alts = <GrammarExpr>[
        if (existing is ChoiceExpr) ...existing.children else existing,
        if (raw.expression is ChoiceExpr)
          ...(raw.expression as ChoiceExpr).children
        else
          raw.expression,
      ];
      ruleBodies[canonical] = ChoiceExpr(alts);
    } else {
      diagnostics.add(
        ImportDiagnostic(
          DiagnosticSeverity.warning,
          'Duplicate ABNF rule "${raw.name}"; merging as incremental alternative.',
          ruleName: canonical,
        ),
      );
      final alts = <GrammarExpr>[
        if (existing is ChoiceExpr) ...existing.children else existing,
        raw.expression,
      ];
      ruleBodies[canonical] = ChoiceExpr(alts);
    }
  }

  // Resolve case-insensitive references and flag prose placeholders.
  final referencedUnknown = <String>{};
  GrammarExpr resolveRefs(GrammarExpr expr, String currentRule) {
    switch (expr) {
      case RefExpr(:final name):
        if (name.startsWith(_ProsePlaceholder.prefix)) {
          final prose = name.substring(_ProsePlaceholder.prefix.length);
          diagnostics.add(
            ImportDiagnostic(
              DiagnosticSeverity.warning,
              'ABNF prose value "<$prose>" cannot be compiled; substituted any().',
              ruleName: currentRule,
            ),
          );
          return const BuiltinCharExpr(BuiltinChar.any);
        }
        final lower = name.toLowerCase();
        final declared = canonicalNames[lower];
        if (declared != null) return RefExpr(declared);
        final coreUpper = name.toUpperCase();
        if (_abnfCoreRules.containsKey(coreUpper)) {
          referencedUnknown.add(coreUpper);
          return RefExpr(coreUpper);
        }
        return expr;
      case SequenceExpr(:final children):
        return SequenceExpr([
          for (final c in children) resolveRefs(c, currentRule),
        ]);
      case ChoiceExpr(:final children):
        return ChoiceExpr([
          for (final c in children) resolveRefs(c, currentRule),
        ]);
      case RepeatExpr(
        :final child,
        :final min,
        :final max,
        :final mode,
        :final limit,
      ):
        return RepeatExpr(
          resolveRefs(child, currentRule),
          min,
          max,
          mode: mode,
          limit: limit == null ? null : resolveRefs(limit, currentRule),
        );
      case OptionalExpr(:final child):
        return OptionalExpr(resolveRefs(child, currentRule));
      case LookaheadExpr(:final child, :final positive):
        return LookaheadExpr(
          resolveRefs(child, currentRule),
          positive: positive,
        );
      default:
        return expr;
    }
  }

  final rules = <GrammarRule>[
    for (final ruleName in ruleOrder)
      GrammarRule(
        name: ruleName,
        expression: resolveRefs(ruleBodies[ruleName]!, ruleName),
      ),
  ];

  // Transitively inject referenced RFC 5234 Appendix B.1 Core Rules.
  final injectedCore = <String>[];
  final pendingCore = referencedUnknown.toList();
  final addedCore = <String>{};
  while (pendingCore.isNotEmpty) {
    final coreName = pendingCore.removeAt(0);
    if (!addedCore.add(coreName)) continue;
    final coreExpr = _abnfCoreRules[coreName];
    if (coreExpr == null) continue;
    injectedCore.add(coreName);
    rules.add(GrammarRule(name: coreName, expression: coreExpr));
    _collectCoreDeps(coreExpr, pendingCore, canonicalNames, addedCore);
  }

  if (injectedCore.isNotEmpty) {
    diagnostics.add(
      ImportDiagnostic(
        DiagnosticSeverity.info,
        'Injected RFC 5234 Core Rule(s): ${injectedCore.join(', ')}.',
      ),
    );
  }

  return GrammarModel(
    name: name,
    rules: rules,
    startRule: rules.first.name,
    diagnostics: diagnostics,
  );
}

void _collectCoreDeps(
  GrammarExpr expr,
  List<String> pending,
  Map<String, String> declared,
  Set<String> added,
) {
  if (expr is RefExpr) {
    final upper = expr.name.toUpperCase();
    if (!declared.containsKey(expr.name.toLowerCase()) &&
        !added.contains(upper) &&
        _abnfCoreRules.containsKey(upper)) {
      pending.add(upper);
    }
  }
  for (final child in expr.childExpressions) {
    _collectCoreDeps(child, pending, declared, added);
  }
}

/// RFC 5234 Appendix B.1 Core Rules.
const Map<String, GrammarExpr> _abnfCoreRules = {
  'ALPHA': CharClassExpr('A-Za-z'),
  'BIT': CharClassExpr('01'),
  'CHAR': CharClassExpr(r'\x01-\x7f'),
  'CR': StringLiteralExpr('\r'),
  'CRLF': StringLiteralExpr('\r\n'),
  'CTL': CharClassExpr(r'\x00-\x1f\x7f'),
  'DIGIT': BuiltinCharExpr(BuiltinChar.digit),
  'DQUOTE': StringLiteralExpr('"'),
  'HEXDIG': CharClassExpr('0-9A-Fa-f'),
  'HTAB': StringLiteralExpr('\t'),
  'LF': StringLiteralExpr('\n'),
  'LWSP': RepeatExpr(
    ChoiceExpr([
      RefExpr('WSP'),
      SequenceExpr([RefExpr('CRLF'), RefExpr('WSP')]),
    ]),
    0,
    null,
  ),
  'OCTET': CharClassExpr(r'\x00-\xff'),
  'SP': StringLiteralExpr(' '),
  'VCHAR': CharClassExpr(r'\x21-\x7e'),
  'WSP': CharClassExpr(r' \t'),
};

GrammarExpr _buildAbnfRangeExpr(int start, int end) {
  if (end <= 0xFFFF) {
    return CharClassExpr(
      '${_escapeAbnfClassCode(start)}-${_escapeAbnfClassCode(end)}',
    );
  }
  final alts = <GrammarExpr>[];
  if (start <= 0xD7FF) {
    alts.add(
      CharClassExpr(
        '${_escapeAbnfClassCode(start)}-${_escapeAbnfClassCode(0xD7FF)}',
      ),
    );
  }
  if (start <= 0xFFFF) {
    final highBmpStart = start > 0xE000 ? start : 0xE000;
    alts.add(
      CharClassExpr(
        '${_escapeAbnfClassCode(highBmpStart)}-${_escapeAbnfClassCode(0xFFFF)}',
      ),
    );
  }
  final suppStart = start > 0x10000 ? start : 0x10000;
  final suppEnd = end > 0x10FFFF ? 0x10FFFF : end;
  if (suppStart <= suppEnd) {
    final startHi = 0xD800 + ((suppStart - 0x10000) >> 10);
    final endHi = 0xD800 + ((suppEnd - 0x10000) >> 10);
    final hiClass = startHi == endHi
        ? StringLiteralExpr(String.fromCharCode(startHi))
        : CharClassExpr(
            '${_escapeAbnfClassCode(startHi)}-${_escapeAbnfClassCode(endHi)}',
          );
    alts.add(SequenceExpr([hiClass, const CharClassExpr(r'\udc00-\udfff')]));
  }
  if (alts.isEmpty) {
    return FailureExpr('invalid ABNF range $start-$end');
  }
  return alts.length == 1 ? alts.first : ChoiceExpr(alts);
}

String _escapeAbnfClassCode(int code) => switch (code) {
  0x0A => r'\n',
  0x0D => r'\r',
  0x09 => r'\t',
  0x5C => r'\\',
  0x5D => r'\]',
  0x2D => r'\-',
  0x5E => r'\^',
  _ when code < 0x20 || (code >= 0x7F && code <= 0xFF) =>
    '\\x${code.toRadixString(16).padLeft(2, '0')}',
  _ when code > 0xFF => '\\u${code.toRadixString(16).padLeft(4, '0')}',
  _ => String.fromCharCode(code),
};
