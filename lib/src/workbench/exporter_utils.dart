import 'model.dart';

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

/// Formats a generic type parameter list with angle brackets, or returns `''`
/// when [raw] is null or blank.
String formatGenericParams(String? raw) {
  final trimmed = raw?.trim();
  if (trimmed == null || trimmed.isEmpty) return '';
  if (trimmed.startsWith('<') && trimmed.endsWith('>')) return trimmed;
  return '<$trimmed>';
}

/// Formats a foreign-language [ActionExpr] as a safe single-line block comment.
String formatForeignActionComment(
  String lang,
  ActionExpr action, {
  String Function(String line) sanitize = sanitizeBlockComment,
}) {
  final safeCode = sanitize(
    action.code.trim().replaceAll('\r\n', ' ').replaceAll('\n', ' '),
  );
  final desc = switch (action.kind) {
    ActionKind.map => '.map { $safeCode }',
    ActionKind.where =>
      action.message == null
          ? '.where { $safeCode }'
          : ".where({ $safeCode }, message: '${sanitize(action.message!)}')",
    ActionKind.cast => '.cast<$safeCode>()',
    ActionKind.castList => '.castList<$safeCode>()',
    ActionKind.constant => '.constant { $safeCode }',
    ActionKind.callCC => '.callCC { $safeCode }',
  };
  return '/* $lang $desc */';
}

/// Splits a raw `header` block into primary header lines (e.g. `library` or
/// `package`), secondary directive lines (e.g. `import` / `export`), and
/// trailing declarations.
void splitExporterHeader(
  String raw, {
  required RegExp primaryLine,
  required RegExp directiveLine,
  required List<String> primaries,
  required List<String> directives,
  required List<String> declarations,
  bool nestedBlockComments = false,
}) {
  final declLines = <String>[];
  final pendingComments = <String>[];
  var inHeader = true;
  var blockCommentDepth = 0;

  int blockCommentDelta(String line) {
    if (!nestedBlockComments) {
      var delta = 0;
      if (line.contains('/*')) delta++;
      if (line.contains('*/')) delta--;
      return delta;
    }
    var delta = 0;
    for (var i = 0; i + 1 < line.length; i++) {
      final c = line.codeUnitAt(i);
      final next = line.codeUnitAt(i + 1);
      if (c == 0x2F && next == 0x2A) {
        delta++;
        i++;
      } else if (c == 0x2A && next == 0x2F) {
        delta--;
        i++;
      }
    }
    return delta;
  }

  for (final line in raw.trim().split('\n')) {
    final trimmed = line.trim();
    if (inHeader) {
      if (blockCommentDepth > 0) {
        pendingComments.add(line);
        blockCommentDepth += blockCommentDelta(line);
        if (blockCommentDepth < 0) blockCommentDepth = 0;
        continue;
      }
      if (trimmed.isEmpty) {
        if (pendingComments.isNotEmpty) pendingComments.add(line);
        continue;
      }
      if (trimmed.startsWith('//')) {
        pendingComments.add(line);
        continue;
      }
      if (trimmed.startsWith('/*')) {
        pendingComments.add(line);
        blockCommentDepth = blockCommentDelta(line);
        if (blockCommentDepth < 0) blockCommentDepth = 0;
        continue;
      }
      if (primaryLine.hasMatch(line)) {
        pendingComments.clear();
        if (!primaries.contains(trimmed)) primaries.add(trimmed);
        continue;
      }
      if (directiveLine.hasMatch(line)) {
        pendingComments.clear();
        if (!directives.contains(trimmed)) directives.add(trimmed);
        continue;
      }
      inHeader = false;
      declLines.addAll(pendingComments);
      pendingComments.clear();
    }
    declLines.add(line);
  }
  final rest = declLines.join('\n').trim();
  if (rest.isNotEmpty) declarations.add(rest);
}
