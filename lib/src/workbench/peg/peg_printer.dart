import '../model.dart';
import 'peg_lexer.dart';

const _wrapThreshold = 80;

/// Formats a [GrammarModel] as readable, round-trip-safe PEG/EBNF text.
///
/// When [includeActions] is `true` (default), file declarations (`grammar`,
/// `header { ... }`, `member { ... }`), rule/parameter type annotations, and
/// host-language actions (`.map`, `.where`, `.cast`, `.castList`, `.constant`,
/// `.callCC`) are emitted so the grammar round-trips losslessly. Set
/// [includeActions] to `false` to emit pure structural PEG.
String printPeg(GrammarModel model, {bool includeActions = true}) {
  final buffer = StringBuffer();
  var wroteHeaderBlock = false;

  final doc = model.docComment;
  if (doc != null && doc.isNotEmpty) {
    for (final line in doc.split('\n')) {
      buffer.writeln(line.isEmpty ? '//' : '// $line');
    }
    wroteHeaderBlock = true;
  }

  final defName = model.definitionName;
  final lang = includeActions ? model.language : null;
  if (defName != null && lang != null) {
    buffer.writeln('grammar $defName($lang)');
    wroteHeaderBlock = true;
  } else if (defName != null) {
    buffer.writeln('grammar $defName');
    wroteHeaderBlock = true;
  } else if (lang != null) {
    buffer.writeln('grammar ($lang)');
    wroteHeaderBlock = true;
  }

  if (includeActions) {
    for (final header in model.headers) {
      buffer.writeln('header ${_formatSectionCode(header)}');
      wroteHeaderBlock = true;
    }
    for (final member in model.members) {
      buffer.writeln('member ${_formatSectionCode(member)}');
      wroteHeaderBlock = true;
    }
  }

  if (wroteHeaderBlock && model.rules.isNotEmpty) {
    buffer.writeln();
  }

  for (var i = 0; i < model.rules.length; i++) {
    if (i > 0) buffer.writeln();
    _writeRule(buffer, model.rules[i], includeActions: includeActions);
  }
  return buffer.toString();
}

/// Formats a single [GrammarRule] as PEG/EBNF text.
String printPegRule(GrammarRule rule, {bool includeActions = true}) {
  final buffer = StringBuffer();
  _writeRule(buffer, rule, includeActions: includeActions);
  return buffer.toString().trimRight();
}

void _writeRule(
  StringBuffer buffer,
  GrammarRule rule, {
  required bool includeActions,
}) {
  final doc = rule.docComment;
  if (doc != null && doc.isNotEmpty) {
    for (final line in doc.split('\n')) {
      buffer.writeln(line.isEmpty ? '//' : '// $line');
    }
  }

  final header = StringBuffer(rule.name);
  if (includeActions && rule.generic != null) {
    final g = rule.generic!.trim();
    if (g.startsWith('<') && g.endsWith('>')) {
      header.write(g);
    } else if (g.isNotEmpty) {
      header.write('<$g>');
    }
  }
  if (rule.parameters.isNotEmpty) {
    final paramsText = rule.parameters
        .map((p) {
          if (!includeActions || p.type == null) return p.name;
          return '${p.name}: ${p.type}';
        })
        .join(', ');
    header.write('($paramsText)');
  }
  if (includeActions && rule.type != null) {
    header.write(': ${rule.type}');
  }

  final headerStr = header.toString();
  final expr = rule.expression;
  if (expr is ChoiceExpr && expr.children.length > 1) {
    final singleLine = _formatExpr(
      expr,
      _precChoice,
      includeActions: includeActions,
    );
    final shouldBreak =
        expr.children.length > 3 ||
        singleLine.contains('\n') ||
        headerStr.length + 3 + singleLine.length > _wrapThreshold;
    if (shouldBreak) {
      if (expr.failureJoiner != ChoiceFailureJoiner.selectLast) {
        buffer.writeln('$headerStr = (');
        for (var i = 0; i < expr.children.length; i++) {
          final prefix = i == 0 ? '    ' : '  / ';
          final formatted = _formatTopLevelExpr(
            expr.children[i],
            _precChoice + 1,
            indent: 4,
            includeActions: includeActions,
          );
          buffer.writeln('$prefix$formatted');
        }
        buffer.writeln(').failureJoiner(${expr.failureJoiner.name})');
        return;
      }
      buffer.writeln('$headerStr =');
      for (var i = 0; i < expr.children.length; i++) {
        final prefix = i == 0 ? '    ' : '  / ';
        final formatted = _formatTopLevelExpr(
          expr.children[i],
          _precChoice + 1,
          indent: 4,
          includeActions: includeActions,
        );
        buffer.writeln('$prefix$formatted');
      }
      return;
    }
  }

  final body = _formatTopLevelExpr(
    expr,
    _precChoice,
    indent: 2,
    includeActions: includeActions,
    prefixLength: headerStr.length + 3,
  );
  buffer.writeln('$headerStr = $body');
}

