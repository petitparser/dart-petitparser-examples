/// Builds a collision-free name map from [items], sanitizing keys with
/// [sanitize] and appending `_2`, `_3`, … when a sanitized name is already
/// taken (including names in [reserved]).
Map<String, String> buildUniqueNameMap<T>(
  Iterable<T> items,
  String Function(T item) keyOf,
  String Function(String raw) sanitize, {
  Set<String> reserved = const {},
}) {
  final map = <String, String>{};
  final used = Set<String>.of(reserved);
  for (final item in items) {
    final key = keyOf(item);
    var candidate = sanitize(key);
    if (!used.add(candidate)) {
      var idx = 2;
      while (!used.add('${candidate}_$idx')) {
        idx++;
      }
      candidate = '${candidate}_$idx';
    }
    map[key] = candidate;
  }
  return map;
}

/// Converts kebab-case segments in [raw] to lowerCamelCase while preserving
/// leading underscores and replacing characters matching [nonIdentChars] with
/// underscores.
String kebabToLowerCamel(String raw, RegExp nonIdentChars) {
  var leadingUnderscores = 0;
  while (leadingUnderscores < raw.length &&
      raw.codeUnitAt(leadingUnderscores) == 0x5F) {
    leadingUnderscores++;
  }
  final prefix = raw.substring(0, leadingUnderscores);
  final body = raw.substring(leadingUnderscores);
  final parts = body.split('-');
  final camel = StringBuffer(prefix);
  for (var i = 0; i < parts.length; i++) {
    final part = parts[i].replaceAll(nonIdentChars, '_');
    if (part.isEmpty) continue;
    if (i > 0 && camel.length > leadingUnderscores) {
      camel
        ..write(part[0].toUpperCase())
        ..write(part.substring(1));
    } else {
      camel.write(part);
    }
  }
  return camel.toString();
}

/// Sanitizes [raw] into a PascalCase exporter class name, falling back to
/// [fallback] when empty, prefixing `G` for all-underscore or digit-leading
/// names, and replacing any name in [reserved] with `CustomGrammarDefinition`.
String sanitizeExporterClassName(
  String raw, {
  required RegExp nonIdentChars,
  required String fallback,
  Set<String> reserved = const {},
}) {
  final cleaned = raw.replaceAll(nonIdentChars, '');
  if (cleaned.isEmpty) return fallback;
  if (_underscoresOnly.hasMatch(cleaned)) return 'G$cleaned';
  final first = cleaned[0];
  final startsWithDigit =
      first.codeUnitAt(0) >= 0x30 && first.codeUnitAt(0) <= 0x39;
  final base = startsWithDigit
      ? 'G$cleaned'
      : first.toUpperCase() + cleaned.substring(1);
  return reserved.contains(base) ? 'CustomGrammarDefinition' : base;
}

final _underscoresOnly = RegExp(r'^_+$');

/// Escapes nested block-comment delimiters and collapses line breaks in [text]
/// so it can safely appear inside a single-line `/* ... */` comment.
String sanitizeBlockComment(String text) => text
    .replaceAll('/*', '/ *')
    .replaceAll('*/', '* /')
    .replaceAll('\r\n', ' ')
    .replaceAll('\n', ' ');
