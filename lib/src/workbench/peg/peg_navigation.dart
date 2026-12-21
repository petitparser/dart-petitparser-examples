import 'package:meta/meta.dart';
import 'package:petitparser/petitparser.dart';

import '../compiler.dart';
import 'peg_lexer.dart';

/// A source span within a PEG grammar with 0-based line/column and line snippet.
@immutable
final class PegSourceLocation {
  /// Creates a [PegSourceLocation].
  const new({
    required this.start,
    required this.end,
    required this.line,
    required this.column,
    required this.snippet,
  });

  /// Inclusive UTF-16 start offset in the full source string.
  final int start;

  /// Exclusive UTF-16 end offset in the full source string.
  final int end;

  /// Zero-based line number of [start].
  final int line;

  /// Zero-based column offset of [start] within its line.
  final int column;

  /// Trimmed source text of the line containing [start].
  final String snippet;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PegSourceLocation &&
          start == other.start &&
          end == other.end &&
          line == other.line &&
          column == other.column &&
          snippet == other.snippet;

  @override
  int get hashCode => Object.hash(start, end, line, column, snippet);

  @override
  String toString() =>
      'PegSourceLocation(line: $line, column: $column, '
      'range: $start..$end, snippet: "$snippet")';
}

PegSourceLocation _sourceLocationAt(
  String source,
  int start,
  int end,
  int line,
) {
  final lineStart = start <= 0 ? 0 : source.lastIndexOf('\n', start - 1) + 1;
  final rawLineEnd = source.indexOf('\n', start);
  var lineEnd = rawLineEnd < 0 ? source.length : rawLineEnd;
  if (lineEnd > lineStart && source.codeUnitAt(lineEnd - 1) == 0x0D /* \r */ ) {
    lineEnd--;
  }
  return PegSourceLocation(
    start: start,
    end: end,
    line: line,
    column: start - lineStart,
    snippet: source.substring(lineStart, lineEnd).trim(),
  );
}