const _precChoice = 1;
const _precSequence = 2;
const _precPrefix = 3;
const _precSeparated = 4;
const _precPostfix = 5;
const _precPrimary = 6;

/// Formats an expression, wrapping long dot-chains across indented lines when
/// the single-line representation exceeds [_wrapThreshold].
String _formatTopLevelExpr(
  GrammarExpr expr,
  int parentPrec, {
  required int indent,
  required bool includeActions,
  int prefixLength = 0,
}) {
  final flat = _formatExpr(expr, parentPrec, includeActions: includeActions);
  if (!flat.contains('\n') && prefixLength + flat.length <= _wrapThreshold) {
    return flat;
  }
  final (base, suffixes) = _unwrapDotChain(
    expr,
    includeActions: includeActions,
    indent: indent,
  );
  if (suffixes.length >= 2 ||
      (suffixes.length == 1 &&
          (suffixes.first.contains('\n') ||
              prefixLength + flat.length > _wrapThreshold))) {
    final pad = ' ' * indent;
    final baseStr = _formatExpr(
      base,
      _precPostfix,
      includeActions: includeActions,
    );
    final out = StringBuffer(baseStr);
    for (final s in suffixes) {
      out
        ..writeln()
        ..write(pad)
        ..write(s);
    }
    return out.toString();
  }
  return flat;
}

(GrammarExpr, List<String>) _unwrapDotChain(
  GrammarExpr expr, {
  required bool includeActions,
  required int indent,
}) {
  final suffixes = <String>[];
  var current = expr;
  while (true) {
    final suffix = _dotSuffixFor(
      current,
      includeActions: includeActions,
      indent: indent,
    );
    if (suffix == null) break;
    final (inner, text) = suffix;
    if (text.isNotEmpty) suffixes.add(text);
    current = inner;
  }
  return (current, suffixes.reversed.toList());
}

(GrammarExpr, String)? _dotSuffixFor(
  GrammarExpr expr, {
  required bool includeActions,
  required int indent,
}) {
  switch (expr) {
    case ModifierExpr(
      :final child,
      :final kind,
      :final before,
      :final after,
      :final label,
      :final message,
    ):
      return (
        child,
        _formatModifierSuffix(
          kind,
          before: before,
          after: after,
          label: label,
          message: message,
          includeActions: includeActions,
        ),
      );
    case PickExpr(:final child, :final index):
      return (child, '.pick($index)');
    case PermuteExpr(:final child, :final indexes):
      return (child, '.permute(${indexes.join(', ')})');
    case RepeatExpr(
          :final child,
          :final min,
          :final max,
          :final asString,
          :final message,
        )
        when asString:
      return (child, _formatStringRepeatSuffix(min, max, message: message));
    case ActionExpr(
      :final child,
      :final kind,
      :final code,
      :final arity,
      :final message,
    ):
      if (!includeActions) return (child, '');
      return (
        child,
        _formatActionSuffix(
          kind,
          code,
          arity: arity,
          message: message,
          indent: indent,
        ),
      );
    default:
      return null;
  }
}

