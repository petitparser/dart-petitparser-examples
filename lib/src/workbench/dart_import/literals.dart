import '../../../dart.dart';
import '../escaping.dart';
import '../model.dart';

/// Decodes Dart escape sequences inside a non-raw [StringLiteralNode].
String decodeDartString(StringLiteralNode node) {
  if (node.isRaw) return node.value;
  final raw = node.value;
  if (!raw.contains(r'\')) return raw;
  final out = StringBuffer();
  var i = 0;
  while (i < raw.length) {
    final ch = raw.codeUnitAt(i++);
    if (ch != 0x5C || i >= raw.length) {
      out.writeCharCode(ch);
      continue;
    }
    final esc = raw.codeUnitAt(i++);
    switch (esc) {
      case 0x6E: // n
        out.write('\n');
      case 0x72: // r
        out.write('\r');
      case 0x74: // t
        out.write('\t');
      case 0x66: // f
        out.write('\f');
      case 0x62: // b
        out.write('\b');
      case 0x76: // v
        out.write('\v');
      case 0x78 when i + 2 <= raw.length: // \xHH
        final hex = int.tryParse(raw.substring(i, i + 2), radix: 16);
        if (hex != null) {
          out.writeCharCode(hex);
          i += 2;
        } else {
          out.writeCharCode(esc);
        }
      case 0x75 when i < raw.length && raw.codeUnitAt(i) == 0x7B: // \u{H...}
        final close = raw.indexOf('}', i + 1);
        if (close > i + 1) {
          final hex = int.tryParse(raw.substring(i + 1, close), radix: 16);
          if (hex != null) {
            out.writeCharCode(hex);
            i = close + 1;
            continue;
          }
        }
        out.writeCharCode(esc);
      case 0x75 when i + 4 <= raw.length: // \uHHHH
        final hex = int.tryParse(raw.substring(i, i + 4), radix: 16);
        if (hex != null) {
          out.writeCharCode(hex);
          i += 4;
        } else {
          out.writeCharCode(esc);
        }
      default:
        out.writeCharCode(esc);
    }
  }
  return out.toString();
}

/// Expands letters in a PetitParser `pattern(..., ignoreCase: true)` string
/// into both lower- and upper-case ranges/characters.
String expandPatternIgnoreCase(String pat) {
  if (pat.isEmpty) return pat;
  final out = StringBuffer();
  var i = 0;
  if (pat.startsWith('^') && pat.length > 1) {
    out.write('^');
    i = 1;
  }
  while (i < pat.length) {
    final start = pat.codeUnitAt(i);
    if (i + 2 < pat.length && pat.codeUnitAt(i + 1) == 0x2D) {
      final stop = pat.codeUnitAt(i + 2);
      out
        ..writeCharCode(start)
        ..write('-')
        ..writeCharCode(stop);
      if (start <= stop) {
        // Flip any ASCII lowercase or uppercase sub-range inside start..stop.
        final loStart = start > 0x61 ? start : 0x61;
        final loStop = stop < 0x7A ? stop : 0x7A;
        if (loStart <= loStop) {
          out
            ..writeCharCode(loStart - 32)
            ..write('-')
            ..writeCharCode(loStop - 32);
        }
        final upStart = start > 0x41 ? start : 0x41;
        final upStop = stop < 0x5A ? stop : 0x5A;
        if (upStart <= upStop) {
          out
            ..writeCharCode(upStart + 32)
            ..write('-')
            ..writeCharCode(upStop + 32);
        }
      }
      i += 3;
    } else {
      final ch = String.fromCharCode(start);
      out.write(ch);
      final lower = ch.toLowerCase();
      final upper = ch.toUpperCase();
      if (lower.length == 1 && lower != ch) out.write(lower);
      if (upper.length == 1 && upper != ch && upper != lower) out.write(upper);
      i++;
    }
  }
  return out.toString();
}

/// Expands each character in [chars] with its case-folded counterpart(s).
String expandCharsIgnoreCase(String chars) {
  final out = StringBuffer();
  final seen = <int>{};
  for (final rune in chars.runes) {
    final s = String.fromCharCode(rune);
    for (final variant in [s, s.toLowerCase(), s.toUpperCase()]) {
      if (variant.runes.length == 1) {
        final r = variant.runes.first;
        if (seen.add(r)) out.writeCharCode(r);
      }
    }
  }
  return out.toString();
}

/// Converts a PetitParser `pattern(...)` string (where `\` is literal) into a
/// Workbench PEG char-class body (where `\` escapes metacharacters).
String escapePatternForPeg(String pat) {
  if (pat == '^') return r'\^';
  final buffer = StringBuffer();
  for (var i = 0; i < pat.length; i++) {
    final code = pat.codeUnitAt(i);
    switch (code) {
      case 0x5C:
        buffer.write(r'\\');
      case 0x5D:
        buffer.write(r'\]');
      case 0x0A:
        buffer.write(r'\n');
      case 0x0D:
        buffer.write(r'\r');
      case 0x09:
        buffer.write(r'\t');
      case 0x0C:
        buffer.write(r'\f');
      case 0x08:
        buffer.write(r'\b');
      case 0x0B:
        buffer.write(r'\v');
      case 0x00:
        buffer.write(r'\0');
      default:
        if (code < 0x20 || (code >= 0x7F && code <= 0x9F)) {
          buffer.write('\\x${code.toRadixString(16).padLeft(2, '0')}');
        } else {
          buffer.writeCharCode(code);
        }
    }
  }
  return buffer.toString();
}

/// Builds a [GrammarExpr] for `anyOf(chars, ignoreCase: ..., unicode: ...)`.
GrammarExpr buildAnyOfExpr(
  String chars, {
  bool ignoreCase = false,
  bool unicode = false,
}) {
  if (chars.isEmpty) {
    return const FailureExpr('empty anyOf');
  }
  final effective = ignoreCase ? expandCharsIgnoreCase(chars) : chars;
  if (!unicode) {
    return CharClassExpr(escapeCharClassString(effective));
  }
  final bmpBuf = StringBuffer();
  final suppAlts = <GrammarExpr>[];
  for (final rune in effective.runes) {
    if (rune <= 0xFFFF) {
      bmpBuf.writeCharCode(rune);
    } else {
      suppAlts.add(StringLiteralExpr(String.fromCharCode(rune)));
    }
  }
  if (suppAlts.isEmpty) {
    return CharClassExpr(escapeCharClassString(bmpBuf.toString()));
  }
  final alts = <GrammarExpr>[
    if (bmpBuf.isNotEmpty)
      CharClassExpr(escapeCharClassString(bmpBuf.toString())),
    ...suppAlts,
  ];
  return alts.length == 1 ? alts.first : ChoiceExpr(alts);
}

/// Builds a [GrammarExpr] for `noneOf(chars, ignoreCase: ..., unicode: ...)`.
GrammarExpr buildNoneOfExpr(
  String chars, {
  bool ignoreCase = false,
  bool unicode = false,
}) {
  if (chars.isEmpty) {
    return const BuiltinCharExpr(BuiltinChar.any);
  }
  final effective = ignoreCase ? expandCharsIgnoreCase(chars) : chars;
  if (!unicode || effective.runes.every((r) => r <= 0xFFFF)) {
    return CharClassExpr('^${escapeCharClassString(effective)}');
  }
  final anyExcluded = buildAnyOfExpr(effective, unicode: true);
  return ModifierExpr(
    const BuiltinCharExpr(BuiltinChar.any),
    GrammarModifier.skip,
    before: LookaheadExpr(anyExcluded, positive: false),
  );
}

/// Builds a [GrammarExpr] for `range(start, stop, ignoreCase: ..., unicode: ...)`.
GrammarExpr buildRangeExpr(
  String start,
  String stop, {
  bool ignoreCase = false,
  bool unicode = false,
}) {
  if (start.isEmpty || stop.isEmpty) {
    return const BuiltinCharExpr(BuiltinChar.any);
  }
  final startRune = unicode ? start.runes.first : start.codeUnitAt(0);
  final stopRune = unicode ? stop.runes.first : stop.codeUnitAt(0);
  if (startRune > stopRune) {
    return FailureExpr('invalid range $startRune-$stopRune');
  }
  if (stopRune <= 0xFFFF) {
    final pat = StringBuffer()
      ..write(escapeCharClassCode(startRune))
      ..write('-')
      ..write(escapeCharClassCode(stopRune));
    if (ignoreCase) {
      final loStart = startRune > 0x61 ? startRune : 0x61;
      final loStop = stopRune < 0x7A ? stopRune : 0x7A;
      if (loStart <= loStop) {
        pat
          ..write(escapeCharClassCode(loStart - 32))
          ..write('-')
          ..write(escapeCharClassCode(loStop - 32));
      }
      final upStart = startRune > 0x41 ? startRune : 0x41;
      final upStop = stopRune < 0x5A ? stopRune : 0x5A;
      if (upStart <= upStop) {
        pat
          ..write(escapeCharClassCode(upStart + 32))
          ..write('-')
          ..write(escapeCharClassCode(upStop + 32));
      }
    }
    return CharClassExpr(pat.toString());
  }
  // Supplementary-plane Unicode range decomposed into exact UTF-16 surrogates.
  GrammarExpr unitRange(int lo, int hi) => lo == hi
      ? StringLiteralExpr(String.fromCharCode(lo))
      : CharClassExpr('${escapeCharClassCode(lo)}-${escapeCharClassCode(hi)}');

  final alts = <GrammarExpr>[];
  if (startRune <= 0xD7FF) {
    alts.add(unitRange(startRune, 0xD7FF));
  }
  if (startRune <= 0xFFFF) {
    final highStart = startRune > 0xE000 ? startRune : 0xE000;
    alts.add(unitRange(highStart, 0xFFFF));
  }
  final suppStart = startRune > 0x10000 ? startRune : 0x10000;
  final suppEnd = stopRune > 0x10FFFF ? 0x10FFFF : stopRune;
  if (suppStart <= suppEnd) {
    final startOff = suppStart - 0x10000;
    final endOff = suppEnd - 0x10000;
    final startHi = 0xD800 + (startOff >> 10);
    final startLo = 0xDC00 + (startOff & 0x3FF);
    final endHi = 0xD800 + (endOff >> 10);
    final endLo = 0xDC00 + (endOff & 0x3FF);
    if (startHi == endHi) {
      alts.add(
        SequenceExpr([unitRange(startHi, startHi), unitRange(startLo, endLo)]),
      );
    } else {
      final midStartHi = startLo == 0xDC00 ? startHi : startHi + 1;
      final midEndHi = endLo == 0xDFFF ? endHi : endHi - 1;
      if (startLo > 0xDC00) {
        alts.add(
          SequenceExpr([
            unitRange(startHi, startHi),
            unitRange(startLo, 0xDFFF),
          ]),
        );
      }
      if (midStartHi <= midEndHi) {
        alts.add(
          SequenceExpr([
            unitRange(midStartHi, midEndHi),
            const CharClassExpr(r'\udc00-\udfff'),
          ]),
        );
      }
      if (endLo < 0xDFFF) {
        alts.add(
          SequenceExpr([unitRange(endHi, endHi), unitRange(0xDC00, endLo)]),
        );
      }
    }
  }
  if (alts.isEmpty) {
    return FailureExpr('invalid range $startRune-$stopRune');
  }
  return alts.length == 1 ? alts.first : ChoiceExpr(alts);
}
