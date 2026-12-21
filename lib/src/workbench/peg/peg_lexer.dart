import 'package:meta/meta.dart';

/// Built-in terminal names recognized in Workbench PEG syntax.
const pegBuiltinNames = <String>{
  'any',
  'digit',
  'letter',
  'word',
  'whitespace',
  'uppercase',
  'lowercase',
  'newline',
  'eof',
  'epsilon',
  'position',
  'failure',
};

/// Token categories emitted by [lexPeg].
enum PegTokenKind {
  /// `// ...` or `/* ... */` comment.
  comment,

  /// Single- or double-quoted string literal (with optional `i` suffix).
  string,

  /// Character class `[...]`.
  charClass,

  /// Balanced host-language `{ ... }` code block.
  codeBlock,

  /// File-level keyword (`grammar`, `header`, `member`).
  keyword,

  /// Production rule definition identifier.
  ruleDef,

  /// Formal parameter name in a parameterized rule header.
  param,

  /// Host-language type annotation (`<T>`, `: Type`, `.cast<T>()`).
  type,

  /// Dot-chained modifier/action/combinator name (`.trim`, `.map`, etc.).
  dotMember,

  /// Built-in terminal (`digit`, `letter`, `eof`, `failure`, etc.).
  builtin,

  /// Named argument label (`before:`, `after:`, `message:`, `arity:`, etc.).
  namedArg,

  /// Production or parameter reference identifier.
  ref,

  /// Integer literal.
  number,

  /// Rule assignment operator `=`.
  assign,

  /// Punctuation or expression operator (`/`, `*`, `+`, `?`, `&`, `!`, `%`, etc.).
  operator,

  /// Whitespace run.
  whitespace,

  /// Any other character.
  other,
}

/// A single lexical token covering `[start, end)` in a PEG source string.
@immutable
final class PegToken {
  /// Creates a [PegToken].
  const new(this.kind, this.start, this.end, {this.line = 0});

  /// Token classification.
  final PegTokenKind kind;

  /// Inclusive start character offset in the source string.
  final int start;

  /// Exclusive end character offset in the source string.
  final int end;

  /// Zero-based starting line number in the source string.
  final int line;

  /// Extracts the token text from [source].
  String text(String source) => source.substring(start, end);
}

/// A scanned production rule definition header in PEG source.
typedef PegRuleDefinition = ({
  String name,
  int offset,
  int line,
  Set<String> params,
});

