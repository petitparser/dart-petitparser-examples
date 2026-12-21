import 'compiler.dart';
import 'model.dart';

/// Exports a [GrammarModel] as idiomatic Dart 3 `GrammarDefinition` source code.
///
/// When [includeActions] is `true` (default) and [model] targets Dart (or has
/// no explicit language), `header`, `member`, rule/parameter types, generics,
/// and actions (`.map`, `.where`, `.cast`, `.castList`, `.constant`, `.callCC`)
/// are emitted as live Dart code. When [model] targets a different language,
/// foreign headers, members, and actions are emitted as comments so the
/// exported Dart remains compilable. Set [includeActions] to `false` to export
/// a pure recognizer without host-language actions or types.
String exportDartGrammar(
  GrammarModel model, {
  String? className,
  bool includeImports = true,
  bool includeActions = true,
  bool pruneUnusedPrivateMacros = false,
}) {
  final isDart = model.matchesLanguage('dart');
  final emitLiveActions = includeActions && isDart;
  final emitForeignComments = includeActions && !isDart;
  final foreignLang = model.language ?? 'foreign';

  final effectiveRules = pruneUnusedPrivateMacros
      ? _pruneUnusedPrivateMacros(model.rules)
      : model.rules;

  final resolvedClass = _sanitizeClassName(
    model.resolveClassName(overrideClassName: className),
  );
  final startType = emitLiveActions
      ? model.resolveStartType('dart', 'Object?')
      : 'Object?';
  final startName = model.effectiveStartRule;
  final hasRegularStartTarget =
      startName != null &&
      effectiveRules.any((r) => r.name == startName && r.parameters.isEmpty);
  final needsSyntheticStart = hasRegularStartTarget && startName != 'start';
  final nameMap = _buildDartNameMap(
    effectiveRules,
    reserveStart: needsSyntheticStart,
  );
  final ruleTypes = <String, String?>{
    for (final rule in effectiveRules)
      rule.name: emitLiveActions ? rule.type : null,
  };
  final buffer = StringBuffer();

  final headerLibraries = <String>[];
  final headerDirectives = <String>[];
  final headerDecls = <String>[];
  if (emitLiveActions) {
    for (final header in model.headers) {
      if (header.trim().isEmpty) continue;
      _splitDartHeader(header, headerLibraries, headerDirectives, headerDecls);
    }
  }

  final hasDefaultPetitImport = headerDirectives.any(
    (d) =>
        d.trim() == "import 'package:petitparser/petitparser.dart';" ||
        d.trim() == 'import "package:petitparser/petitparser.dart";',
  );

  for (final libDir in headerLibraries) {
    buffer.writeln(libDir);
    buffer.writeln();
  }

  if (includeImports || headerDirectives.isNotEmpty) {
    final ordered = <String>[
      ...headerDirectives,
      if (includeImports && !hasDefaultPetitImport)
        "import 'package:petitparser/petitparser.dart';",
    ]..sort(_compareDartDirectives);
    for (final dir in ordered) {
      buffer.writeln(dir);
    }
    buffer.writeln();
  }

  for (final decl in headerDecls) {
    buffer.writeln(decl);
    buffer.writeln();
  }

  if (emitForeignComments) {
    for (final header in model.headers) {
      final trimmed = header.trim();
      if (trimmed.isEmpty) continue;
      buffer.writeln('// $foreignLang header:');
      for (final line in trimmed.split('\n')) {
        buffer.writeln(line.isEmpty ? '//' : '// $line');
      }
      buffer.writeln();
    }
  }

  final grammarDoc = model.docComment;
  if (grammarDoc != null && grammarDoc.isNotEmpty) {
    for (final line in grammarDoc.split('\n')) {
      buffer.writeln(
        line.isEmpty ? '///' : '/// ${_sanitizeDartDocLine(line)}',
      );
    }
  }
  buffer.writeln(
    'class $resolvedClass extends GrammarDefinition<$startType> {',
  );

  var wroteBodySection = false;
  if (emitLiveActions) {
    for (final member in model.members) {
      if (member.trim().isEmpty) continue;
      if (wroteBodySection) buffer.writeln();
      for (final line in member.trimRight().split('\n')) {
        buffer.writeln(line.isEmpty ? '' : '  $line');
      }
      wroteBodySection = true;
    }
  } else if (emitForeignComments) {
    for (final member in model.members) {
      final trimmed = member.trim();
      if (trimmed.isEmpty) continue;
      if (wroteBodySection) buffer.writeln();
      buffer.writeln('  // $foreignLang member:');
      for (final line in trimmed.split('\n')) {
        buffer.writeln(line.isEmpty ? '  //' : '  // $line');
      }
      wroteBodySection = true;
    }
  }

  if (needsSyntheticStart) {
    if (wroteBodySection) buffer.writeln();
    final mappedStart =
        nameMap[startName] ?? _sanitizeDartIdentifier(startName);
    buffer.writeln('  @override');
    buffer.writeln('  Parser<$startType> start() => ref0($mappedStart);');
    wroteBodySection = true;
  }

  for (var i = 0; i < effectiveRules.length; i++) {
    final rule = effectiveRules[i];
    final dartName = nameMap[rule.name] ?? _sanitizeDartIdentifier(rule.name);
    if (wroteBodySection || i > 0) buffer.writeln();
    final doc = rule.docComment;
    if (doc != null && doc.isNotEmpty) {
      for (final line in doc.split('\n')) {
        buffer.writeln(
          line.isEmpty ? '  ///' : '  /// ${_sanitizeDartDocLine(line)}',
        );
      }
    }
    if (dartName == 'start' && rule.parameters.isEmpty) {
      buffer.writeln('  @override');
    }
    final retType = emitLiveActions ? (rule.type ?? 'Object?') : 'Object?';
    final generic = emitLiveActions ? _formatDartGeneric(rule.generic) : '';
    final paramMap = _buildDartParamMap(rule.parameterNames);
    final paramTypes = <String, String?>{
      for (final p in rule.parameters) p.name: emitLiveActions ? p.type : null,
    };
    final paramsSig = rule.parameters
        .map((p) {
          final pType = paramTypes[p.name] ?? 'Object?';
          return 'Parser<$pType> ${paramMap[p.name]}';
        })
        .join(', ');
    final exprCode = _emitExpr(
      rule.expression,
      paramMap: paramMap,
      paramTypes: paramTypes,
      ruleTypes: ruleTypes,
      nameMap: nameMap,
      emitLiveActions: emitLiveActions,
      emitForeignComments: emitForeignComments,
      foreignLang: foreignLang,
    );
    buffer.writeln(
      '  Parser<$retType> $dartName$generic($paramsSig) => $exprCode;',
    );
    wroteBodySection = true;
  }

  buffer.writeln('}');
  return buffer.toString();
}

