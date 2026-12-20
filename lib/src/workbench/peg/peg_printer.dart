import '../model.dart';

/// Formats a [GrammarModel] as readable, round-trip-safe PEG/EBNF text.
String printPeg(GrammarModel model) {
  final buffer = StringBuffer();
  for (var i = 0; i < model.rules.length; i++) {
    if (i > 0) buffer.writeln();
    _writeRule(buffer, model.rules[i]);
  }
  return buffer.toString();
}

void _writeRule(StringBuffer buffer, GrammarRule rule) {
  final doc = rule.docComment;
  if (doc != null && doc.isNotEmpty) {
    for (final line in doc.split('\n')) {
      buffer.writeln('// $line');
    }
  }
  final header = rule.parameters.isEmpty
      ? rule.name
      : '${rule.name}(${rule.parameters.join(', ')})';
  final expr = rule.expression;
  if (expr is ChoiceExpr && expr.children.length > 3) {
    buffer.writeln('$header <-');
    for (var i = 0; i < expr.children.length; i++) {
      final prefix = i == 0 ? '    ' : '  / ';
      buffer.writeln(
        '$prefix${_formatExpr(expr.children[i], _precChoice + 1)}',
      );
    }
  } else {
    buffer.writeln('$header <- ${_formatExpr(expr, _precChoice)}');
  }
}

const _precChoice = 1;
const _precSequence = 2;
const _precPrefix = 3;
const _precPostfix = 4;
const _precPrimary = 5;

String _formatExpr(GrammarExpr expr, int parentPrec) {
  switch (expr) {
    case RefExpr(:final name, :final arguments):
      if (arguments.isEmpty) return name;
      final args = arguments.map((a) => _formatExpr(a, _precChoice)).join(', ');
      return '$name($args)';
    case StringLiteralExpr(:final value, :final ignoreCase):
      final escaped = _escapePegString(value);
      return ignoreCase ? "'$escaped'i" : "'$escaped'";
    case CharClassExpr(:final pattern):
      return '[$pattern]';
    case BuiltinCharExpr(:final kind):
      return kind.name;
    case FailureExpr(:final message):
      return "failure('${_escapePegString(message)}')";
    case SequenceExpr(:final children):
      final body = children.map((c) => _formatExpr(c, _precSequence)).join(' ');
      return parentPrec > _precSequence ? '($body)' : body;
    case ChoiceExpr(:final children):
      final body = children
          .map((c) => _formatExpr(c, _precChoice + 1))
          .join(' / ');
      return parentPrec > _precChoice ? '($body)' : body;
    case LookaheadExpr(:final child, :final positive):
      final op = positive ? '&' : '!';
      final body = '$op${_formatExpr(child, _precPrefix)}';
      return parentPrec > _precPrefix ? '($body)' : body;
    case OptionalExpr(:final child):
      return '${_formatExpr(child, _precPrimary)}?';
    case RepeatExpr(:final child, :final min, :final max):
      final target = _formatExpr(child, _precPrimary);
      final quant = switch ((min, max)) {
        (0, null) => '*',
        (1, null) => '+',
        (final n, final m) when n == m => '{$n}',
        (final n, null) => '{$n,}',
        (final n, final m) => '{$n,$m}',
      };
      return '$target$quant';
    case SeparatedExpr(:final element, :final separator):
      final elem = _formatExpr(element, _precPrimary);
      final sep = _formatExpr(separator, _precPrimary);
      final body = '$elem % $sep';
      return parentPrec > _precPostfix ? '($body)' : body;
    case ModifierExpr(
      :final child,
      :final kind,
      :final before,
      :final after,
      :final label,
      :final message,
    ):
      final target = _formatExpr(child, _precPostfix);
      final mod = switch (kind) {
        GrammarModifier.trim => switch ((before, after)) {
          (null, null) => '@trim',
          (final b?, null) => '@trim(${_formatExpr(b, _precChoice)})',
          (final b?, final a?) when b == a =>
            '@trim(${_formatExpr(b, _precChoice)})',
          (null, final a?) => '@trim(after: ${_formatExpr(a, _precChoice)})',
          (final b?, final a?) =>
            '@trim(${_formatExpr(b, _precChoice)}, '
                '${_formatExpr(a, _precChoice)})',
        },
        GrammarModifier.flatten =>
          message == null
              ? '@flatten'
              : "@flatten('${_escapePegString(message)}')",
        GrammarModifier.token => '@token',
        GrammarModifier.end =>
          message == null ? '@end' : "@end('${_escapePegString(message)}')",
        GrammarModifier.skip => () {
          final args = <String>[
            if (before != null) 'before: ${_formatExpr(before, _precChoice)}',
            if (after != null) 'after: ${_formatExpr(after, _precChoice)}',
          ];
          return args.isEmpty ? '' : '@skip(${args.join(', ')})';
        }(),
        GrammarModifier.label =>
          label == null ? '' : "@label('${_escapePegString(label)}')",
      };
      if (mod.isEmpty) {
        return _formatExpr(child, parentPrec);
      }
      return '$target$mod';
    case ActionExpr(:final child):
      return _formatExpr(child, parentPrec);
  }
}

String _escapePegString(String value) {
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
      case 0x00:
        buffer.write(r'\0');
      case 0x27:
        buffer.write(r"\'");
      case 0x5C:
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