/// Tokenizes Workbench PEG [source] into contiguous, non-overlapping tokens
/// covering `[0, source.length)` verbatim (even on incomplete or invalid input).
List<PegToken> lexPeg(String source) {
  final tokens = <PegToken>[];
  final len = source.length;
  var i = 0;
  var line = 0;
  PegTokenKind? lastNonWsKind;
  String? lastNonWsText;
  var parenDepth = 0;
  var trailingBlockParenDepth = -1;
  var justClosedTrailingBlockParen = false;

  void emit(PegTokenKind kind, int start, int end, int startLine) {
    if (end <= start) return;
    tokens.add(PegToken(kind, start, end, line: startLine));
    if (kind != PegTokenKind.whitespace && kind != PegTokenKind.comment) {
      final text = source.substring(start, end);
      if (kind == PegTokenKind.operator && text == '(') {
        if (lastNonWsKind == PegTokenKind.dotMember &&
            (lastNonWsText == 'map' || lastNonWsText == 'where') &&
            trailingBlockParenDepth < 0) {
          trailingBlockParenDepth = parenDepth;
        }
        parenDepth++;
        justClosedTrailingBlockParen = false;
      } else if (kind == PegTokenKind.operator && text == ')') {
        if (parenDepth > 0) parenDepth--;
        if (parenDepth == trailingBlockParenDepth) {
          trailingBlockParenDepth = -1;
          justClosedTrailingBlockParen = true;
        } else {
          justClosedTrailingBlockParen = false;
        }
      } else {
        justClosedTrailingBlockParen = false;
      }
      lastNonWsKind = kind;
      lastNonWsText = text;
    }
  }

  int countNewlines(int from, int to) {
    var count = 0;
    for (var p = from; p < to; p++) {
      if (source.codeUnitAt(p) == 0x0A) count++;
    }
    return count;
  }

  void emitBalancedAngles(int startPos) {
    // Emit `<` as operator, inner as type, `>` as operator.
    final startLine = line;
    emit(PegTokenKind.operator, startPos, startPos + 1, startLine);
    final closePos = skipBalancedAngles(source, startPos);
    if (closePos > startPos + 1 && source.codeUnitAt(closePos - 1) == 0x3E) {
      final innerLine = line;
      emit(PegTokenKind.type, startPos + 1, closePos - 1, innerLine);
      line += countNewlines(startPos + 1, closePos - 1);
      emit(PegTokenKind.operator, closePos - 1, closePos, line);
    } else if (closePos > startPos + 1) {
      emit(PegTokenKind.type, startPos + 1, closePos, line);
      line += countNewlines(startPos + 1, closePos);
    }
    i = closePos;
  }

  void emitParamList(int openPos, int closePos) {
    // Emit `(` .. `)` with formal parameter names and `: Type` annotations.
    emit(PegTokenKind.operator, openPos, openPos + 1, line);
    var p = openPos + 1;
    final limit = closePos - 1;
    var expectingName = true;
    while (p < limit) {
      final c = source.codeUnitAt(p);
      if (_isWs(c)) {
        final wsStart = p;
        final wsLine = line;
        while (p < limit && _isWs(source.codeUnitAt(p))) {
          if (source.codeUnitAt(p) == 0x0A) line++;
          p++;
        }
        emit(PegTokenKind.whitespace, wsStart, p, wsLine);
        continue;
      }
      if (c == 0x2F && p + 1 < limit && source.codeUnitAt(p + 1) == 0x2F) {
        final cStart = p;
        while (p < limit &&
            source.codeUnitAt(p) != 0x0A &&
            source.codeUnitAt(p) != 0x0D) {
          p++;
        }
        emit(PegTokenKind.comment, cStart, p, line);
        continue;
      }
      if (c == 0x2F && p + 1 < limit && source.codeUnitAt(p + 1) == 0x2A) {
        final cStart = p;
        final cLine = line;
        p = _skipBlockComment(source, p);
        if (p > limit) p = limit;
        line += countNewlines(cStart, p);
        emit(PegTokenKind.comment, cStart, p, cLine);
        continue;
      }
      if (c == 0x2C /* , */ ) {
        emit(PegTokenKind.operator, p, p + 1, line);
        p++;
        expectingName = true;
        continue;
      }
      if (c == 0x3A /* : */ ) {
        emit(PegTokenKind.operator, p, p + 1, line);
        p++;
        // Skip whitespace before type.
        final wsStart = p;
        final wsLine = line;
        while (p < limit && _isWs(source.codeUnitAt(p))) {
          if (source.codeUnitAt(p) == 0x0A) line++;
          p++;
        }
        if (p > wsStart) emit(PegTokenKind.whitespace, wsStart, p, wsLine);
        final typeStart = p;
        final typeLine = line;
        p = _scanTypeUntil(source, p, limit, stopAtComma: true);
        // Trim trailing whitespace from type token so whitespace stays separate.
        var typeEnd = p;
        while (typeEnd > typeStart && _isWs(source.codeUnitAt(typeEnd - 1))) {
          typeEnd--;
        }
        if (typeEnd > typeStart) {
          line += countNewlines(typeStart, typeEnd);
          emit(PegTokenKind.type, typeStart, typeEnd, typeLine);
        }
        if (p > typeEnd) {
          final twLine = line;
          line += countNewlines(typeEnd, p);
          emit(PegTokenKind.whitespace, typeEnd, p, twLine);
        }
        expectingName = false;
        continue;
      }
      if (expectingName && _isIdentStart(c)) {
        final idStart = p;
        p++;
        while (p < limit && _isIdentPart(source.codeUnitAt(p))) {
          p++;
        }
        emit(PegTokenKind.param, idStart, p, line);
        expectingName = false;
        continue;
      }
      emit(PegTokenKind.other, p, p + 1, line);
      if (c == 0x0A) line++;
      p++;
    }
    if (closePos > openPos + 1 && source.codeUnitAt(closePos - 1) == 0x29) {
      emit(PegTokenKind.operator, closePos - 1, closePos, line);
    }
    i = closePos;
  }

  while (i < len) {
    final ch = source.codeUnitAt(i);

    // Whitespace
    if (_isWs(ch)) {
      final start = i;
      final startLine = line;
      while (i < len && _isWs(source.codeUnitAt(i))) {
        if (source.codeUnitAt(i) == 0x0A) line++;
        i++;
      }
      emit(PegTokenKind.whitespace, start, i, startLine);
      continue;
    }

    // Line comments: // ...
    if (ch == 0x2F /* / */ && i + 1 < len && source.codeUnitAt(i + 1) == 0x2F) {
      final start = i;
      while (i < len &&
          source.codeUnitAt(i) != 0x0A &&
          source.codeUnitAt(i) != 0x0D) {
        i++;
      }
      emit(PegTokenKind.comment, start, i, line);
      continue;
    }

    // Block comments: /* ... */
    if (ch == 0x2F /* / */ && i + 1 < len && source.codeUnitAt(i + 1) == 0x2A) {
      final start = i;
      final startLine = line;
      i = _skipBlockComment(source, i);
      line += countNewlines(start, i);
      emit(PegTokenKind.comment, start, i, startLine);
      continue;
    }

    // Single- or double-quoted strings: '...' or "..." with optional 'i'
    if (ch == 0x27 /* ' */ || ch == 0x22 /* " */ ) {
      final start = i;
      final startLine = line;
      final quote = ch;
      i++;
      while (i < len) {
        final c = source.codeUnitAt(i++);
        if (c == 0x0A) line++;
        if (c == 0x5C /* \ */ && i < len) {
          if (source.codeUnitAt(i) == 0x0A) line++;
          i++;
        } else if (c == quote) {
          if (i < len && source.codeUnitAt(i) == 0x69 /* i */ ) {
            i++;
          }
          break;
        }
      }
      emit(PegTokenKind.string, start, i, startLine);
      continue;
    }

    // Character classes: [...]
    if (ch == 0x5B /* [ */ ) {
      final start = i;
      final startLine = line;
      i++;
      while (i < len) {
        final c = source.codeUnitAt(i++);
        if (c == 0x0A) line++;
        if (c == 0x5C /* \ */ && i < len) {
          if (source.codeUnitAt(i) == 0x0A) line++;
          i++;
        } else if (c == 0x5D /* ] */ ) {
          break;
        }
      }
      emit(PegTokenKind.charClass, start, i, startLine);
      continue;
    }

    // Balanced code block `{ ... }` vs quantifier `{m,n}`
    if (ch == 0x7B /* { */ ) {
      final expectsBlock =
          justClosedTrailingBlockParen ||
          (lastNonWsKind == PegTokenKind.keyword &&
              (lastNonWsText == 'header' || lastNonWsText == 'member')) ||
          (lastNonWsKind == PegTokenKind.dotMember &&
              const {
                'map',
                'where',
                'constant',
                'callCC',
              }.contains(lastNonWsText)) ||
          (lastNonWsKind == PegTokenKind.operator &&
              (lastNonWsText == '(' || lastNonWsText == ',')) ||
          !_isQuantifierBrace(source, i);
      if (expectsBlock) {
        final start = i;
        final startLine = line;
        i = skipBalancedCodeBlock(source, i);
        line += countNewlines(start, i);
        emit(PegTokenKind.codeBlock, start, i, startLine);
      } else {
        emit(PegTokenKind.operator, i, i + 1, line);
        i++;
      }
      continue;
    }

    // Dot-chained member: `.name` (and optional `<Type>` for `.cast`/`.castList`)
    if (ch == 0x2E /* . */ ) {
      emit(PegTokenKind.operator, i, i + 1, line);
      i++;
      if (i < len && _isIdentStart(source.codeUnitAt(i))) {
        final start = i;
        i++;
        while (i < len && _isIdentPart(source.codeUnitAt(i))) {
          i++;
        }
        final memberName = source.substring(start, i);
        emit(PegTokenKind.dotMember, start, i, line);
        if (memberName == 'cast' || memberName == 'castList') {
          final wsStart = i;
          final wsLine = line;
          var p = i;
          while (p < len && _isHws(source.codeUnitAt(p))) {
            p++;
          }
          if (p < len && source.codeUnitAt(p) == 0x3C /* < */ ) {
            if (p > wsStart) emit(PegTokenKind.whitespace, wsStart, p, wsLine);
            emitBalancedAngles(p);
          }
        }
      }
      continue;
    }

    // Identifiers: keywords, rule definitions, built-ins, named args, refs
    if (_isIdentStart(ch)) {
      final start = i;
      final startLine = line;
      i++;
      while (i < len && _isIdentPart(source.codeUnitAt(i))) {
        i++;
      }
      final word = source.substring(start, i);

      // File-level `header { ... }` / `member { ... }` (or quoted fallback)
      if (word == 'header' || word == 'member') {
        final nextPos = _skipWsAndComments(source, i);
        if (nextPos < len) {
          final nextCh = source.codeUnitAt(nextPos);
          if (nextCh == 0x7B /* { */ ||
              nextCh == 0x27 /* ' */ ||
              nextCh == 0x22 /* " */ ) {
            emit(PegTokenKind.keyword, start, i, startLine);
            continue;
          }
        }
      }

      // File-level `grammar Name(lang)` (must not be a rule `grammar = ...`)
      if (word == 'grammar') {
        final headerMatch = _matchRuleHeader(source, i);
        if (headerMatch == null) {
          var p = i;
          while (p < len && _isHws(source.codeUnitAt(p))) {
            p++;
          }
          if (p < len &&
              (_isIdentStart(source.codeUnitAt(p)) ||
                  source.codeUnitAt(p) == 0x28)) {
            emit(PegTokenKind.keyword, start, i, startLine);
            if (p > i) emit(PegTokenKind.whitespace, i, p, line);
            i = p;
            if (i < len && _isIdentStart(source.codeUnitAt(i))) {
              final nameStart = i;
              i++;
              while (i < len && _isIdentPart(source.codeUnitAt(i))) {
                i++;
              }
              emit(PegTokenKind.type, nameStart, i, line);
            }
            var lp = i;
            while (lp < len && _isHws(source.codeUnitAt(lp))) {
              lp++;
            }
            if (lp < len && source.codeUnitAt(lp) == 0x28 /* ( */ ) {
              if (lp > i) emit(PegTokenKind.whitespace, i, lp, line);
              final closeParen = _skipBalancedParens(source, lp);
              // Emit `(` + language tokens + `)` without treating language id as a rule ref.
              emit(PegTokenKind.operator, lp, lp + 1, line);
              if (closeParen > lp + 1 &&
                  source.codeUnitAt(closeParen - 1) == 0x29) {
                emit(PegTokenKind.type, lp + 1, closeParen - 1, line);
                line += countNewlines(lp + 1, closeParen - 1);
                emit(PegTokenKind.operator, closeParen - 1, closeParen, line);
              } else if (closeParen > lp + 1) {
                emit(PegTokenKind.type, lp + 1, closeParen, line);
                line += countNewlines(lp + 1, closeParen);
              }
              i = closeParen;
            }
            continue;
          }
        }
      }

      // Rule definition header: `name (<T>)? ((params))? (: ReturnType)? =`
      final header = _matchRuleHeader(source, i);
      if (header != null) {
        emit(PegTokenKind.ruleDef, start, i, startLine);
        // Emit everything up to and including `=` with precise token kinds.
        if (header.angleStart != null) {
          if (header.angleStart! > i) {
            final wsLine = line;
            line += countNewlines(i, header.angleStart!);
            emit(PegTokenKind.whitespace, i, header.angleStart!, wsLine);
          }
          emitBalancedAngles(header.angleStart!);
        }
        if (header.parenStart != null) {
          if (header.parenStart! > i) {
            final wsLine = line;
            line += countNewlines(i, header.parenStart!);
            emit(PegTokenKind.whitespace, i, header.parenStart!, wsLine);
          }
          emitParamList(header.parenStart!, header.parenEnd!);
        }
        if (header.colonPos != null) {
          if (header.colonPos! > i) {
            final wsLine = line;
            line += countNewlines(i, header.colonPos!);
            emit(PegTokenKind.whitespace, i, header.colonPos!, wsLine);
          }
          emit(
            PegTokenKind.operator,
            header.colonPos!,
            header.colonPos! + 1,
            line,
          );
          i = header.colonPos! + 1;
          final wsStart = i;
          final wsLine = line;
          while (i < header.assignPos && _isWs(source.codeUnitAt(i))) {
            if (source.codeUnitAt(i) == 0x0A) line++;
            i++;
          }
          if (i > wsStart) emit(PegTokenKind.whitespace, wsStart, i, wsLine);
          var typeEnd = header.assignPos;
          while (typeEnd > i && _isWs(source.codeUnitAt(typeEnd - 1))) {
            typeEnd--;
          }
          if (typeEnd > i) {
            final tLine = line;
            line += countNewlines(i, typeEnd);
            emit(PegTokenKind.type, i, typeEnd, tLine);
          }
          if (header.assignPos > typeEnd) {
            final twLine = line;
            line += countNewlines(typeEnd, header.assignPos);
            emit(PegTokenKind.whitespace, typeEnd, header.assignPos, twLine);
          }
          i = header.assignPos;
        } else if (header.assignPos > i) {
          final wsLine = line;
          line += countNewlines(i, header.assignPos);
          emit(PegTokenKind.whitespace, i, header.assignPos, wsLine);
          i = header.assignPos;
        }
        emit(PegTokenKind.assign, header.assignPos, header.assignPos + 1, line);
        i = header.assignPos + 1;
        continue;
      }

      if (pegBuiltinNames.contains(word)) {
        emit(PegTokenKind.builtin, start, i, startLine);
      } else if (_isNamedArgLabel(source, i)) {
        emit(PegTokenKind.namedArg, start, i, startLine);
      } else {
        emit(PegTokenKind.ref, start, i, startLine);
      }
      continue;
    }

    // Numbers
    if (ch >= 0x30 && ch <= 0x39) {
      final start = i;
      i++;
      while (i < len &&
          source.codeUnitAt(i) >= 0x30 &&
          source.codeUnitAt(i) <= 0x39) {
        i++;
      }
      emit(PegTokenKind.number, start, i, line);
      continue;
    }

    // Standalone `=`
    if (ch == 0x3D /* = */ ) {
      emit(PegTokenKind.assign, i, i + 1, line);
      i++;
      continue;
    }

    // Operators & punctuation
    if (_isOperator(ch)) {
      emit(PegTokenKind.operator, i, i + 1, line);
      i++;
      continue;
    }

    // Any other character
    emit(PegTokenKind.other, i, i + 1, line);
    i++;
  }

  return tokens;
}