int _compareDartDirectives(String a, String b) {
  int rank(String d) {
    if (d.startsWith('import ')) {
      if (d.contains("'dart:") || d.contains('"dart:')) return 0;
      if (d.contains("'package:") || d.contains('"package:')) return 1;
      return 2;
    }
    if (d.startsWith('export ')) return 3;
    return 4;
  }

  final r = rank(a).compareTo(rank(b));
  return r != 0 ? r : a.compareTo(b);
}

final _dartLibraryLine = RegExp(r'^\s*(?:library\b|part\s+of\b)[^;]*;\s*$');
final _dartDirectiveLine = RegExp(r'^\s*(?:import|export|part)\b[^;]*;\s*$');
final _nonIdentChars = RegExp(r'[^A-Za-z0-9_]');
final _singleParamLambda = RegExp(
  r'^\(\s*(?:(?:final|var)\s+)?(?:([A-Za-z_][A-Za-z0-9_<>?,\s]*?)\s+)?([A-Za-z_$][A-Za-z0-9_$]*)\s*\)\s*(?:=>|\{)',
);
final _recordDestructureLambda = RegExp(r'^\(\s*(?:(?:final|var)\s+)?\(');
final _listTypePrefix = RegExp(r'^(?:List|Iterable)(?:<|\b)');
final _listTearOff = RegExp(r'^List\.[A-Za-z_][A-Za-z0-9_]*$');

void _splitDartHeader(
  String raw,
  List<String> libraries,
  List<String> directives,
  List<String> declarations,
) {
  final lines = raw.trim().split('\n');
  final declLines = <String>[];
  final pendingComments = <String>[];
  var inDirectives = true;
  var inBlockComment = false;
  for (final line in lines) {
    final trimmed = line.trim();
    if (inDirectives) {
      if (inBlockComment) {
        pendingComments.add(line);
        if (trimmed.contains('*/')) inBlockComment = false;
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
        if (!trimmed.contains('*/')) inBlockComment = true;
        continue;
      }
      if (_dartLibraryLine.hasMatch(line)) {
        pendingComments.clear();
        if (!libraries.contains(trimmed)) {
          libraries.add(trimmed);
        }
        continue;
      }
      if (_dartDirectiveLine.hasMatch(line)) {
        pendingComments.clear();
        if (!directives.contains(trimmed)) {
          directives.add(trimmed);
        }
        continue;
      }
      inDirectives = false;
      declLines.addAll(pendingComments);
      pendingComments.clear();
    }
    declLines.add(line);
  }
  final rest = declLines.join('\n').trim();
  if (rest.isNotEmpty) {
    declarations.add(rest);
  }
}

const _dartReservedWords = <String>{
  'assert',
  'break',
  'case',
  'catch',
  'class',
  'const',
  'continue',
  'default',
  'do',
  'else',
  'enum',
  'extends',
  'false',
  'final',
  'finally',
  'for',
  'if',
  'in',
  'is',
  'new',
  'null',
  'rethrow',
  'return',
  'super',
  'switch',
  'this',
  'throw',
  'true',
  'try',
  'var',
  'void',
  'while',
  'with',
};

