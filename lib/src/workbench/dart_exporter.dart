import 'compiler.dart';
import 'model.dart';

/// Exports a [GrammarModel] as idiomatic Dart 3 `GrammarDefinition` source code.
///
/// When [preserveActionComments] is `true`, stripped semantic actions recorded
/// on [ActionExpr] nodes are re-emitted as comments above their rule.
String exportDartGrammar(
  GrammarModel model, {
  String? className,
  bool includeImports = true,
  bool preserveActionComments = true,
}) {
  final resolvedClass = _sanitizeClassName(
    className ?? '${model.name}Definition',
  );
  final nameMap = _buildDartNameMap(model.rules);
  final buffer = StringBuffer();
  if (includeImports) {
    buffer.writeln("import 'package:petitparser/petitparser.dart';");
    buffer.writeln();
  }
  buffer.writeln('class $resolvedClass extends GrammarDefinition<Object?> {');

  final startName = model.effectiveStartRule;
  final hasStartRule = model.ruleByName('start') != null;
  if (!hasStartRule && startName != null) {
    final mappedStart =
        nameMap[startName] ?? _sanitizeDartIdentifier(startName);
    buffer.writeln('  @override');
    buffer.writeln('  Parser<Object?> start() => ref0($mappedStart);');
    buffer.writeln();
  }

  final paramRules = {
    for (final rule in model.rules) rule.name: rule.parameters.length,
  };

  for (var i = 0; i < model.rules.length; i++) {
    final rule = model.rules[i];
    final dartName = nameMap[rule.name] ?? _sanitizeDartIdentifier(rule.name);
    if (i > 0) buffer.writeln();
    if (dartName == 'start' && rule.parameters.isEmpty) {
      buffer.writeln('  @override');
    }
    final doc = rule.docComment;
    if (doc != null && doc.isNotEmpty) {
      for (final line in doc.split('\n')) {
        buffer.writeln('  /// $line');
      }
    }
    if (preserveActionComments) {
      final actionComments = <String>[];
      _collectActionSummaries(rule.expression, actionComments);
      if (actionComments.isNotEmpty) {
        buffer.writeln('  // Stripped action(s): ${actionComments.join(', ')}');
      }
    }
    final paramMap = {
      for (final p in rule.parameters) p: _sanitizeDartIdentifier(p),
    };
    final paramsSig = rule.parameters
        .map((p) => 'Parser<Object?> ${paramMap[p]}')
        .join(', ');
    final exprCode = _emitExpr(
      rule.expression,
      paramMap: paramMap,
      nameMap: nameMap,
      paramArity: paramRules,
    );
    buffer.writeln('  Parser<Object?> $dartName($paramsSig) => $exprCode;');
  }

  buffer.writeln('}');
  return buffer.toString();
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

void _collectActionSummaries(GrammarExpr expr, List<String> out) {
  if (expr is ActionExpr) {
    final label = expr.code == null
        ? expr.summary
        : '${expr.summary}(${expr.code})';
    if (!out.contains(label)) {
      out.add(label);
    }
  }
  for (final child in expr.childExpressions) {
    _collectActionSummaries(child, out);
  }
}

String _emitExpr(
  GrammarExpr expr, {
  required Map<String, String> paramMap,
  required Map<String, String> nameMap,
  required Map<String, int> paramArity,
}) {
  String sub(GrammarExpr e) => _emitExpr(
    e,
    paramMap: paramMap,
    nameMap: nameMap,
    paramArity: paramArity,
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
      };

    case FailureExpr(:final message):
      return "failure(message: '${_escapeDartString(message)}')";

    case SequenceExpr(:final children):
      final items = children.map(sub).toList();
      if (items.isEmpty) return 'epsilon()';
      if (items.length == 1) return items.first;
      if (items.length <= 9) {
        return 'seq${items.length}(${items.join(', ')})';
      }
      return '[${items.join(', ')}].toSequenceParser()';

    case ChoiceExpr(:final children):
      final items = children.map(sub).toList();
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
      final inner = sub(child);
      return switch (kind) {
        GrammarModifier.trim => () {
          if (before == null && after == null) return '$inner.trim()';
          if (before == null && after != null) {
            return '$inner.trim(null, ${sub(after)})';
          }
          final args = [
            if (before != null) sub(before),
            if (after != null) sub(after),
          ];
          return '$inner.trim(${args.join(', ')})';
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

    case ActionExpr(:final child):
      return sub(child);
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
