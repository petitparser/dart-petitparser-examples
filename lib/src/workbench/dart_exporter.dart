import 'compiler.dart';
import 'model.dart';

/// Exports a [GrammarModel] as idiomatic Dart 3 `GrammarDefinition` source code.
///
/// When [includeActions] is `true` (default), Dart-targeted `@header`,
/// `@member`, rule/parameter `@type`, `@generic`, and host-language actions
/// (`@map`, `@where`, `@cast`, `@castList`, `@constant`, `@callCC`) are emitted
/// as live Dart code. Set [includeActions] to `false` to export a pure
/// recognizer without host-language actions or types.
String exportDartGrammar(
  GrammarModel model, {
  String? className,
  bool includeImports = true,
  bool includeActions = true,
}) {
  final resolvedClass = _sanitizeClassName(
    model.resolveClassName('dart', overrideClassName: className),
  );
  final startType = includeActions
      ? model.resolveStartType('dart', 'Object?')
      : 'Object?';
  final nameMap = _buildDartNameMap(model.rules);
  final buffer = StringBuffer();

  final headerLibraries = <String>[];
  final headerDirectives = <String>[];
  final headerDecls = <String>[];
  if (includeActions) {
    for (final header in model.headers) {
      final resolved = header.resolve(
        'dart',
        defaultLanguage: model.defaultLanguage,
      );
      if (resolved == null || resolved.trim().isEmpty) continue;
      _splitDartHeader(
        resolved,
        headerLibraries,
        headerDirectives,
        headerDecls,
      );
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

  final grammarDoc = model.docComment;
  if (grammarDoc != null && grammarDoc.isNotEmpty) {
    for (final line in grammarDoc.split('\n')) {
      buffer.writeln(line.isEmpty ? '///' : '/// $line');
    }
  }
  buffer.writeln(
    'class $resolvedClass extends GrammarDefinition<$startType> {',
  );

  var wroteBodySection = false;
  if (includeActions) {
    for (final member in model.members) {
      final resolved = member.resolve(
        'dart',
        defaultLanguage: model.defaultLanguage,
      );
      if (resolved == null || resolved.trim().isEmpty) continue;
      if (wroteBodySection) buffer.writeln();
      for (final line in resolved.trimRight().split('\n')) {
        buffer.writeln(line.isEmpty ? '' : '  $line');
      }
      wroteBodySection = true;
    }
  }

  final startName = model.effectiveStartRule;
  final hasStartRule = model.ruleByName('start') != null;
  if (!hasStartRule && startName != null) {
    if (wroteBodySection) buffer.writeln();
    final mappedStart =
        nameMap[startName] ?? _sanitizeDartIdentifier(startName);
    buffer.writeln('  @override');
    buffer.writeln('  Parser<$startType> start() => ref0($mappedStart);');
    wroteBodySection = true;
  }

  final paramRules = {
    for (final rule in model.rules) rule.name: rule.parameters.length,
  };

  for (var i = 0; i < model.rules.length; i++) {
    final rule = model.rules[i];
    final dartName = nameMap[rule.name] ?? _sanitizeDartIdentifier(rule.name);
    if (wroteBodySection || i > 0) buffer.writeln();
    final doc = rule.docComment;
    if (doc != null && doc.isNotEmpty) {
      for (final line in doc.split('\n')) {
        buffer.writeln(line.isEmpty ? '  ///' : '  /// $line');
      }
    }
    if (dartName == 'start' && rule.parameters.isEmpty) {
      buffer.writeln('  @override');
    }
    final retType = includeActions
        ? (rule.type?.resolve('dart', defaultLanguage: model.defaultLanguage) ??
              'Object?')
        : 'Object?';
    final generic = includeActions
        ? _formatDartGeneric(
            rule.generic?.resolve(
              'dart',
              defaultLanguage: model.defaultLanguage,
            ),
          )
        : '';
    final paramMap = {
      for (final p in rule.parameters) p.name: _sanitizeDartIdentifier(p.name),
    };
    final paramsSig = rule.parameters
        .map((p) {
          final pType = includeActions
              ? (p.type?.resolve(
                      'dart',
                      defaultLanguage: model.defaultLanguage,
                    ) ??
                    'Object?')
              : 'Object?';
          return 'Parser<$pType> ${paramMap[p.name]}';
        })
        .join(', ');
    final exprCode = _emitExpr(
      rule.expression,
      paramMap: paramMap,
      nameMap: nameMap,
      paramArity: paramRules,
      defaultLanguage: model.defaultLanguage,
      includeActions: includeActions,
    );
    final genericSuffix = generic;
    buffer.writeln(
      '  Parser<$retType> $dartName$genericSuffix($paramsSig) => $exprCode;',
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

void _splitDartHeader(
  String raw,
  List<String> libraries,
  List<String> directives,
  List<String> declarations,
) {
  final lines = raw.trim().split('\n');
  final declLines = <String>[];
  var inDirectives = true;
  for (final line in lines) {
    final trimmed = line.trim();
    if (inDirectives && trimmed.isEmpty) continue;
    if (inDirectives && _dartLibraryLine.hasMatch(line)) {
      if (!libraries.contains(trimmed)) {
        libraries.add(trimmed);
      }
    } else if (inDirectives && _dartDirectiveLine.hasMatch(line)) {
      if (!directives.contains(trimmed)) {
        directives.add(trimmed);
      }
    } else {
      inDirectives = false;
      declLines.add(line);
    }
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

Map<String, String> _buildDartNameMap(List<GrammarRule> rules) {
  final map = <String, String>{};
  final used = <String>{};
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

String _formatDartGeneric(String? raw) {
  final trimmed = raw?.trim();
  if (trimmed == null || trimmed.isEmpty) return '';
  if (trimmed.startsWith('<') && trimmed.endsWith('>')) return trimmed;
  return '<$trimmed>';
}

String _sanitizeDartIdentifier(String raw) {
  var cleaned = raw
      .replaceAll('-', '_')
      .replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_');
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
  final cleaned = raw.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '');
  if (cleaned.isEmpty) return 'GrammarDefinitionImpl';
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

String _emitExpr(
  GrammarExpr expr, {
  required Map<String, String> paramMap,
  required Map<String, String> nameMap,
  required Map<String, int> paramArity,
  required String? defaultLanguage,
  required bool includeActions,
  bool listSequence = false,
}) {
  String sub(GrammarExpr e, {bool listSeq = false}) => _emitExpr(
    e,
    paramMap: paramMap,
    nameMap: nameMap,
    paramArity: paramArity,
    defaultLanguage: defaultLanguage,
    includeActions: includeActions,
    listSequence: listSeq,
  );

  switch (expr) {
    case RefExpr(:final name, :final arguments):
      if (arguments.isEmpty && paramMap.containsKey(name)) {
        return paramMap[name]!;
      }
      final dartName = nameMap[name] ?? _sanitizeDartIdentifier(name);
      final refFn = 'ref${arguments.length}';
      if (arguments.isEmpty) {
        return '$refFn($dartName)';
      }
      final args = arguments.map(sub).join(', ');
      return '$refFn($dartName, $args)';

    case StringLiteralExpr(:final value, :final ignoreCase):
      final escaped = _escapeDartString(value);
      if (value.length == 1 && !ignoreCase) {
        return "char('$escaped')";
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
    ):
      final inner = sub(child);
      if (mode == RepeatMode.possessive) {
        return switch ((min, max)) {
          (0, null) => '$inner.star()',
          (1, null) => '$inner.plus()',
          (final n, final m) when n == m => '$inner.times($n)',
          (final n, null) => '$inner.repeat($n, unbounded)',
          (final n, final m) => '$inner.repeat($n, $m)',
        };
      }
      final limitCode = limit == null ? 'endOfInput()' : sub(limit);
      final suffix = mode == RepeatMode.greedy ? 'Greedy' : 'Lazy';
      return switch ((min, max)) {
        (0, null) => '$inner.star$suffix($limitCode)',
        (1, null) => '$inner.plus$suffix($limitCode)',
        (final n, null) => '$inner.repeat$suffix($limitCode, $n, unbounded)',
        (final n, final m) => '$inner.repeat$suffix($limitCode, $n, $m)',
      };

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
      return '${sub(child, listSeq: true)}.pick($index)';

    case PermuteExpr(:final child, :final indexes):
      return '${sub(child, listSeq: true)}.permute(const [${indexes.join(', ')}])';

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
      final resolved = includeActions
          ? code.resolve('dart', defaultLanguage: defaultLanguage)
          : null;
      if (resolved == null) {
        return sub(child, listSeq: listSequence);
      }
      final childListSeq =
          kind == ActionKind.castList ||
          (listSequence && kind == ActionKind.where);
      final inner = sub(child, listSeq: childListSeq);
      return switch (kind) {
        ActionKind.map => () {
          final effectiveArity = arity ?? inferDartLambdaArity(resolved);
          return effectiveArity >= 2 && effectiveArity <= 9
              ? '$inner.map$effectiveArity($resolved)'
              : '$inner.map($resolved)';
        }(),
        ActionKind.where =>
          message == null
              ? '$inner.where($resolved)'
              : "$inner.where($resolved, message: '${_escapeDartString(message)}')",
        ActionKind.cast => '$inner.cast<$resolved>()',
        ActionKind.castList => '$inner.castList<$resolved>()',
        ActionKind.constant => '$inner.constant($resolved)',
        ActionKind.callCC => '$inner.callCC($resolved)',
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