/// Scans [source] for all production rule definitions with their name, byte
/// offset, zero-based line number, and formal parameter names.
List<PegRuleDefinition> scanPegRuleDefinitions(String source) {
  final tokens = lexPeg(source);
  final defs = <PegRuleDefinition>[];
  for (var idx = 0; idx < tokens.length; idx++) {
    final token = tokens[idx];
    if (token.kind != PegTokenKind.ruleDef) continue;
    final params = <String>{};
    for (var j = idx + 1; j < tokens.length; j++) {
      final next = tokens[j];
      if (next.kind == PegTokenKind.assign) break;
      if (next.kind == PegTokenKind.param) {
        params.add(next.text(source));
      }
    }
    defs.add((
      name: token.text(source),
      offset: token.start,
      line: token.line,
      params: params,
    ));
  }
  return defs;
}

/// Returns the production identifier at [caret] in [source] if the caret sits
/// on a rule reference or rule definition (ignoring comments, strings,
/// character classes, code blocks, types, and dot members).
String? pegProductionRefAt(String source, int caret) {
  final clamped = caret.clamp(0, source.length);
  final tokens = lexPeg(source);
  for (final token in tokens) {
    if (token.start > clamped) break;
    if (clamped >= token.start && clamped <= token.end) {
      if (token.kind == PegTokenKind.ref ||
          token.kind == PegTokenKind.ruleDef) {
        return token.text(source);
      }
    }
  }
  return null;
}