String _formatExpr(
  GrammarExpr expr,
  int parentPrec, {
  bool includeActions = true,
  int indent = 2,
}) {
  switch (expr) {
    case RefExpr(:final name, :final arguments):
      if (arguments.isEmpty) return name;
      final args = arguments
          .map(
            (a) => _formatExpr(a, _precChoice, includeActions: includeActions),
          )
          .join(', ');
      return '$name($args)';

    case StringLiteralExpr(:final value, :final ignoreCase):
      final lit = formatPegString(value);
      return ignoreCase ? '${lit}i' : lit;

    case CharClassExpr(:final pattern):
      return '[$pattern]';

    case BuiltinCharExpr(:final kind):
      return kind.name;

    case FailureExpr(:final message):
      return 'failure(${formatPegString(message)})';

    case SequenceExpr(:final children):
      final body = children
          .map(
            (c) => _formatExpr(
              c,
              _precSequence + 1,
              includeActions: includeActions,
            ),
          )
          .join(' ');
      return parentPrec > _precSequence ? '($body)' : body;

    case ChoiceExpr(:final children, :final failureJoiner):
      final body = children
          .map(
            (c) =>
                _formatExpr(c, _precChoice + 1, includeActions: includeActions),
          )
          .join(' / ');
      if (failureJoiner != ChoiceFailureJoiner.selectLast) {
        final joined = '($body).failureJoiner(${failureJoiner.name})';
        return parentPrec > _precPostfix ? '($joined)' : joined;
      }
      return parentPrec > _precChoice ? '($body)' : body;

    case LookaheadExpr(:final child, :final positive):
      final op = positive ? '&' : '!';
      final body =
          '$op${_formatExpr(child, _precPrefix, includeActions: includeActions)}';
      return parentPrec > _precPrefix ? '($body)' : body;

    case OptionalExpr(:final child, :final defaultValue):
      if (defaultValue != null && includeActions) {
        final inner = _formatExpr(
          child,
          _precPostfix,
          includeActions: includeActions,
        );
        final suffix = _canUseBareBlock(defaultValue)
            ? '.optionalWith ${_formatCodeBlock(defaultValue, indent: 0)}'
            : '.optionalWith(${formatPegString(defaultValue)})';
        final body = '$inner$suffix';
        return parentPrec > _precPostfix ? '($body)' : body;
      }
      final body =
          '${_formatExpr(child, _precPrimary, includeActions: includeActions)}?';
      return parentPrec > _precPostfix ? '($body)' : body;

    case RepeatExpr(
      :final child,
      :final min,
      :final max,
      :final mode,
      :final limit,
      :final asString,
      :final message,
    ):
      if (asString) {
        final target = _formatExpr(
          child,
          _precPostfix,
          includeActions: includeActions,
        );
        final suffix = _formatStringRepeatSuffix(min, max, message: message);
        final body = '$target$suffix';
        return parentPrec > _precPostfix ? '($body)' : body;
      }
      final target = _formatExpr(
        child,
        _precPrimary,
        includeActions: includeActions,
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
              ? '.lazy()'
              : '.lazy(${_formatExpr(limit, _precChoice, includeActions: includeActions)})',
        RepeatMode.greedy =>
          limit == null
              ? '.greedy()'
              : '.greedy(${_formatExpr(limit, _precChoice, includeActions: includeActions)})',
      };
      final body = '$target$quant$modeSuffix';
      return parentPrec > _precPostfix ? '($body)' : body;

    case SeparatedExpr(
      :final element,
      :final separator,
      :final min,
      :final max,
      :final optionalSeparatorAtEnd,
    ):
      final elem = _formatExpr(
        element,
        _precPostfix,
        includeActions: includeActions,
      );
      final sep = _formatExpr(
        separator,
        _precPostfix,
        includeActions: includeActions,
      );
      final op = switch ((min, max)) {
        (0, null) => '%',
        (1, null) => '%+',
        (final n, final m) when n == m => '%{$n}',
        (final n, null) => '%{$n,}',
        (final n, final m) => '%{$n,$m}',
      };
      final body = '$elem $op $sep';
      if (optionalSeparatorAtEnd) {
        final trailing = '($body).trailing()';
        return parentPrec > _precPostfix ? '($trailing)' : trailing;
      }
      return parentPrec > _precSeparated ? '($body)' : body;

    case ModifierExpr(
      :final child,
      :final kind,
      :final before,
      :final after,
      :final label,
      :final message,
    ):
      final mod = _formatModifierSuffix(
        kind,
        before: before,
        after: after,
        label: label,
        message: message,
        includeActions: includeActions,
      );
      if (mod.isEmpty) {
        return _formatExpr(child, parentPrec, includeActions: includeActions);
      }
      final target = _formatExpr(
        child,
        _precPostfix,
        includeActions: includeActions,
      );
      final body = '$target$mod';
      return parentPrec > _precPostfix ? '($body)' : body;

    case PickExpr(:final child, :final index):
      final target = _formatExpr(
        child,
        _precPostfix,
        includeActions: includeActions,
      );
      final body = '$target.pick($index)';
      return parentPrec > _precPostfix ? '($body)' : body;

    case PermuteExpr(:final child, :final indexes):
      final target = _formatExpr(
        child,
        _precPostfix,
        includeActions: includeActions,
      );
      final body = '$target.permute(${indexes.join(', ')})';
      return parentPrec > _precPostfix ? '($body)' : body;

    case CommentExpr(:final child, :final comment):
      final inner = _formatExpr(
        child,
        _precPrefix,
        includeActions: includeActions,
      );
      final safeComment = comment.replaceAll('*/', '* /');
      final body = '/* $safeComment */ $inner';
      return parentPrec > _precPrefix ? '($body)' : body;

    case ActionExpr(
      :final child,
      :final kind,
      :final code,
      :final arity,
      :final message,
    ):
      if (!includeActions) {
        return _formatExpr(child, parentPrec, includeActions: false);
      }
      final target = _formatExpr(child, _precPostfix, includeActions: true);
      final suffix = _formatActionSuffix(
        kind,
        code,
        arity: arity,
        message: message,
        indent: indent,
      );
      final body = '$target$suffix';
      return parentPrec > _precPostfix ? '($body)' : body;
  }
}

