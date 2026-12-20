import '../model.dart';

/// Formats a [GrammarModel] as readable, round-trip-safe PEG/EBNF text.
///
/// When [includeActionComments] is `true`, stripped semantic actions recorded
/// in [ActionExpr] nodes are emitted as block comments.
String printPeg(GrammarModel model, {bool includeActionComments = false}) {
  final buffer = StringBuffer();
  for (var i = 0; i < model.rules.length; i++) {
    if (i > 0) buffer.writeln();
    _writeRule(
      buffer,
      model.rules[i],
      includeActionComments: includeActionComments,
    );
  }
  return buffer.toString();
}

/// Formats a single [GrammarRule] as PEG/EBNF text.
String printPegRule(GrammarRule rule, {bool includeActionComments = false}) {
  final buffer = StringBuffer();
  _writeRule(buffer, rule, includeActionComments: includeActionComments);
  return buffer.toString().trimRight();
}

void _writeRule(
  StringBuffer buffer,
  GrammarRule rule, {
  required bool includeActionComments,
}) {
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
        '$prefix${_formatExpr(expr.children[i], _precChoice + 1, includeActionComments: includeActionComments)}',
      );
    }
  } else {
    buffer.writeln(
      '$header <- ${_formatExpr(expr, _precChoice, includeActionComments: includeActionComments)}',
    );
  }
}

const _precChoice = 1;
const _precSequence = 2;
const _precPrefix = 3;
const _precPostfix = 4;
const _precPrimary = 5;

String _formatExpr(
  GrammarExpr expr,
  int parentPrec, {
  bool includeActionComments = false,
}) {
  switch (expr) {
    case RefExpr(:final name, :final arguments):
      if (arguments.isEmpty) return name;
      final args = arguments
          .map(
            (a) => _formatExpr(
              a,
              _precChoice,
              includeActionComments: includeActionComments,
            ),
          )
          .join(', ');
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
      final body = children
          .map(
            (c) => _formatExpr(
              c,
              _precSequence,
              includeActionComments: includeActionComments,
            ),
          )
          .join(' ');
      return parentPrec > _precSequence ? '($body)' : body;
    case ChoiceExpr(:final children):
      final body = children
          .map(
            (c) => _formatExpr(
              c,
              _precChoice + 1,
              includeActionComments: includeActionComments,
            ),
          )
          .join(' / ');
      return parentPrec > _precChoice ? '($body)' : body;
    case LookaheadExpr(:final child, :final positive):
      final op = positive ? '&' : '!';
      final body =
          '$op${_formatExpr(child, _precPrefix, includeActionComments: includeActionComments)}';
      return parentPrec > _precPrefix ? '($body)' : body;
    case OptionalExpr(:final child):
      final body =
          '${_formatExpr(child, _precPrimary, includeActionComments: includeActionComments)}?';
      return parentPrec > _precPostfix ? '($body)' : body;
    case RepeatExpr(
      :final child,
      :final min,
      :final max,
      :final mode,
      :final limit,
    ):
      final target = _formatExpr(
        child,
        _precPrimary,
        includeActionComments: includeActionComments,
      );
      final quant = switch ((min, max)) {
        (0, null) => '*',
        (1, null) => '+',
        (final n, final m) when n == m => '{$n}',
        (final n, null) => '{$n,}',
        (final n, final m) => '{$n,$m}',
      };
      final modeSuffix = switch (mode) {
        RepeatMode.possessive => '',
        RepeatMode.lazy =>
          limit == null
              ? '@lazy'
              : '@lazy(${_formatExpr(limit, _precChoice, includeActionComments: includeActionComments)})',
        RepeatMode.greedy =>
          limit == null
              ? '@greedy'
              : '@greedy(${_formatExpr(limit, _precChoice, includeActionComments: includeActionComments)})',
      };
      final body = '$target$quant$modeSuffix';
      return parentPrec > _precPostfix ? '($body)' : body;
    case SeparatedExpr(
      :final element,
      :final separator,
      :final min,
      :final max,
    ):
      final elem = _formatExpr(
        element,
        _precPrimary,
        includeActionComments: includeActionComments,
      );
      final sep = _formatExpr(
        separator,
        _precPrimary,
        includeActionComments: includeActionComments,
      );
      final op = switch ((min, max)) {
        (0, null) => '%',
        (1, null) => '%+',
        (final n, final m) when n == m => '%{$n}',
        (final n, null) => '%{$n,}',
        (final n, final m) => '%{$n,$m}',
      };
      final body = '$elem $op $sep';
      return parentPrec > _precPostfix ? '($body)' : body;
    case ModifierExpr(
      :final child,
      :final kind,
      :final before,
      :final after,
      :final label,
      :final message,
    ):
      final target = _formatExpr(
        child,
        _precPostfix,
        includeActionComments: includeActionComments,
      );
      final mod = switch (kind) {
        GrammarModifier.trim => switch ((before, after)) {
          (null, null) => '@trim',
          (final b?, null) =>
            '@trim(${_formatExpr(b, _precChoice, includeActionComments: includeActionComments)})',
          (final b?, final a?) when b == a =>
            '@trim(${_formatExpr(b, _precChoice, includeActionComments: includeActionComments)})',
          (null, final a?) =>
            '@trim(after: ${_formatExpr(a, _precChoice, includeActionComments: includeActionComments)})',
          (final b?, final a?) =>
            '@trim(${_formatExpr(b, _precChoice, includeActionComments: includeActionComments)}, '
                '${_formatExpr(a, _precChoice, includeActionComments: includeActionComments)})',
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
            if (before != null)
              'before: ${_formatExpr(before, _precChoice, includeActionComments: includeActionComments)}',
            if (after != null)
              'after: ${_formatExpr(after, _precChoice, includeActionComments: includeActionComments)}',
          ];
          return args.isEmpty ? '' : '@skip(${args.join(', ')})';
        }(),
        GrammarModifier.label =>
          label == null ? '' : "@label('${_escapePegString(label)}')",
      };
      if (mod.isEmpty) {
        return _formatExpr(
          child,
          parentPrec,
          includeActionComments: includeActionComments,
        );
      }
      final body = '$target$mod';
      return parentPrec > _precPostfix ? '($body)' : body;
    case ActionExpr(:final child, :final summary, :final code):
      final inner = _formatExpr(
        child,
        parentPrec,
        includeActionComments: includeActionComments,
      );
      if (!includeActionComments) return inner;
      final comment = code == null ? summary : '$summary: $code';
      final safeComment = comment.replaceAll('*/', '* /');
      return '$inner /* $safeComment */';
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