/// Skips a balanced `{ ... }` host-language code block starting at [startPos],
/// respecting single-, double-, triple-quoted, and raw Dart/Java/Kotlin
/// strings as well as `//` and `/* ... */` comments.
///
/// Returns the index immediately after the matching `}`, or `source.length` if
/// unclosed.
int skipBalancedCodeBlock(String source, int startPos) {
  final len = source.length;
  if (startPos >= len || source.codeUnitAt(startPos) != 0x7B) return startPos;
  var depth = 1;
  var i = startPos + 1;
  while (i < len && depth > 0) {
    final c = source.codeUnitAt(i);
    if (c == 0x2F && i + 1 < len && source.codeUnitAt(i + 1) == 0x2F) {
      i += 2;
      while (i < len &&
          source.codeUnitAt(i) != 0x0A &&
          source.codeUnitAt(i) != 0x0D) {
        i++;
      }
    } else if (c == 0x2F && i + 1 < len && source.codeUnitAt(i + 1) == 0x2A) {
      i = _skipBlockComment(source, i);
    } else if (c == 0x72 /* r */ &&
        i + 1 < len &&
        (source.codeUnitAt(i + 1) == 0x27 ||
            source.codeUnitAt(i + 1) == 0x22) &&
        (i == startPos + 1 || !_isWord(source.codeUnitAt(i - 1)))) {
      i = _skipHostString(source, i + 1, isRaw: true);
    } else if (c == 0x27 || c == 0x22) {
      i = _skipHostString(source, i);
    } else if (c == 0x7B /* { */ ) {
      depth++;
      i++;
    } else if (c == 0x7D /* } */ ) {
      depth--;
      i++;
    } else {
      i++;
    }
  }
  return i;
}