String _formatStringRepeatSuffix(int min, int? maxOrNull, {String? message}) {
  final msgArg = message == null ? '' : 'message: ${formatPegString(message)}';
  return switch ((min, maxOrNull)) {
    (0, null) => '.starString($msgArg)',
    (1, null) => '.plusString($msgArg)',
    (final n, final m) when n == m =>
      msgArg.isEmpty ? '.timesString($n)' : '.timesString($n, $msgArg)',
    (final n, null) =>
      msgArg.isEmpty
          ? '.repeatString($n, unbounded)'
          : '.repeatString($n, unbounded, $msgArg)',
    (final n, final m) =>
      msgArg.isEmpty
          ? '.repeatString($n, $m)'
          : '.repeatString($n, $m, $msgArg)',
  };
}

String _formatModifierSuffix(
  GrammarModifier kind, {
  required GrammarExpr? before,
  required GrammarExpr? after,
  required String? label,
  required String? message,
  required bool includeActions,
}) => switch (kind) {
  GrammarModifier.trim => switch ((before, after)) {
    (null, null) => '.trim()',
    (final b?, null) =>
      '.trim(${_formatExpr(b, _precChoice, includeActions: includeActions)})',
    (final b?, final a?) when b == a =>
      '.trim(${_formatExpr(b, _precChoice, includeActions: includeActions)})',
    (null, final a?) =>
      '.trim(after: ${_formatExpr(a, _precChoice, includeActions: includeActions)})',
    (final b?, final a?) =>
      '.trim(${_formatExpr(b, _precChoice, includeActions: includeActions)}, '
          '${_formatExpr(a, _precChoice, includeActions: includeActions)})',
  },
  GrammarModifier.flatten =>
    message == null ? '.flatten()' : '.flatten(${formatPegString(message)})',
  GrammarModifier.token => '.token()',
  GrammarModifier.end =>
    message == null ? '.end()' : '.end(${formatPegString(message)})',
  GrammarModifier.skip => () {
    final args = <String>[
      if (before != null)
        'before: ${_formatExpr(before, _precChoice, includeActions: includeActions)}',
      if (after != null)
        'after: ${_formatExpr(after, _precChoice, includeActions: includeActions)}',
    ];
    return args.isEmpty ? '' : '.skip(${args.join(', ')})';
  }(),
  GrammarModifier.label =>
    label == null ? '' : '.label(${formatPegString(label)})',
};

String _formatActionSuffix(
  ActionKind kind,
  String code, {
  int? arity,
  String? message,
  required int indent,
}) {
  switch (kind) {
    case ActionKind.cast:
      return '.cast<$code>()';
    case ActionKind.castList:
      return '.castList<$code>()';
    case ActionKind.map:
      if (arity != null) {
        return '.map(${_formatCodeArg(code, indent: indent)}, arity: $arity)';
      }
      return _canUseBareBlock(code)
          ? '.map ${_formatCodeBlock(code, indent: indent)}'
          : '.map(${formatPegString(code)})';
    case ActionKind.where:
      if (message != null) {
        return '.where(${_formatCodeArg(code, indent: indent)}, '
            'message: ${formatPegString(message)})';
      }
      return _canUseBareBlock(code)
          ? '.where ${_formatCodeBlock(code, indent: indent)}'
          : '.where(${formatPegString(code)})';
    case ActionKind.constant:
      return _canUseBareBlock(code)
          ? '.constant ${_formatCodeBlock(code, indent: indent)}'
          : '.constant(${formatPegString(code)})';
    case ActionKind.callCC:
      return _canUseBareBlock(code)
          ? '.callCC ${_formatCodeBlock(code, indent: indent)}'
          : '.callCC(${formatPegString(code)})';
  }
}

