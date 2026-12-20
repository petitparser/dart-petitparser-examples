import 'model.dart';

/// Exports a [GrammarModel] as idiomatic Dart 3 `GrammarDefinition` source code.
String exportDartGrammar(
  GrammarModel model, {
  String? className,
  bool includeImports = true,
}) {
  final resolvedClass = _sanitizeClassName(
    className ?? '${model.name}Definition',
  );
  final buffer = StringBuffer();
  if (includeImports) {
    buffer.writeln("import 'package:petitparser/petitparser.dart';");
    buffer.writeln();
  }
  buffer.writeln('class $resolvedClass extends GrammarDefinition<Object?> {');

  final startName = model.effectiveStartRule;
  final hasStartRule = model.ruleByName('start') != null;
  if (!hasStartRule && startName != null) {
    buffer.writeln('  @override');
    buffer.writeln('  Parser<Object?> start() => ref0($startName);');
    buffer.writeln();
  }

  final paramRules = {
    for (final rule in model.rules) rule.name: rule.parameters.length,
  };

  for (var i = 0; i < model.rules.length; i++) {
    final rule = model.rules[i];
    if (i > 0) buffer.writeln();
    if (rule.name == 'start' && rule.parameters.isEmpty) {
      buffer.writeln('  @override');
    }
    final doc = rule.docComment;
    if (doc != null && doc.isNotEmpty) {
      for (final line in doc.split('\n')) {
        buffer.writeln('  /// $line');
      }
    }
    final actionComments = <String>[];
    _collectActionSummaries(rule.expression, actionComments);
    if (actionComments.isNotEmpty) {
      buffer.writeln('  // Stripped action(s): ${actionComments.join(', ')}');
    }
    final paramsSig = rule.parameters
        .map((p) => 'Parser<Object?> $p')
        .join(', ');
    final exprCode = _emitExpr(
      rule.expression,
      paramSet: rule.parameters.toSet(),
      paramArity: paramRules,
    );
    buffer.writeln('  Parser<Object?> ${rule.name}($paramsSig) => $exprCode;');
  }

  buffer.writeln('}');
  return buffer.toString();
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
  if (expr is ActionExpr && !out.contains(expr.summary)) {
    out.add(expr.summary);
  }
  for (final child in expr.childExpressions) {
    _collectActionSummaries(child, out);
  }
}

String _emitExpr(
  GrammarExpr expr, {
  required Set<String> paramSet,
  required Map<String, int> paramArity,
}) {
  switch (expr) {
    case RefExpr(:final name, :final arguments):
      if (arguments.isEmpty && paramSet.contains(name)) {
        return name;
      }
      final refFn = 'ref${arguments.length}';
      if (arguments.isEmpty) {
        return '$refFn($name)';
      }
      final args = arguments
          .map((a) => _emitExpr(a, paramSet: paramSet, paramArity: paramArity))
          .join(', ');
      return '$refFn($name, $args)';

    case StringLiteralExpr(:final value, :final ignoreCase):
      final escaped = _escapeDartString(value);
      if (value.length == 1 && !ignoreCase) {
        return "char('$escaped')";
      }
      return ignoreCase
          ? "string('$escaped', ignoreCase: true)"
          : "string('$escaped')";

    case CharClassExpr(:final pattern):
      return "pattern('${_escapeDartString(pattern)}')";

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
      final items = children
          .map((c) => _emitExpr(c, paramSet: paramSet, paramArity: paramArity))
          .toList();
      if (items.isEmpty) return 'epsilon()';
      if (items.length == 1) return items.first;
      if (items.length <= 9) {
        return 'seq${items.length}(${items.join(', ')})';
      }
      return '[${items.join(', ')}].toSequenceParser()';

    case ChoiceExpr(:final children):
      final items = children
          .map((c) => _emitExpr(c, paramSet: paramSet, paramArity: paramArity))
          .toList();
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
      final inner = _emitExpr(
        child,
        paramSet: paramSet,
        paramArity: paramArity,
      );
      if (mode == RepeatMode.possessive) {
        return switch ((min, max)) {
          (0, null) => '$inner.star()',
          (1, null) => '$inner.plus()',
          (final n, final m) when n == m => '$inner.times($n)',
          (final n, null) => '$inner.repeat($n, unbounded)',
          (final n, final m) => '$inner.repeat($n, $m)',
        };
      }
      final limitCode = limit == null
          ? 'endOfInput()'
          : _emitExpr(limit, paramSet: paramSet, paramArity: paramArity);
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
      final elem = _emitExpr(
        element,
        paramSet: paramSet,
        paramArity: paramArity,
      );
      final sep = _emitExpr(
        separator,
        paramSet: paramSet,
        paramArity: paramArity,
      );
      if (min == 0 && max == null) return '$elem.starSeparated($sep)';
      if (min == 1 && max == null) return '$elem.plusSeparated($sep)';
      final maxCode = max?.toString() ?? 'unbounded';
      return '$elem.repeatSeparated($sep, $min, $maxCode)';

    case OptionalExpr(:final child):
      return '${_emitExpr(child, paramSet: paramSet, paramArity: paramArity)}.optional()';

    case LookaheadExpr(:final child, :final positive):
      final inner = _emitExpr(
        child,
        paramSet: paramSet,
        paramArity: paramArity,
      );
      return positive ? '$inner.and()' : '$inner.not()';

    case ModifierExpr(
      :final child,
      :final kind,
      :final before,
      :final after,
      :final label,
      :final message,
    ):
      final inner = _emitExpr(
        child,
        paramSet: paramSet,
        paramArity: paramArity,
      );
      return switch (kind) {
        GrammarModifier.trim => () {
          if (before == null && after == null) return '$inner.trim()';
          final args = [
            if (before != null)
              _emitExpr(before, paramSet: paramSet, paramArity: paramArity),
            if (after != null)
              _emitExpr(after, paramSet: paramSet, paramArity: paramArity),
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
            if (before != null)
              'before: ${_emitExpr(before, paramSet: paramSet, paramArity: paramArity)}',
            if (after != null)
              'after: ${_emitExpr(after, paramSet: paramSet, paramArity: paramArity)}',
          ];
          return '$inner.skip(${args.join(', ')})';
        }(),
        GrammarModifier.label =>
          label == null
              ? inner
              : "$inner.labeled('${_escapeDartString(label)}')",
      };

    case ActionExpr(:final child):
      return _emitExpr(child, paramSet: paramSet, paramArity: paramArity);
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
        if (code < 0x20 || code == 0x7F) {
          buffer.write(r'\x');
          buffer.write(code.toRadixString(16).padLeft(2, '0'));
        } else {
          buffer.writeCharCode(code);
        }
    }
  }
  return buffer.toString();
}