int _lowerBoundToken(List<PegToken> tokens, int offset) {
  var low = 0;
  var high = tokens.length;
  while (low < high) {
    final mid = (low + high) >> 1;
    if (tokens[mid].start < offset) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  return low;
}

/// Finds all references to [targetRule] inside [enclosingRule]'s body in PEG
/// [source], returning each match's exact offset, line/column, and line snippet.
///
/// Pass pre-lexed full-source [tokens] from `lexPeg(source)` to avoid slicing
/// and re-lexing the rule body on repeated lookups.
List<PegSourceLocation> findRuleReferencesInRule(
  String source,
  String enclosingRule,
  String targetRule, {
  List<PegRuleDefinition>? definitions,
  List<PegToken>? tokens,
}) {
  final defs = definitions ?? scanPegRuleDefinitions(source);
  final idx = defs.indexWhere((d) => d.name == enclosingRule);
  if (idx < 0) return const [];
  final def = defs[idx];
  if (def.params.contains(targetRule)) return const [];
  final endOffset = idx + 1 < defs.length
      ? defs[idx + 1].offset
      : source.length;

  final matches = <PegSourceLocation>[];
  var seenAssign = false;
  if (tokens != null) {
    for (var i = _lowerBoundToken(tokens, def.offset); i < tokens.length; i++) {
      final tok = tokens[i];
      if (tok.start >= endOffset) break;
      if (tok.kind == PegTokenKind.assign) {
        seenAssign = true;
        continue;
      }
      if (!seenAssign) continue;
      if ((tok.kind == PegTokenKind.ref || tok.kind == PegTokenKind.builtin) &&
          tok.text(source) == targetRule) {
        matches.add(_sourceLocationAt(source, tok.start, tok.end, tok.line));
      }
    }
    return matches;
  }

  final slice = source.substring(def.offset, endOffset);
  final sliceTokens = lexPeg(slice);

  for (final tok in sliceTokens) {
    if (tok.kind == PegTokenKind.assign) {
      seenAssign = true;
      continue;
    }
    if (!seenAssign) continue;
    if ((tok.kind == PegTokenKind.ref || tok.kind == PegTokenKind.builtin) &&
        tok.text(slice) == targetRule) {
      matches.add(
        _sourceLocationAt(
          source,
          def.offset + tok.start,
          def.offset + tok.end,
          def.line + tok.line,
        ),
      );
    }
  }
  return matches;
}

/// Finds all tokens inside [ruleName]'s body in PEG [source] that compile to
/// [terminalLabel] (as formatted by [describeParser]), falling back to `.end`
/// or `.trim` modifiers when no direct terminal token matched.
///
/// Pass pre-lexed full-source [tokens] from `lexPeg(source)` to avoid slicing
/// and re-lexing the rule body on repeated lookups.
List<PegSourceLocation> findTerminalTokensInRule(
  String source,
  String ruleName,
  String terminalLabel, {
  List<PegRuleDefinition>? definitions,
  List<PegToken>? tokens,
}) {
  final defs = definitions ?? scanPegRuleDefinitions(source);
  final idx = defs.indexWhere((d) => d.name == ruleName);
  if (idx < 0) return const [];
  final def = defs[idx];
  final endOffset = idx + 1 < defs.length
      ? defs[idx + 1].offset
      : source.length;

  var seenAssign = false;
  final matches = <PegSourceLocation>[];
  final fallbacks = <PegSourceLocation>[];

  void inspectToken(
    PegToken tok,
    String textSource,
    int baseOffset,
    int baseLine,
  ) {
    if (tok.kind == PegTokenKind.assign) {
      seenAssign = true;
      return;
    }
    if (!seenAssign) return;
    final tokText = tok.text(textSource);
    var matched = false;
    switch (tok.kind) {
      case PegTokenKind.string:
        final decoded = _decodePegStringToken(tokText);
        if (decoded != null) {
          final (value, ignoreCase) = decoded;
          if (value.isNotEmpty) {
            final label = describeParser(
              value.length == 1
                  ? char(value, ignoreCase: ignoreCase)
                  : string(value, ignoreCase: ignoreCase),
            );
            matched = label == terminalLabel;
          }
        }
      case PegTokenKind.charClass:
        if (tokText.length >= 2 &&
            tokText.startsWith('[') &&
            tokText.endsWith(']')) {
          try {
            final label = describeParser(
              patternParser(tokText.substring(1, tokText.length - 1)),
            );
            matched = label == terminalLabel;
          } on FormatException {
            matched = tokText == terminalLabel;
          }
        }
      case PegTokenKind.builtin:
        matched = _builtinTerminalLabel(tokText) == terminalLabel;
      case PegTokenKind.dotMember:
        if ((terminalLabel == 'eof' && tokText == 'end') ||
            (terminalLabel == 'whitespace' && tokText == 'trim')) {
          fallbacks.add(
            _sourceLocationAt(
              source,
              baseOffset + tok.start,
              baseOffset + tok.end,
              baseLine + tok.line,
            ),
          );
        }
      default:
        break;
    }
    if (matched) {
      matches.add(
        _sourceLocationAt(
          source,
          baseOffset + tok.start,
          baseOffset + tok.end,
          baseLine + tok.line,
        ),
      );
    }
  }

  if (tokens != null) {
    for (var i = _lowerBoundToken(tokens, def.offset); i < tokens.length; i++) {
      final tok = tokens[i];
      if (tok.start >= endOffset) break;
      inspectToken(tok, source, 0, 0);
    }
  } else {
    final slice = source.substring(def.offset, endOffset);
    final sliceTokens = lexPeg(slice);
    for (final tok in sliceTokens) {
      inspectToken(tok, slice, def.offset, def.line);
    }
  }
  return matches.isNotEmpty ? matches : fallbacks;
}

String _builtinTerminalLabel(String builtinName) => switch (builtinName) {
  'any' => 'input',
  'word' => 'letter or digit',
  'uppercase' => 'uppercase letter',
  'lowercase' => 'lowercase letter',
  _ => builtinName,
};

(String, bool)? _decodePegStringToken(String raw) {
  final ignoreCase = raw.endsWith('i') && raw.length >= 3;
  final core = ignoreCase ? raw.substring(0, raw.length - 1) : raw;
  if (core.length < 2) return null;
  final quote = core.codeUnitAt(0);
  if ((quote != 0x27 && quote != 0x22) ||
      core.codeUnitAt(core.length - 1) != quote) {
    return null;
  }
  final out = StringBuffer();
  var i = 1;
  final limit = core.length - 1;
  while (i < limit) {
    final c = core.codeUnitAt(i++);
    if (c != 0x5C /* \ */ || i >= limit) {
      out.writeCharCode(c);
      continue;
    }
    final esc = core[i++];
    switch (esc) {
      case 'n':
        out.write('\n');
      case 'r':
        out.write('\r');
      case 't':
        out.write('\t');
      case 'f':
        out.write('\f');
      case 'b':
        out.write('\b');
      case 'v':
        out.write('\v');
      case '0':
        out.writeCharCode(0);
      case 'x' when i + 2 <= limit:
        final code = int.tryParse(core.substring(i, i + 2), radix: 16);
        if (code != null) {
          out.writeCharCode(code);
          i += 2;
        } else {
          out.write('x');
        }
      case 'u' when i < limit && core[i] == '{':
        final close = core.indexOf('}', i + 1);
        if (close > i + 1 && close <= limit) {
          final code = int.tryParse(core.substring(i + 1, close), radix: 16);
          if (code != null && code >= 0 && code <= 0x10FFFF) {
            out.writeCharCode(code);
            i = close + 1;
            break;
          }
        }
        out.write('u');
      case 'u' when i + 4 <= limit:
        final code = int.tryParse(core.substring(i, i + 4), radix: 16);
        if (code != null) {
          out.writeCharCode(code);
          i += 4;
        } else {
          out.write('u');
        }
      default:
        out.write(esc);
    }
  }
  return (out.toString(), ignoreCase);
}