/// Whether [code] has balanced `{ ... }` braces, closed comments, and closed
/// host-language string literals (safe to embed directly inside `{ ... }`).
///
/// By default (`allowTrailingLineComment: false`), single-line `//` comments
/// return `false` because `{ // ... }` on one line would comment out the
/// closing `}`. Pass `allowTrailingLineComment: true` when the caller will
/// wrap the block across multiple lines (`{\n  ...\n}`).
bool isBalancedCodeBlock(String code, {bool allowTrailingLineComment = false}) {
  final singleLine = !code.contains('\n');
  final len = code.length;
  var depth = 0;
  var i = 0;
  while (i < len) {
    final c = code.codeUnitAt(i);
    if (c == 0x2F && i + 1 < len && code.codeUnitAt(i + 1) == 0x2F) {
      if (singleLine && !allowTrailingLineComment) return false;
      i += 2;
      while (i < len &&
          code.codeUnitAt(i) != 0x0A &&
          code.codeUnitAt(i) != 0x0D) {
        i++;
      }
    } else if (c == 0x2F && i + 1 < len && code.codeUnitAt(i + 1) == 0x2A) {
      final end = _skipBlockCommentStrict(code, i);
      if (end < 0) return false;
      i = end;
    } else if (c == 0x72 /* r */ &&
        i + 1 < len &&
        (code.codeUnitAt(i + 1) == 0x27 || code.codeUnitAt(i + 1) == 0x22) &&
        (i == 0 || !_isWord(code.codeUnitAt(i - 1)))) {
      final end = _skipHostStringStrict(code, i + 1, isRaw: true);
      if (end < 0) return false;
      i = end;
    } else if (c == 0x27 || c == 0x22) {
      final end = _skipHostStringStrict(code, i);
      if (end < 0) return false;
      i = end;
    } else if (c == 0x7B /* { */ ) {
      depth++;
      i++;
    } else if (c == 0x7D /* } */ ) {
      if (depth == 0) return false;
      depth--;
      i++;
    } else {
      i++;
    }
  }
  return depth == 0;
}

