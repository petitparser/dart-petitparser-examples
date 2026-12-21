/// Shared HTML/SVG and character-class escaping utilities for the Workbench.
library;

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