bool _canUseBareBlock(String code) {
  if (code.isEmpty) return true;
  if (!isBalancedCodeBlock(code)) return false;
  // Single-line code blocks trim outer spaces on parse; fall back to quoted
  // string if leading/trailing whitespace or CR must be preserved verbatim.
  if (code.contains('\r')) return false;
  if (!code.contains('\n')) {
    return code == code.trim();
  }
  final lines = code.split('\n');
  if (lines.first.isEmpty || lines.last.trim().isEmpty) return false;
  // Ensure minimum indent across non-empty lines is 0 so dedent round-trips.
  for (final line in lines) {
    if (line.trim().isEmpty) continue;
    if (line.codeUnitAt(0) != 0x20 && line.codeUnitAt(0) != 0x09) return true;
  }
  return false;
}

String _formatSectionCode(String code) {
  if (_canUseBareBlock(code)) {
    return _formatCodeBlock(code, indent: 0);
  }
  // Single-line section code containing `//` (e.g. `import 'a.dart'; // note`)
  // cannot be emitted as `{ ... }` on one line without commenting out `}`, so
  // wrap it across lines when balanced and free of CR/outer whitespace.
  if (!code.contains('\n') &&
      !code.contains('\r') &&
      code == code.trim() &&
      isBalancedCodeBlock(code, allowTrailingLineComment: true)) {
    return '{\n  $code\n}';
  }
  return formatPegString(code);
}

String _formatCodeArg(String code, {required int indent}) =>
    _canUseBareBlock(code)
    ? _formatCodeBlock(code, indent: indent)
    : formatPegString(code);

String _formatCodeBlock(String code, {required int indent}) {
  if (!code.contains('\n')) {
    return code.isEmpty ? '{}' : '{ $code }';
  }
  final innerPad = ' ' * (indent + 2);
  final closePad = ' ' * indent;
  final out = StringBuffer('{\n');
  for (final line in code.split('\n')) {
    if (line.isEmpty) {
      out.writeln();
    } else {
      out
        ..write(innerPad)
        ..writeln(line);
    }
  }
  out
    ..write(closePad)
    ..write('}');
  return out.toString();
}

/// Formats [value] as a single-line PEG string literal using smart quote
/// selection (`'...'` unless [value] contains `'` and no `"`, in which case
/// `"..."` is used).
///
/// Escapes control characters, C1 controls, non-characters, and unpaired
/// UTF-16 surrogates safely.
String formatPegString(String value) {
  final hasSingle = value.contains("'");
  final hasDouble = value.contains('"');
  if (!hasSingle) {
    return "'${_escapeSingleLine(value, quote: 0x27)}'";
  }
  if (!hasDouble) {
    return '"${_escapeSingleLine(value, quote: 0x22)}"';
  }
  return "'${_escapeSingleLine(value, quote: 0x27)}'";
}

String _escapeSingleLine(String value, {required int quote}) {
  final units = value.codeUnits;
  final buffer = StringBuffer();
  for (var i = 0; i < units.length; i++) {
    final code = units[i];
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
      case 0x5C:
        buffer.write(r'\\');
      default:
        if (code == quote) {
          buffer.write(r'\');
          buffer.writeCharCode(code);
        } else if (code >= 0xD800 && code <= 0xDBFF) {
          // Valid surrogate pair -> emit both code units together;
          // unpaired high surrogate -> escape as \uXXXX.
          if (i + 1 < units.length &&
              units[i + 1] >= 0xDC00 &&
              units[i + 1] <= 0xDFFF) {
            buffer.writeCharCode(code);
            buffer.writeCharCode(units[++i]);
          } else {
            buffer.write(r'\u');
            buffer.write(code.toRadixString(16).padLeft(4, '0'));
          }
        } else if (code >= 0xDC00 && code <= 0xDFFF || code >= 0xFFFE) {
          // Unpaired low surrogate or non-character -> escape as \uXXXX.
          buffer.write(r'\u');
          buffer.write(code.toRadixString(16).padLeft(4, '0'));
        } else if (code < 0x20 || (code >= 0x7F && code <= 0x9F)) {
          buffer.write(r'\x');
          buffer.write(code.toRadixString(16).padLeft(2, '0'));
        } else {
          buffer.writeCharCode(code);
        }
    }
  }
  return buffer.toString();
}