int _skipBlockCommentStrict(String source, int startPos) {
  final len = source.length;
  var i = startPos + 2;
  while (i + 1 < len) {
    if (source.codeUnitAt(i) == 0x2A && source.codeUnitAt(i + 1) == 0x2F) {
      return i + 2;
    }
    i++;
  }
  return -1;
}

int _skipBalancedCodeBlockStrict(String source, int startPos) {
  final len = source.length;
  if (startPos >= len || source.codeUnitAt(startPos) != 0x7B) return -1;
  var depth = 1;
  var i = startPos + 1;
  while (i < len && depth > 0) {
    final c = source.codeUnitAt(i);
    if (c == 0x2F && i + 1 < len && source.codeUnitAt(i + 1) == 0x2F) {
      i += 2;
      while (i < len &&
          source.codeUnitAt(i) != 0x0A &&
          source.codeUnitAt(i) != 0x0D) {
        i++;
      }
    } else if (c == 0x2F && i + 1 < len && source.codeUnitAt(i + 1) == 0x2A) {
      final end = _skipBlockCommentStrict(source, i);
      if (end < 0) return -1;
      i = end;
    } else if (c == 0x72 /* r */ &&
        i + 1 < len &&
        (source.codeUnitAt(i + 1) == 0x27 ||
            source.codeUnitAt(i + 1) == 0x22) &&
        (i == startPos + 1 || !_isWord(source.codeUnitAt(i - 1)))) {
      final end = _skipHostStringStrict(source, i + 1, isRaw: true);
      if (end < 0) return -1;
      i = end;
    } else if (c == 0x27 || c == 0x22) {
      final end = _skipHostStringStrict(source, i);
      if (end < 0) return -1;
      i = end;
    } else if (c == 0x7B /* { */ ) {
      depth++;
      i++;
    } else if (c == 0x7D /* } */ ) {
      depth--;
      i++;
    } else {
      i++;
    }
  }
  return depth == 0 ? i : -1;
}

int _skipHostStringStrict(String source, int startPos, {bool isRaw = false}) {
  final len = source.length;
  final q = source.codeUnitAt(startPos);
  final isTriple =
      startPos + 2 < len &&
      source.codeUnitAt(startPos + 1) == q &&
      source.codeUnitAt(startPos + 2) == q;
  var i = startPos + (isTriple ? 3 : 1);
  while (i < len) {
    final c = source.codeUnitAt(i);
    if (!isRaw && c == 0x5C && i + 1 < len) {
      i += 2;
    } else if (!isRaw &&
        c == 0x24 /* $ */ &&
        i + 1 < len &&
        source.codeUnitAt(i + 1) == 0x7B /* { */ ) {
      final end = _skipBalancedCodeBlockStrict(source, i + 1);
      if (end < 0) return -1;
      i = end;
    } else if (isTriple) {
      if (c == q &&
          i + 2 < len &&
          source.codeUnitAt(i + 1) == q &&
          source.codeUnitAt(i + 2) == q) {
        return i + 3;
      }
      i++;
    } else {
      i++;
      if (c == q) return i;
    }
  }
  return -1;
}

