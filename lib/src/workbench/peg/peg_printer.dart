import '../model.dart';

/// Formats a [GrammarModel] as readable, round-trip-safe PEG/EBNF text.
///
/// When [includeActions] is `true` (default), file-level annotations (`@name`,
/// `@lang`, `@header`, `@member`), rule/parameter annotations (`@type`,
/// `@generic`), and host-language actions (`@map`, `@where`, `@cast`,
/// `@castList`, `@constant`, `@callCC`) are emitted so the grammar round-trips
/// losslessly. Set [includeActions] to `false` to emit pure structural PEG.
String printPeg(GrammarModel model, {bool includeActions = true}) {
  final buffer = StringBuffer();
  var wroteHeaderBlock = false;

  final doc = model.docComment;
  final hasFileAnnotations =
      model.definitionName != null ||
      (includeActions &&
          (model.defaultLanguage != null ||
              model.headers.isNotEmpty ||
              model.members.isNotEmpty));

  if (doc != null && doc.isNotEmpty) {
    for (final line in doc.split('\n')) {
      buffer.writeln(line.isEmpty ? '//' : '// $line');
    }
    wroteHeaderBlock = true;
  }

  if (model.definitionName != null) {
    buffer.writeln('@name(${_formatTargetCode(model.definitionName!)})');
    wroteHeaderBlock = true;
  }
  if (includeActions) {
    if (model.defaultLanguage != null) {
      buffer.writeln('@lang(${formatPegString(model.defaultLanguage!)})');
      wroteHeaderBlock = true;
    }
    for (final header in model.headers) {
      buffer.writeln(
        '@header(${_formatTargetCode(header, allowMultiline: true)})',
      );
      wroteHeaderBlock = true;
    }
    for (final member in model.members) {
      buffer.writeln(
        '@member(${_formatTargetCode(member, allowMultiline: true)})',
      );
      wroteHeaderBlock = true;
    }
  }

  if (wroteHeaderBlock && model.rules.isNotEmpty) {
    // Blank line separates file-level doc/annotations from the first rule so
    // `model.docComment` stays distinct from `rules.first.docComment`.
    if (!hasFileAnnotations || model.rules.isNotEmpty) {
      buffer.writeln();
    }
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
  if (includeActions) {
    if (rule.generic != null) {
      buffer.writeln('@generic(${_formatTargetCode(rule.generic!)})');
    }
    if (rule.type != null) {
      buffer.writeln('@type(${_formatTargetCode(rule.type!)})');
    }
  }
  final paramsText = rule.parameters
      .map((p) {
        if (!includeActions || p.type == null) return p.name;
        return '@type(${_formatTargetCode(p.type!)}) ${p.name}';
      })
      .join(', ');
  final header = rule.parameters.isEmpty
      ? rule.name
      : '${rule.name}($paramsText)';
  final expr = rule.expression;
  if (expr is ChoiceExpr && expr.children.length > 3) {
    buffer.writeln('$header <-');
    for (var i = 0; i < expr.children.length; i++) {
      final prefix = i == 0 ? '    ' : '  / ';
      buffer.writeln(
        '$prefix${_formatExpr(expr.children[i], _precChoice + 1, includeActions: includeActions)}',
      );
    }
  } else {
    buffer.writeln(
      '$header <- ${_formatExpr(expr, _precChoice, includeActions: includeActions)}',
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
  bool includeActions = true,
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
      final lit = formatPegString(value, allowMultiline: false);
      return ignoreCase ? '${lit}i' : lit;
    case CharClassExpr(:final pattern):
      return '[$pattern]';
    case BuiltinCharExpr(:final kind):
      return kind.name;
    case FailureExpr(:final message):
      return 'failure(${formatPegString(message, allowMultiline: false)})';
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
    case ChoiceExpr(:final children):
      final body = children
          .map(
            (c) =>
                _formatExpr(c, _precChoice + 1, includeActions: includeActions),
          )
          .join(' / ');
      return parentPrec > _precChoice ? '($body)' : body;
    case LookaheadExpr(:final child, :final positive):
      final op = positive ? '&' : '!';
      final body =
          '$op${_formatExpr(child, _precPrefix, includeActions: includeActions)}';
      return parentPrec > _precPrefix ? '($body)' : body;
    case OptionalExpr(:final child):
      final body =
          '${_formatExpr(child, _precPrimary, includeActions: includeActions)}?';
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
              ? '@lazy'
              : '@lazy(${_formatExpr(limit, _precChoice, includeActions: includeActions)})',
        RepeatMode.greedy =>
          limit == null
              ? '@greedy'
              : '@greedy(${_formatExpr(limit, _precChoice, includeActions: includeActions)})',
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
        includeActions: includeActions,
      );
      final sep = _formatExpr(
        separator,
        _precPrimary,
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
        includeActions: includeActions,
      );
      final mod = switch (kind) {
        GrammarModifier.trim => switch ((before, after)) {
          (null, null) => '@trim',
          (final b?, null) =>
            '@trim(${_formatExpr(b, _precChoice, includeActions: includeActions)})',
          (final b?, final a?) when b == a =>
            '@trim(${_formatExpr(b, _precChoice, includeActions: includeActions)})',
          (null, final a?) =>
            '@trim(after: ${_formatExpr(a, _precChoice, includeActions: includeActions)})',
          (final b?, final a?) =>
            '@trim(${_formatExpr(b, _precChoice, includeActions: includeActions)}, '
                '${_formatExpr(a, _precChoice, includeActions: includeActions)})',
        },
        GrammarModifier.flatten =>
          message == null
              ? '@flatten'
              : '@flatten(${formatPegString(message, allowMultiline: false)})',
        GrammarModifier.token => '@token',
        GrammarModifier.end =>
          message == null
              ? '@end'
              : '@end(${formatPegString(message, allowMultiline: false)})',
        GrammarModifier.skip => () {
          final args = <String>[
            if (before != null)
              'before: ${_formatExpr(before, _precChoice, includeActions: includeActions)}',
            if (after != null)
              'after: ${_formatExpr(after, _precChoice, includeActions: includeActions)}',
          ];
          return args.isEmpty ? '' : '@skip(${args.join(', ')})';
        }(),
        GrammarModifier.label =>
          label == null
              ? ''
              : '@label(${formatPegString(label, allowMultiline: false)})',
      };
      if (mod.isEmpty) {
        return _formatExpr(child, parentPrec, includeActions: includeActions);
      }
      final body = '$target$mod';
      return parentPrec > _precPostfix ? '($body)' : body;
    case PickExpr(:final child, :final index):
      final target = _formatExpr(
        child,
        _precPostfix,
        includeActions: includeActions,
      );
      final body = '$target@pick($index)';
      return parentPrec > _precPostfix ? '($body)' : body;
    case PermuteExpr(:final child, :final indexes):
      final target = _formatExpr(
        child,
        _precPostfix,
        includeActions: includeActions,
      );
      final body = '$target@permute(${indexes.join(', ')})';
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
      final args = <String>[_formatTargetCode(code, allowMultiline: true)];
      if (kind == ActionKind.map && arity != null) {
        args.add('arity: $arity');
      }
      if (kind == ActionKind.where && message != null) {
        args.add('message: ${formatPegString(message, allowMultiline: false)}');
      }
      final body = '$target@${kind.name}(${args.join(', ')})';
      return parentPrec > _precPostfix ? '($body)' : body;
  }
}

String _formatTargetCode(TargetCode code, {bool allowMultiline = false}) {
  final parts = <String>[
    if (code.defaultValue != null)
      formatPegString(code.defaultValue!, allowMultiline: allowMultiline),
    for (final entry in code.byLanguage.entries)
      '${entry.key}: ${formatPegString(entry.value, allowMultiline: allowMultiline)}',
  ];
  return parts.join(', ');
}

/// Formats [value] as a PEG string literal using smart quote selection:
///
/// - Multi-line strings (when [allowMultiline] is `true`) use `'''...'''` or
///   `"""..."""`.
/// - Single-line strings without `'` use `'...'`.
/// - Single-line strings with `'` and without `"` use `"..."`.
/// - Single-line strings containing both `'` and `"` use `'''...'''` (or
///   `"""..."""` if they contain `'''`) to avoid backslash clutter.
String formatPegString(String value, {bool allowMultiline = false}) {
  if (allowMultiline && value.contains('\n')) {
    final useDouble = value.contains("'''") && !value.contains('"""');
    if (useDouble) {
      return '"""\n${_escapeTripleQuoted(value, 0x22)}"""';
    }
    return "'''\n${_escapeTripleQuoted(value, 0x27)}'''";
  }
  final hasSingle = value.contains("'");
  final hasDouble = value.contains('"');
  if (!hasSingle) {
    return "'${_escapeSingleLine(value, quote: 0x27)}'";
  }
  if (!hasDouble) {
    return '"${_escapeSingleLine(value, quote: 0x22)}"';
  }
  if (allowMultiline) {
    if (!value.contains("'''")) {
      return "'''${_escapeTripleQuoted(value, 0x27, escapeNewlines: true)}'''";
    }
    return '"""${_escapeTripleQuoted(value, 0x22, escapeNewlines: true)}"""';
  }
  return "'${_escapeSingleLine(value, quote: 0x27)}'";
}

String _escapeSingleLine(String value, {required int quote}) {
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
      case 0x5C:
        buffer.write(r'\\');
      default:
        if (code == quote) {
          buffer.write(r'\');
          buffer.writeCharCode(code);
        } else if (code < 0x20 || code == 0x7F) {
          buffer.write(r'\x');
          buffer.write(code.toRadixString(16).padLeft(2, '0'));
        } else {
          buffer.writeCharCode(code);
        }
    }
  }
  return buffer.toString();
}

String _escapeTripleQuoted(
  String value,
  int quote, {
  bool escapeNewlines = false,
}) {
  final units = value.codeUnits;
  final buffer = StringBuffer();
  for (var i = 0; i < units.length; i++) {
    final code = units[i];
    switch (code) {
      case 0x0A:
        buffer.write(escapeNewlines ? r'\n' : '\n');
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
          final isTriple =
              i + 2 < units.length &&
              units[i + 1] == quote &&
              units[i + 2] == quote;
          final isTrailing = i == units.length - 1;
          if (isTriple || isTrailing) {
            buffer.write(r'\');
          }
          buffer.writeCharCode(code);
        } else if (code < 0x20 || code == 0x7F) {
          buffer.write(r'\x');
          buffer.write(code.toRadixString(16).padLeft(2, '0'));
        } else {
          buffer.writeCharCode(code);
        }
    }
  }
  return buffer.toString();
}