final _underscoresOnly = RegExp(r'^_+$');

List<GrammarRule> _pruneUnusedPrivateMacros(List<GrammarRule> rules) {
  final referenced = <String>{};
  void collectRefs(GrammarExpr expr) {
    if (expr is RefExpr) {
      referenced.add(expr.name);
      for (final arg in expr.arguments) {
        collectRefs(arg);
      }
    } else {
      for (final child in expr.childExpressions) {
        collectRefs(child);
      }
    }
  }

  for (final rule in rules) {
    collectRefs(rule.expression);
  }
  return [
    for (final rule in rules)
      if (!(rule.parameters.isNotEmpty &&
          rule.name.startsWith('_') &&
          !referenced.contains(rule.name)))
        rule,
  ];
}

Map<String, String> _buildDartNameMap(
  List<GrammarRule> rules, {
  bool reserveStart = false,
}) {
  final map = <String, String>{};
  final used = <String>{if (reserveStart) 'start'};
  for (final rule in rules) {
    var candidate = _sanitizeDartIdentifier(rule.name);
    if (!used.add(candidate)) {
      var idx = 2;
      while (!used.add('${candidate}_$idx')) {
        idx++;
      }
      candidate = '${candidate}_$idx';
    }
    map[rule.name] = candidate;
  }
  return map;
}

Map<String, String> _buildDartParamMap(List<String> paramNames) {
  final map = <String, String>{};
  final used = <String>{};
  for (final name in paramNames) {
    var candidate = _sanitizeDartIdentifier(name);
    if (!used.add(candidate)) {
      var idx = 2;
      while (!used.add('${candidate}_$idx')) {
        idx++;
      }
      candidate = '${candidate}_$idx';
    }
    map[name] = candidate;
  }
  return map;
}

String _sanitizeDartDocLine(String line) {
  // Escape square brackets outside inline backtick code spans to avoid
  // unresolved `comment_references` infos in exported Dartdoc.
  final out = StringBuffer();
  var inCode = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (ch == '`') {
      inCode = !inCode;
      out.write(ch);
    } else if (!inCode && (ch == '[' || ch == ']')) {
      out.write('\\$ch');
    } else {
      out.write(ch);
    }
  }
  return out.toString();
}

String _formatDartGeneric(String? raw) {
  final trimmed = raw?.trim();
  if (trimmed == null || trimmed.isEmpty) return '';
  if (trimmed.startsWith('<') && trimmed.endsWith('>')) return trimmed;
  return '<$trimmed>';
}

String _sanitizeDartIdentifier(String raw) {
  // Convert kebab-case segments to lowerCamelCase (e.g. `date-time` -> `dateTime`)
  // while keeping leading underscores for private rules.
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
    final part = parts[i].replaceAll(_nonIdentChars, '_');
    if (part.isEmpty) continue;
    if (i > 0 && camel.length > leadingUnderscores) {
      camel
        ..write(part[0].toUpperCase())
        ..write(part.substring(1));
    } else {
      camel.write(part);
    }
  }
  var cleaned = camel.toString();
  if (cleaned.isEmpty) return 'rule';
  final first = cleaned.codeUnitAt(0);
  if (first >= 0x30 && first <= 0x39) {
    cleaned = 'r_$cleaned';
  }
  if (_dartReservedWords.contains(cleaned)) {
    cleaned = '${cleaned}_rule';
  }
  return cleaned;
}

String _sanitizeClassName(String raw) {
  final cleaned = raw.replaceAll(_nonIdentChars, '');
  if (cleaned.isEmpty) return 'GrammarDefinitionImpl';
  if (_underscoresOnly.hasMatch(cleaned)) return 'G$cleaned';
  final first = cleaned[0];
  final startsWithDigit =
      first.codeUnitAt(0) >= 0x30 && first.codeUnitAt(0) <= 0x39;
  final base = startsWithDigit
      ? 'G$cleaned'
      : first.toUpperCase() + cleaned.substring(1);
  return base == 'GrammarDefinition' ? 'CustomGrammarDefinition' : base;
}