/// Skips a balanced `< ... >` type-parameter / type-argument list starting at
/// [startPos].
int skipBalancedAngles(String source, int startPos) {
  final len = source.length;
  if (startPos >= len || source.codeUnitAt(startPos) != 0x3C) return startPos;
  var depth = 1;
  var i = startPos + 1;
  while (i < len && depth > 0) {
    final c = source.codeUnitAt(i);
    if (c == 0x3C /* < */ ) {
      depth++;
    } else if (c == 0x3E /* > */ ) {
      depth--;
    }
    i++;
  }
  return i;
}

bool _isWs(int c) => c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D;
bool _isHws(int c) => c == 0x20 || c == 0x09;
bool _isIdentStart(int c) =>
    (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c == 0x5F;
bool _isWord(int c) => _isIdentStart(c) || (c >= 0x30 && c <= 0x39);
bool _isIdentPart(int c) => _isWord(c) || c == 0x2D;

bool _isOperator(int c) => switch (c) {
  0x2F || // /
  0x2A || // *
  0x2B || // +
  0x2D || // -
  0x3F || // ?
  0x26 || // &
  0x21 || // !
  0x25 || // %
  0x28 || // (
  0x29 || // )
  0x2C || // ,
  0x3A || // :
  0x3B || // ;
  0x7B || // {
  0x7D || // }
  0x2E || // .
  0x3C || // <
  0x3E => // >
  true,
  _ => false,
};

bool _isNamedArgLabel(String source, int index) {
  final len = source.length;
  var i = index;
  while (i < len && _isHws(source.codeUnitAt(i))) {
    i++;
  }
  return i < len && source.codeUnitAt(i) == 0x3A /* : */;
}

bool _isQuantifierBrace(String source, int openPos) {
  final len = source.length;
  var p = openPos + 1;
  while (p < len && _isHws(source.codeUnitAt(p))) {
    p++;
  }
  if (p >= len || source.codeUnitAt(p) < 0x30 || source.codeUnitAt(p) > 0x39) {
    return false;
  }
  while (p < len &&
      source.codeUnitAt(p) >= 0x30 &&
      source.codeUnitAt(p) <= 0x39) {
    p++;
  }
  while (p < len && _isHws(source.codeUnitAt(p))) {
    p++;
  }
  if (p < len && source.codeUnitAt(p) == 0x2C /* , */ ) {
    p++;
    while (p < len && _isHws(source.codeUnitAt(p))) {
      p++;
    }
    while (p < len &&
        source.codeUnitAt(p) >= 0x30 &&
        source.codeUnitAt(p) <= 0x39) {
      p++;
    }
    while (p < len && _isHws(source.codeUnitAt(p))) {
      p++;
    }
  }
  return p < len && source.codeUnitAt(p) == 0x7D /* } */;
}

int _skipBlockComment(String source, int startPos) {
  final len = source.length;
  var i = startPos + 2;
  while (i + 1 < len &&
      !(source.codeUnitAt(i) == 0x2A && source.codeUnitAt(i + 1) == 0x2F)) {
    i++;
  }
  return i + 1 < len ? i + 2 : len;
}

int _skipWsAndComments(String source, int startPos) {
  final len = source.length;
  var i = startPos;
  while (i < len) {
    final c = source.codeUnitAt(i);
    if (_isWs(c)) {
      i++;
    } else if (c == 0x2F && i + 1 < len && source.codeUnitAt(i + 1) == 0x2F) {
      i += 2;
      while (i < len &&
          source.codeUnitAt(i) != 0x0A &&
          source.codeUnitAt(i) != 0x0D) {
        i++;
      }
    } else if (c == 0x2F && i + 1 < len && source.codeUnitAt(i + 1) == 0x2A) {
      i = _skipBlockComment(source, i);
    } else {
      break;
    }
  }
  return i;
}

int _skipHostString(String source, int startPos, {bool isRaw = false}) {
  final len = source.length;
  final q = source.codeUnitAt(startPos);
  final isTriple =
      startPos + 2 < len &&
      source.codeUnitAt(startPos + 1) == q &&
      source.codeUnitAt(startPos + 2) == q;
  var i = startPos + (isTriple ? 3 : 1);
  while (i < len) {
    final c = source.codeUnitAt(i);
    if (!isRaw && c == 0x5C && i + 1 < len) {
      i += 2;
    } else if (!isRaw &&
        c == 0x24 /* $ */ &&
        i + 1 < len &&
        source.codeUnitAt(i + 1) == 0x7B /* { */ ) {
      i = skipBalancedCodeBlock(source, i + 1);
    } else if (isTriple) {
      if (c == q &&
          i + 2 < len &&
          source.codeUnitAt(i + 1) == q &&
          source.codeUnitAt(i + 2) == q) {
        return i + 3;
      }
      i++;
    } else {
      i++;
      if (c == q) return i;
    }
  }
  return len;
}

int _skipBalancedParens(String source, int startPos) {
  final len = source.length;
  if (startPos >= len || source.codeUnitAt(startPos) != 0x28) return startPos;
  var depth = 1;
  var i = startPos + 1;
  while (i < len && depth > 0) {
    final c = source.codeUnitAt(i);
    if (c == 0x2F && i + 1 < len && source.codeUnitAt(i + 1) == 0x2F) {
      i += 2;
      while (i < len &&
          source.codeUnitAt(i) != 0x0A &&
          source.codeUnitAt(i) != 0x0D) {
        i++;
      }
    } else if (c == 0x2F && i + 1 < len && source.codeUnitAt(i + 1) == 0x2A) {
      i = _skipBlockComment(source, i);
    } else if (c == 0x27 || c == 0x22) {
      i = _skipHostString(source, i);
    } else if (c == 0x28) {
      depth++;
      i++;
    } else if (c == 0x29) {
      depth--;
      i++;
    } else {
      i++;
    }
  }
  return i;
}

/// Scans a balanced type expression from [startPos] up to `=`, or up to `,`/`)`
/// when [stopAtComma] is `true`.
int _scanTypeUntil(
  String source,
  int startPos,
  int limit, {
  required bool stopAtComma,
}) {
  var i = startPos;
  var angle = 0;
  var paren = 0;
  var brace = 0;
  var bracket = 0;
  while (i < limit) {
    final c = source.codeUnitAt(i);
    final atTop = angle == 0 && paren == 0 && brace == 0 && bracket == 0;
    if (atTop) {
      if (stopAtComma && (c == 0x2C || c == 0x29)) break;
      if (!stopAtComma && (c == 0x3D || c == 0x0A || c == 0x0D)) break;
    }
    switch (c) {
      case 0x3C: // <
        angle++;
      case 0x3E: // >
        if (angle > 0) angle--;
      case 0x28: // (
        paren++;
      case 0x29: // )
        if (paren > 0) paren--;
      case 0x7B: // {
        brace++;
      case 0x7D: // }
        if (brace > 0) brace--;
      case 0x5B: // [
        bracket++;
      case 0x5D: // ]
        if (bracket > 0) bracket--;
    }
    i++;
  }
  return i;
}

typedef _RuleHeaderMatch = ({
  int? angleStart,
  int? parenStart,
  int? parenEnd,
  int? colonPos,
  int assignPos,
});

_RuleHeaderMatch? _matchRuleHeader(String source, int index) {
  final len = source.length;
  var p = index;
  while (p < len && _isHws(source.codeUnitAt(p))) {
    p++;
  }

  int? angleStart;
  if (p < len && source.codeUnitAt(p) == 0x3C /* < */ ) {
    angleStart = p;
    final afterAngle = skipBalancedAngles(source, p);
    if (afterAngle <= p + 1 || source.codeUnitAt(afterAngle - 1) != 0x3E) {
      return null;
    }
    p = afterAngle;
    while (p < len && _isHws(source.codeUnitAt(p))) {
      p++;
    }
  }

  int? parenStart;
  int? parenEnd;
  if (p < len && source.codeUnitAt(p) == 0x28 /* ( */ ) {
    parenStart = p;
    final afterParen = _skipBalancedParens(source, p);
    if (afterParen <= p + 1 || source.codeUnitAt(afterParen - 1) != 0x29) {
      return null;
    }
    parenEnd = afterParen;
    p = afterParen;
    while (p < len && _isHws(source.codeUnitAt(p))) {
      p++;
    }
  }

  int? colonPos;
  if (p < len && source.codeUnitAt(p) == 0x3A /* : */ ) {
    colonPos = p;
    p++;
    p = _scanTypeUntil(source, p, len, stopAtComma: false);
    while (p < len && _isHws(source.codeUnitAt(p))) {
      p++;
    }
  }

  if (p < len && source.codeUnitAt(p) == 0x3D /* = */ ) {
    return (
      angleStart: angleStart,
      parenStart: parenStart,
      parenEnd: parenEnd,
      colonPos: colonPos,
      assignPos: p,
    );
  }
  return null;
}
