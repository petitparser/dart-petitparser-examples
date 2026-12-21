/// Shared HTML/SVG and character-class escaping utilities for the Workbench.
library;

import 'model.dart';

/// Escapes HTML text content (`&`, `<`, `>`), preserving exact character count
/// for 1:1 transparent textarea highlight overlays.
String escapeHtmlText(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

/// Escapes a single UTF-16 code unit for HTML text content.
String escapeHtmlCodeUnit(int code) => switch (code) {
  0x26 => '&amp;',
  0x3C => '&lt;',
  0x3E => '&gt;',
  _ => String.fromCharCode(code),
};

/// Escapes text for HTML/SVG attribute values (`&`, `<`, `>`, `"`, `'`).
String escapeHtmlAttr(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

/// Escapes a single code unit for inclusion inside a Workbench PEG character
/// class (`[...]`).
String escapeCharClassCode(int code) => switch (code) {
  0x0A => r'\n',
  0x0D => r'\r',
  0x09 => r'\t',
  0x0C => r'\f',
  0x08 => r'\b',
  0x0B => r'\v',
  0x5C => r'\\',
  0x5D => r'\]',
  0x2D => r'\-',
  0x5E => r'\^',
  _ when code < 0x20 || (code >= 0x7F && code <= 0xFF) =>
    '\\x${code.toRadixString(16).padLeft(2, '0')}',
  _ when code > 0xFF => '\\u${code.toRadixString(16).padLeft(4, '0')}',
  _ => String.fromCharCode(code),
};

/// Escapes all characters in [chars] as literal members of a Workbench PEG
/// character class (`[...]`).
String escapeCharClassString(String chars) {
  final buffer = StringBuffer();
  for (final code in chars.codeUnits) {
    buffer.write(escapeCharClassCode(code));
  }
  return buffer.toString();
}

GrammarExpr _unitRange(int lo, int hi) => lo == hi
    ? StringLiteralExpr(String.fromCharCode(lo))
    : CharClassExpr('${escapeCharClassCode(lo)}-${escapeCharClassCode(hi)}');

/// Builds a [GrammarExpr] matching Unicode scalar values in `[start, end]`,
/// decomposing supplementary-plane ranges into exact UTF-16 surrogate pairs.
GrammarExpr buildUnicodeRangeExpr(
  int start,
  int end, {
  String label = 'range',
}) {
  if (start > end) {
    return FailureExpr('invalid $label $start-$end');
  }
  if (end <= 0xFFFF) {
    return CharClassExpr(
      '${escapeCharClassCode(start)}-${escapeCharClassCode(end)}',
    );
  }
  final alts = <GrammarExpr>[];
  if (start <= 0xD7FF) {
    alts.add(_unitRange(start, 0xD7FF));
  }
  if (start <= 0xFFFF) {
    final highBmpStart = start > 0xE000 ? start : 0xE000;
    alts.add(_unitRange(highBmpStart, 0xFFFF));
  }
  final suppStart = start > 0x10000 ? start : 0x10000;
  final suppEnd = end > 0x10FFFF ? 0x10FFFF : end;
  if (suppStart <= suppEnd) {
    final startOffset = suppStart - 0x10000;
    final endOffset = suppEnd - 0x10000;
    final startHi = 0xD800 + (startOffset >> 10);
    final startLo = 0xDC00 + (startOffset & 0x3FF);
    final endHi = 0xD800 + (endOffset >> 10);
    final endLo = 0xDC00 + (endOffset & 0x3FF);
    if (startHi == endHi) {
      alts.add(
        SequenceExpr([
          _unitRange(startHi, startHi),
          _unitRange(startLo, endLo),
        ]),
      );
    } else {
      final midStartHi = startLo == 0xDC00 ? startHi : startHi + 1;
      final midEndHi = endLo == 0xDFFF ? endHi : endHi - 1;
      if (startLo > 0xDC00) {
        alts.add(
          SequenceExpr([
            _unitRange(startHi, startHi),
            _unitRange(startLo, 0xDFFF),
          ]),
        );
      }
      if (midStartHi <= midEndHi) {
        alts.add(
          SequenceExpr([
            _unitRange(midStartHi, midEndHi),
            const CharClassExpr(r'\udc00-\udfff'),
          ]),
        );
      }
      if (endLo < 0xDFFF) {
        alts.add(
          SequenceExpr([_unitRange(endHi, endHi), _unitRange(0xDC00, endLo)]),
        );
      }
    }
  }
  if (alts.isEmpty) {
    return FailureExpr('invalid $label $start-$end');
  }
  return alts.length == 1 ? alts.first : ChoiceExpr(alts);
}