/// Infers `map` vs `map2`..`map9` arity from a Dart lambda expression string.
///
/// Returns `2..9` when [code] is a lambda with 2 to 9 positional parameters,
/// or `1` otherwise (single-argument lambdas, zero-argument lambdas, tear-offs,
/// or arbitrary expressions).
int inferDartLambdaArity(String code) {
  final s = code.trim();
  final len = s.length;
  if (len == 0) return 1;
  var i = 0;

  // Optional generic type parameter list `<T, U>` before `(...)`.
  if (s.codeUnitAt(i) == 0x3C /* < */ ) {
    var depth = 1;
    i++;
    while (i < len && depth > 0) {
      final c = s.codeUnitAt(i++);
      if (c == 0x3C) {
        depth++;
      } else if (c == 0x3E) {
        depth--;
      }
    }
    if (depth != 0) return 1;
    while (i < len && _isWs(s.codeUnitAt(i))) {
      i++;
    }
  }

  if (i >= len || s.codeUnitAt(i) != 0x28 /* ( */ ) return 1;
  final paramStart = i + 1;
  var parenDepth = 1;
  var angleDepth = 0;
  var bracketDepth = 0;
  var braceDepth = 0;
  var count = 0;
  var hasTokenInSlot = false;
  i++;

  while (i < len && parenDepth > 0) {
    final c = s.codeUnitAt(i);
    if (c == 0x72 /* r */ &&
        i + 1 < len &&
        (s.codeUnitAt(i + 1) == 0x27 || s.codeUnitAt(i + 1) == 0x22)) {
      hasTokenInSlot = true;
      i = _skipDartString(s, i + 1, isRaw: true);
      continue;
    }
    if (c == 0x27 || c == 0x22) {
      hasTokenInSlot = true;
      i = _skipDartString(s, i);
      continue;
    }
    if (c == 0x2F && i + 1 < len && s.codeUnitAt(i + 1) == 0x2F) {
      i += 2;
      while (i < len && s.codeUnitAt(i) != 0x0A && s.codeUnitAt(i) != 0x0D) {
        i++;
      }
      continue;
    }
    if (c == 0x2F && i + 1 < len && s.codeUnitAt(i + 1) == 0x2A) {
      i += 2;
      while (i + 1 < len &&
          !(s.codeUnitAt(i) == 0x2A && s.codeUnitAt(i + 1) == 0x2F)) {
        i++;
      }
      i = i + 1 < len ? i + 2 : len;
      continue;
    }
    if (c == 0x28) {
      parenDepth++;
      hasTokenInSlot = true;
    } else if (c == 0x29) {
      parenDepth--;
      if (parenDepth == 0) {
        if (hasTokenInSlot) count++;
        i++;
        break;
      }
    } else if (c == 0x3C) {
      angleDepth++;
      hasTokenInSlot = true;
    } else if (c == 0x3E) {
      if (angleDepth > 0) angleDepth--;
    } else if (c == 0x5B) {
      bracketDepth++;
      hasTokenInSlot = true;
    } else if (c == 0x5D) {
      if (bracketDepth > 0) bracketDepth--;
    } else if (c == 0x7B) {
      if (parenDepth == 1 &&
          angleDepth == 0 &&
          bracketDepth == 0 &&
          braceDepth == 0) {
        // Named parameter group `{...}` does not add positional arity.
        braceDepth++;
      } else {
        braceDepth++;
        hasTokenInSlot = true;
      }
    } else if (c == 0x7D) {
      if (braceDepth > 0) braceDepth--;
    } else if (c == 0x2C &&
        parenDepth == 1 &&
        angleDepth == 0 &&
        bracketDepth == 0 &&
        braceDepth == 0) {
      if (hasTokenInSlot) count++;
      hasTokenInSlot = false;
    } else if (!_isWs(c) &&
        !(parenDepth == 1 &&
            angleDepth == 0 &&
            bracketDepth == 0 &&
            braceDepth > 0)) {
      hasTokenInSlot = true;
    }
    i++;
  }

  if (parenDepth != 0 || paramStart > len) return 1;

  // Verify the parameter list is followed by optional `async`/`sync`/`*` and
  // `=>` or `{`.
  while (i < len && _isWs(s.codeUnitAt(i))) {
    i++;
  }
  if (s.startsWith('async', i) &&
      (i + 5 >= len || !_isIdentChar(s.codeUnitAt(i + 5)))) {
    i += 5;
    while (i < len && _isWs(s.codeUnitAt(i))) {
      i++;
    }
    if (i < len && s.codeUnitAt(i) == 0x2A /* * */ ) i++;
  } else if (s.startsWith('sync', i) &&
      (i + 4 >= len || !_isIdentChar(s.codeUnitAt(i + 4)))) {
    i += 4;
    while (i < len && _isWs(s.codeUnitAt(i))) {
      i++;
    }
    if (i < len && s.codeUnitAt(i) == 0x2A /* * */ ) i++;
  }
  while (i < len && _isWs(s.codeUnitAt(i))) {
    i++;
  }

  final isLambda =
      (i + 1 < len && s.codeUnitAt(i) == 0x3D && s.codeUnitAt(i + 1) == 0x3E) ||
      (i < len && s.codeUnitAt(i) == 0x7B);
  if (!isLambda) return 1;
  return count >= 2 && count <= 9 ? count : 1;
}

bool _isWs(int c) => c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D;

bool _isIdentChar(int c) =>
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A) ||
    (c >= 0x30 && c <= 0x39) ||
    c == 0x5F ||
    c == 0x24;

int _skipDartString(String s, int pos, {bool isRaw = false}) {
  final len = s.length;
  final q = s.codeUnitAt(pos);
  final isTriple =
      pos + 2 < len && s.codeUnitAt(pos + 1) == q && s.codeUnitAt(pos + 2) == q;
  var i = pos + (isTriple ? 3 : 1);
  while (i < len) {
    final c = s.codeUnitAt(i);
    if (!isRaw && c == 0x5C && i + 1 < len) {
      i += 2;
    } else if (isTriple) {
      if (c == q &&
          i + 2 < len &&
          s.codeUnitAt(i + 1) == q &&
          s.codeUnitAt(i + 2) == q) {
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

/// Returns the positional arity (`2..9`) of a Dart record type string such as
/// `(String, int)` or `null` when [type] is not a positional Dart record type.
int? _dartRecordTypeArity(String? type) {
  final s = type?.trim();
  if (s == null || s.length < 4 || !s.startsWith('(') || !s.endsWith(')')) {
    return null;
  }
  var paren = 0;
  var angle = 0;
  var brace = 0;
  var bracket = 0;
  var commas = 0;
  for (var i = 1; i < s.length - 1; i++) {
    final c = s.codeUnitAt(i);
    switch (c) {
      case 0x28:
        paren++;
      case 0x29:
        if (paren == 0) return null;
        paren--;
      case 0x3C:
        angle++;
      case 0x3E:
        if (angle > 0) angle--;
      case 0x7B:
        // Named record fields are not compatible with positional `.map2..map9`.
        if (paren == 0 && angle == 0 && brace == 0 && bracket == 0) return null;
        brace++;
      case 0x7D:
        if (brace > 0) brace--;
      case 0x5B:
        bracket++;
      case 0x5D:
        if (bracket > 0) bracket--;
      case 0x2C:
        if (paren == 0 && angle == 0 && brace == 0 && bracket == 0) {
          commas++;
        }
    }
  }
  if (paren != 0 || angle != 0 || brace != 0 || bracket != 0) return null;
  final arity = commas + 1;
  return arity >= 2 && arity <= 9 ? arity : null;
}

/// Whether [expr] statically produces a Dart `List` value (without needing
/// `.castList<Object?>()` before `.pick()` / `.permute()`).
bool _isDartListExpr(
  GrammarExpr expr, {
  required Map<String, String> paramMap,
  required Map<String, String?> paramTypes,
  required Map<String, String?> ruleTypes,
  required bool emitLiveActions,
}) {
  bool recurse(GrammarExpr e) => _isDartListExpr(
    e,
    paramMap: paramMap,
    paramTypes: paramTypes,
    ruleTypes: ruleTypes,
    emitLiveActions: emitLiveActions,
  );

  return switch (expr) {
    SequenceExpr(:final children) =>
      children.length == 1
          ? recurse(children.first)
          : children.length >= 2 && children.length <= 9
          ? true
          : children.length > 9,
    ChoiceExpr(:final children) =>
      children.isNotEmpty && children.every(recurse),
    RepeatExpr(:final asString) => !asString,
    PermuteExpr() => true,
    CommentExpr(:final child) => recurse(child),
    ModifierExpr(:final child, :final kind) => switch (kind) {
      GrammarModifier.trim ||
      GrammarModifier.end ||
      GrammarModifier.skip ||
      GrammarModifier.label => recurse(child),
      GrammarModifier.flatten || GrammarModifier.token => false,
    },
    ActionExpr(:final child, :final kind, :final code) =>
      !emitLiveActions || code.trim().isEmpty
          ? recurse(child)
          : kind == ActionKind.castList ||
                (kind == ActionKind.where && recurse(child)),
    RefExpr(:final name, :final arguments) => () {
      final type = arguments.isEmpty && paramMap.containsKey(name)
          ? paramTypes[name]
          : ruleTypes[name];
      if (type == null) return false;
      final trimmed = type.trim();
      return trimmed == 'List' || trimmed.startsWith('List<');
    }(),
    _ => false,
  };
}

/// Returns the Dart Record arity (`2..9`) statically produced by [expr] when
/// emitted with `listSequence: false`, or `null` if [expr] does not statically
/// produce a positional Dart Record (e.g., `List`-producing parsers like
/// [PermuteExpr], `> 9` sequences, or [RepeatExpr]).
int? _dartRecordArity(
  GrammarExpr expr, {
  required Map<String, String> paramMap,
  required Map<String, String?> paramTypes,
  required Map<String, String?> ruleTypes,
  required bool emitLiveActions,
}) {
  int? recurse(GrammarExpr e) => _dartRecordArity(
    e,
    paramMap: paramMap,
    paramTypes: paramTypes,
    ruleTypes: ruleTypes,
    emitLiveActions: emitLiveActions,
  );

  return switch (expr) {
    SequenceExpr(:final children) =>
      children.length == 1
          ? recurse(children.first)
          : (children.length >= 2 && children.length <= 9
                ? children.length
                : null),
    ChoiceExpr(:final children) => () {
      if (children.isEmpty) return null;
      final first = recurse(children.first);
      if (first == null) return null;
      for (var i = 1; i < children.length; i++) {
        if (recurse(children[i]) != first) return null;
      }
      return first;
    }(),
    CommentExpr(:final child) => recurse(child),
    ModifierExpr(:final child, :final kind) => switch (kind) {
      GrammarModifier.trim ||
      GrammarModifier.end ||
      GrammarModifier.skip ||
      GrammarModifier.label => recurse(child),
      GrammarModifier.flatten || GrammarModifier.token => null,
    },
    ActionExpr(:final child, :final kind, :final code) =>
      !emitLiveActions || kind == ActionKind.where
          ? recurse(child)
          : (kind == ActionKind.cast ? _dartRecordTypeArity(code) : null),
    RefExpr(:final name, :final arguments) when emitLiveActions =>
      arguments.isEmpty && paramMap.containsKey(name)
          ? _dartRecordTypeArity(paramTypes[name])
          : _dartRecordTypeArity(ruleTypes[name]),
    _ => null,
  };
}

/// Returns `true` when a single-argument Dart `.map` callback [code] expects
/// a `List` value rather than a Dart Record.
bool _dartActionExpectsList(String code) {
  final s = code.trim();
  if (s.isEmpty) return false;
  if (_listTearOff.hasMatch(s)) return true;
  if (_recordDestructureLambda.hasMatch(s)) return false;
  final m = _singleParamLambda.firstMatch(s);
  if (m == null) return false;
  final paramType = m.group(1)?.trim();
  if (paramType != null && _listTypePrefix.hasMatch(paramType)) {
    return true;
  }
  final paramName = m.group(2)!;
  final body = s.substring(m.end);
  if (RegExp('${RegExp.escape(paramName)}\\.\\\$[1-9]\\b').hasMatch(body)) {
    return false;
  }
  if (body.contains('$paramName[')) return true;
  const listMembers = <String>[
    '.first',
    '.last',
    '.length',
    '.join(',
    '.where(',
    '.whereType<',
    '.map(',
    '.cast<',
    '.expand(',
    '.fold(',
    '.fold<',
    '.reduce(',
    '.sublist(',
    '.skip(',
    '.take(',
    '.reversed',
    '.isEmpty',
    '.isNotEmpty',
    '.indexed',
  ];
  for (final member in listMembers) {
    if (body.contains('$paramName$member')) return true;
  }
  return false;
}

String _formatForeignActionComment(String lang, ActionExpr action) {
  final safeCode = _sanitizeBlockComment(action.code.trim());
  final desc = switch (action.kind) {
    ActionKind.map => '.map { $safeCode }',
    ActionKind.where =>
      action.message == null
          ? '.where { $safeCode }'
          : ".where({ $safeCode }, message: '${_sanitizeBlockComment(action.message!)}')",
    ActionKind.cast => '.cast<$safeCode>()',
    ActionKind.castList => '.castList<$safeCode>()',
    ActionKind.constant => '.constant { $safeCode }',
    ActionKind.callCC => '.callCC { $safeCode }',
  };
  return '/* $lang $desc */';
}

String _sanitizeBlockComment(String text) => text
    .replaceAll('/*', '/ *')
    .replaceAll('*/', '* /')
    .replaceAll('\r\n', ' ')
    .replaceAll('\n', ' ');

String _emitExpr(
  GrammarExpr expr, {
  required Map<String, String> paramMap,
  required Map<String, String?> paramTypes,
  required Map<String, String?> ruleTypes,
  required Map<String, String> nameMap,
  required bool emitLiveActions,
  required bool emitForeignComments,
  required String foreignLang,
  bool listSequence = false,
}) {
  String sub(GrammarExpr e, {bool listSeq = false}) => _emitExpr(
    e,
    paramMap: paramMap,
    paramTypes: paramTypes,
    ruleTypes: ruleTypes,
    nameMap: nameMap,
    emitLiveActions: emitLiveActions,
    emitForeignComments: emitForeignComments,
    foreignLang: foreignLang,
    listSequence: listSeq,
  );

  switch (expr) {
    case RefExpr(:final name, :final arguments):
      if (arguments.isEmpty && paramMap.containsKey(name)) {
        return paramMap[name]!;
      }
      final dartName = nameMap[name] ?? _sanitizeDartIdentifier(name);
      if (arguments.isEmpty) {
        return 'ref0($dartName)';
      }
      final args = arguments.map(sub).join(', ');
      if (arguments.length <= 9) {
        return 'ref${arguments.length}($dartName, $args)';
      }
      return 'ref0(() => $dartName($args))';

    case StringLiteralExpr(:final value, :final ignoreCase):
      final escaped = _escapeDartString(value);
      if (value.length == 1) {
        return ignoreCase
            ? "char('$escaped', ignoreCase: true)"
            : "char('$escaped')";
      }
      return ignoreCase
          ? "string('$escaped', ignoreCase: true)"
          : "string('$escaped')";

    case CharClassExpr(:final pattern):
      try {
        final normalized = normalizeCharClassPattern(pattern);
        if (normalized == null) return "char('^')";
        return "pattern('${_escapeDartString(normalized)}')";
      } on FormatException {
        return "pattern('${_escapeDartString(pattern)}')";
      }

    case BuiltinCharExpr(:final kind):
      return switch (kind) {
        BuiltinChar.any => 'any()',
        BuiltinChar.digit => 'digit()',
        BuiltinChar.letter => 'letter()',
        BuiltinChar.word => 'word()',
        BuiltinChar.whitespace => 'whitespace()',
        BuiltinChar.uppercase => 'uppercase()',
        BuiltinChar.lowercase => 'lowercase()',
        BuiltinChar.newline => 'newline()',
        BuiltinChar.eof => 'endOfInput()',
        BuiltinChar.epsilon => 'epsilon()',
        BuiltinChar.position => 'position()',
      };

    case FailureExpr(:final message):
      return "failure(message: '${_escapeDartString(message)}')";

    case SequenceExpr(:final children):
      final items = children.map(sub).toList();
      if (items.isEmpty) return 'epsilon()';
      if (items.length == 1) return items.first;
      if (!listSequence && items.length <= 9) {
        return 'seq${items.length}(${items.join(', ')})';
      }
      return '[${items.join(', ')}].toSequenceParser()';

    case ChoiceExpr(:final children):
      final items = children.map((c) => sub(c, listSeq: listSequence)).toList();
      if (items.isEmpty) return "failure(message: 'empty choice')";
      if (items.length == 1) return items.first;
      return '[${items.join(', ')}].toChoiceParser()';

    case RepeatExpr(
      :final child,
      :final min,
      :final max,
      :final mode,
      :final limit,
      :final asString,
      :final message,
    ):
      final inner = sub(child);
      if (asString && mode == RepeatMode.possessive) {
        final msgArg = message == null
            ? ''
            : "message: '${_escapeDartString(message)}'";
        final trailingMsg = msgArg.isEmpty ? '' : ', $msgArg';
        return switch ((min, max)) {
          (0, null) => '$inner.starString($msgArg)',
          (1, null) => '$inner.plusString($msgArg)',
          (final n, final m) when n == m =>
            '$inner.timesString($n$trailingMsg)',
          (final n, null) => '$inner.repeatString($n, unbounded$trailingMsg)',
          (final n, final m) => '$inner.repeatString($n, $m$trailingMsg)',
        };
      }
      String repeated;
      if (mode == RepeatMode.possessive) {
        repeated = switch ((min, max)) {
          (0, null) => '$inner.star()',
          (1, null) => '$inner.plus()',
          (final n, final m) when n == m => '$inner.times($n)',
          (final n, null) => '$inner.repeat($n, unbounded)',
          (final n, final m) => '$inner.repeat($n, $m)',
        };
      } else {
        final limitCode = limit == null ? 'endOfInput()' : sub(limit);
        final suffix = mode == RepeatMode.greedy ? 'Greedy' : 'Lazy';
        repeated = switch ((min, max)) {
          (0, null) => '$inner.star$suffix($limitCode)',
          (1, null) => '$inner.plus$suffix($limitCode)',
          (final n, null) => '$inner.repeat$suffix($limitCode, $n, unbounded)',
          (final n, final m) => '$inner.repeat$suffix($limitCode, $n, $m)',
        };
      }
      if (asString) {
        return message == null
            ? '$repeated.flatten()'
            : "$repeated.flatten(message: '${_escapeDartString(message)}')";
      }
      return repeated;

    case SeparatedExpr(
      :final element,
      :final separator,
      :final min,
      :final max,
    ):
      final elem = sub(element);
      final sep = sub(separator);
      if (min == 0 && max == null) return '$elem.starSeparated($sep)';
      if (min == 1 && max == null) return '$elem.plusSeparated($sep)';
      final maxCode = max?.toString() ?? 'unbounded';
      return '$elem.repeatSeparated($sep, $min, $maxCode)';

    case OptionalExpr(:final child):
      return '${sub(child)}.optional()';

    case LookaheadExpr(:final child, :final positive):
      final inner = sub(child);
      return positive ? '$inner.and()' : '$inner.not()';

    case ModifierExpr(
      :final child,
      :final kind,
      :final before,
      :final after,
      :final label,
      :final message,
    ):
      final preservesList =
          listSequence &&
          switch (kind) {
            GrammarModifier.trim ||
            GrammarModifier.end ||
            GrammarModifier.skip ||
            GrammarModifier.label => true,
            GrammarModifier.flatten || GrammarModifier.token => false,
          };
      final inner = sub(child, listSeq: preservesList);
      return switch (kind) {
        GrammarModifier.trim => () {
          if (before == null && after == null) return '$inner.trim()';
          if (before == null && after != null) {
            return '$inner.trim(null, ${sub(after)})';
          }
          if (before != null && (after == null || before == after)) {
            return '$inner.trim(${sub(before)})';
          }
          return '$inner.trim(${sub(before!)}, ${sub(after!)})';
        }(),
        GrammarModifier.flatten =>
          message == null
              ? '$inner.flatten()'
              : "$inner.flatten(message: '${_escapeDartString(message)}')",
        GrammarModifier.token => '$inner.token()',
        GrammarModifier.end =>
          message == null
              ? '$inner.end()'
              : "$inner.end(message: '${_escapeDartString(message)}')",
        GrammarModifier.skip => () {
          final args = [
            if (before != null) 'before: ${sub(before)}',
            if (after != null) 'after: ${sub(after)}',
          ];
          return '$inner.skip(${args.join(', ')})';
        }(),
        GrammarModifier.label =>
          label == null
              ? inner
              : "$inner.labeled('${_escapeDartString(label)}')",
      };

    case PickExpr(:final child, :final index):
      final inner = sub(child, listSeq: true);
      final isList = _isDartListExpr(
        child,
        paramMap: paramMap,
        paramTypes: paramTypes,
        ruleTypes: ruleTypes,
        emitLiveActions: emitLiveActions,
      );
      return isList
          ? '$inner.pick($index)'
          : '$inner.castList<Object?>().pick($index)';

    case PermuteExpr(:final child, :final indexes):
      final inner = sub(child, listSeq: true);
      final isList = _isDartListExpr(
        child,
        paramMap: paramMap,
        paramTypes: paramTypes,
        ruleTypes: ruleTypes,
        emitLiveActions: emitLiveActions,
      );
      return isList
          ? '$inner.permute(const [${indexes.join(', ')}])'
          : '$inner.castList<Object?>().permute(const [${indexes.join(', ')}])';

    case CommentExpr(:final child, :final comment):
      final safe = comment.replaceAll('/*', '/ *').replaceAll('*/', '* /');
      return '/* $safe */ ${sub(child, listSeq: listSequence)}';

    case ActionExpr(
      :final child,
      :final kind,
      :final code,
      :final arity,
      :final message,
    ):
      if (!emitLiveActions) {
        final inner = sub(child, listSeq: listSequence);
        if (emitForeignComments && code.trim().isNotEmpty) {
          return '$inner ${_formatForeignActionComment(foreignLang, expr)}';
        }
        return inner;
      }
      final trimmed = code.trim();
      if (trimmed.isEmpty) {
        return sub(child, listSeq: listSequence);
      }
      if (kind == ActionKind.map) {
        final effectiveArity = arity ?? inferDartLambdaArity(trimmed);
        final recordArity = _dartRecordArity(
          child,
          paramMap: paramMap,
          paramTypes: paramTypes,
          ruleTypes: ruleTypes,
          emitLiveActions: emitLiveActions,
        );
        if (effectiveArity >= 2 &&
            effectiveArity <= 9 &&
            recordArity == effectiveArity) {
          final inner = sub(child);
          return '$inner.map$effectiveArity($trimmed)';
        }
        final needsList = _dartActionExpectsList(trimmed);
        final inner = sub(child, listSeq: needsList);
        return '$inner.map($trimmed)';
      }
      final childListSeq =
          kind == ActionKind.castList ||
          (kind == ActionKind.where &&
              (listSequence || _dartActionExpectsList(trimmed)));
      final inner = sub(child, listSeq: childListSeq);
      return switch (kind) {
        ActionKind.map => throw StateError('unreachable'),
        ActionKind.where =>
          message == null
              ? '$inner.where($trimmed)'
              : "$inner.where($trimmed, message: '${_escapeDartString(message)}')",
        ActionKind.cast => '$inner.cast<$trimmed>()',
        ActionKind.castList => '$inner.castList<$trimmed>()',
        ActionKind.constant => '$inner.constant($trimmed)',
        ActionKind.callCC => '$inner.callCC($trimmed)',
      };
  }
}

String _escapeDartString(String value) {
  final buffer = StringBuffer();
  for (final code in value.codeUnits) {
    switch (code) {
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
      case 0x24: // $
        buffer.write(r'\$');
      case 0x27: // '
        buffer.write(r"\'");
      case 0x5C: // \
        buffer.write(r'\\');
      default:
        if (code < 0x20 || (code >= 0x7F && code <= 0x9F)) {
          buffer.write(r'\x');
          buffer.write(code.toRadixString(16).padLeft(2, '0'));
        } else if (code >= 0xD800 && code <= 0xDFFF || code >= 0xFFFE) {
          buffer.write(r'\u');
          buffer.write(code.toRadixString(16).padLeft(4, '0'));
        } else {
          buffer.writeCharCode(code);
        }
    }
  }
  return buffer.toString();
}
