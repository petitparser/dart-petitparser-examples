import 'compiler.dart';
import 'exporter_utils.dart';
import 'model.dart';

/// Exports a [GrammarModel] as idiomatic Kotlin PetitParser
/// (`org.petitparser.core.definition.GrammarDefinition`) source code.
///
/// Targets <https://github.com/petitparser/kotlin-petitparser>. Non-parameterized
/// productions are declared using property delegation (`val name by def { ... }`)
/// and referenced via `ref(::name)`. Parameterized productions are emitted as
/// methods referenced via `ref(::name, ...)`.
///
/// When [includeActions] is `true` (default) and [model] targets Kotlin (or has
/// no explicit language), `header`, `member`, rule/parameter types, generics,
/// and actions (`.map`, `.where`, `.cast`, `.castList`, `.constant`, `.callCC`)
/// are emitted as live Kotlin code. When [model] targets a different language,
/// foreign headers, members, and actions are emitted as comments so the
/// exported Kotlin remains compilable.
String exportKotlinGrammar(
  GrammarModel model, {
  String? className,
  bool includeImports = true,
  bool includeActions = true,
}) {
  final isKotlin = model.matchesLanguage('kotlin');
  final emitLiveActions = includeActions && isKotlin;
  final emitForeignComments = includeActions && !isKotlin;
  final foreignLang = model.language ?? 'foreign';

  final resolvedClass = _sanitizeKotlinClassName(
    model.resolveClassName(overrideClassName: className),
  );
  final startType = emitLiveActions
      ? model.resolveStartType('kotlin', 'Any?')
      : 'Any?';
  final startName = model.effectiveStartRule;
  final hasRegularStartTarget =
      startName != null &&
      model.rules.any((r) => r.name == startName && r.parameters.isEmpty);
  final needsSyntheticStart = hasRegularStartTarget && startName != 'start';
  final nameMap = _buildKotlinNameMap(
    model.rules,
    reserveStart: needsSyntheticStart,
  );
  final ruleTypes = <String, String?>{
    for (final rule in model.rules)
      rule.name: emitLiveActions ? rule.type : null,
  };
  final imports = <String>{
    'org.petitparser.core.definition.GrammarDefinition',
    'org.petitparser.core.parser.Parser',
  };

  final headerPackages = <String>[];
  final headerImports = <String>[];
  final headerDecls = <String>[];
  if (emitLiveActions) {
    for (final header in model.headers) {
      if (header.trim().isEmpty) continue;
      _splitKotlinHeader(header, headerPackages, headerImports, headerDecls);
    }
  }

  final body = StringBuffer();
  var wroteSection = false;
  if (emitLiveActions) {
    for (final member in model.members) {
      if (member.trim().isEmpty) continue;
      if (wroteSection) body.writeln();
      for (final line in member.trimRight().split('\n')) {
        body.writeln(line.isEmpty ? '' : '  $line');
      }
      wroteSection = true;
    }
  } else if (emitForeignComments) {
    for (final member in model.members) {
      final trimmed = member.trim();
      if (trimmed.isEmpty) continue;
      if (wroteSection) body.writeln();
      body.writeln('  // $foreignLang member:');
      for (final line in trimmed.split('\n')) {
        body.writeln(line.isEmpty ? '  //' : '  // $line');
      }
      wroteSection = true;
    }
  }

  if (needsSyntheticStart) {
    if (wroteSection) body.writeln();
    final mappedStart =
        nameMap[startName] ?? _sanitizeKotlinIdentifier(startName);
    imports.add('org.petitparser.core.definition.ref');
    body.writeln(
      '  override fun start(): Parser<$startType> = ref(::$mappedStart)',
    );
    wroteSection = true;
  }

  for (var i = 0; i < model.rules.length; i++) {
    final rule = model.rules[i];
    final ktName = nameMap[rule.name] ?? _sanitizeKotlinIdentifier(rule.name);
    if (wroteSection || i > 0) body.writeln();
    final doc = rule.docComment;
    if (doc != null && doc.isNotEmpty) {
      body.writeln('  /**');
      for (final line in doc.split('\n')) {
        body.writeln('   * ${_sanitizeKotlinDocLine(line)}');
      }
      body.writeln('   */');
    }
    final retType = emitLiveActions ? (rule.type ?? 'Any?') : 'Any?';
    final generic = emitLiveActions ? _formatKotlinGeneric(rule.generic) : '';
    if (rule.parameters.isEmpty) {
      final exprCode = _emitKotlinExpr(
        rule.expression,
        paramMap: const {},
        paramTypes: const {},
        ruleTypes: ruleTypes,
        nameMap: nameMap,
        imports: imports,
        emitLiveActions: emitLiveActions,
        emitForeignComments: emitForeignComments,
        foreignLang: foreignLang,
      );
      if (ktName == 'start') {
        body.writeln('  override fun start(): Parser<$startType> = $exprCode');
      } else if (generic.isNotEmpty) {
        body.writeln('  fun $generic $ktName(): Parser<$retType> = $exprCode');
      } else {
        body.writeln('  val $ktName: Parser<$retType> by def { $exprCode }');
      }
    } else {
      final paramMap = _buildKotlinParamMap(rule.parameterNames);
      final paramTypes = <String, String?>{
        for (final p in rule.parameters)
          p.name: emitLiveActions ? p.type : null,
      };
      final paramsSig = rule.parameters
          .map((p) {
            final pType = paramTypes[p.name];
            return '${paramMap[p.name]}: Parser<${pType ?? '*'}>';
          })
          .join(', ');
      final exprCode = _emitKotlinExpr(
        rule.expression,
        paramMap: paramMap,
        paramTypes: paramTypes,
        ruleTypes: ruleTypes,
        nameMap: nameMap,
        imports: imports,
        emitLiveActions: emitLiveActions,
        emitForeignComments: emitForeignComments,
        foreignLang: foreignLang,
      );
      final genericPrefix = generic.isEmpty ? '' : '$generic ';
      body.writeln(
        '  fun $genericPrefix$ktName($paramsSig): Parser<$retType> = $exprCode',
      );
    }
    wroteSection = true;
  }

  final buffer = StringBuffer();
  if (headerPackages.isNotEmpty) {
    for (final pkg in headerPackages) {
      buffer.writeln(pkg);
    }
    buffer.writeln();
  }
  if (includeImports || headerImports.isNotEmpty) {
    final allImports = <String>{
      if (includeImports)
        for (final imp in imports) 'import $imp',
      ...headerImports,
    }.toList()..sort();
    for (final imp in allImports) {
      buffer.writeln(imp);
    }
    buffer.writeln();
  }
  for (final decl in headerDecls) {
    buffer
      ..writeln(decl)
      ..writeln();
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
    buffer.writeln('/**');
    for (final line in grammarDoc.split('\n')) {
      buffer.writeln(' * ${_sanitizeKotlinDocLine(line)}');
    }
    buffer.writeln(' */');
  }
  buffer
    ..writeln('class $resolvedClass : GrammarDefinition<$startType>() {')
    ..write(body)
    ..writeln('}');
  return buffer.toString();
}

final _kotlinPackageLine = RegExp(r'^\s*package\s+\S+.*$');
final _kotlinImportLine = RegExp(r'^\s*import\s+\S+.*$');
final _kotlinNonIdentChars = RegExp(r'[^A-Za-z0-9_]');
final _kotlinUnderscoresOnly = RegExp(r'^_+$');

void _splitKotlinHeader(
  String raw,
  List<String> packages,
  List<String> imports,
  List<String> declarations,
) {
  final declLines = <String>[];
  final pendingComments = <String>[];
  var inHeader = true;
  var blockCommentDepth = 0;
  for (final line in raw.trim().split('\n')) {
    final trimmed = line.trim();
    if (inHeader) {
      if (blockCommentDepth > 0) {
        pendingComments.add(line);
        blockCommentDepth += _kotlinBlockCommentDelta(line);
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
        blockCommentDepth = _kotlinBlockCommentDelta(line);
        if (blockCommentDepth < 0) blockCommentDepth = 0;
        continue;
      }
      if (_kotlinPackageLine.hasMatch(line)) {
        pendingComments.clear();
        if (!packages.contains(trimmed)) packages.add(trimmed);
        continue;
      }
      if (_kotlinImportLine.hasMatch(line)) {
        pendingComments.clear();
        if (!imports.contains(trimmed)) imports.add(trimmed);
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

int _kotlinBlockCommentDelta(String line) {
  var delta = 0;
  for (var i = 0; i + 1 < line.length; i++) {
    final a = line.codeUnitAt(i);
    final b = line.codeUnitAt(i + 1);
    if (a == 0x2F && b == 0x2A) {
      delta++;
      i++;
    } else if (a == 0x2A && b == 0x2F) {
      delta--;
      i++;
    }
  }
  return delta;
}

const _kotlinReservedWords = <String>{
  'as',
  'break',
  'class',
  'continue',
  'do',
  'else',
  'false',
  'for',
  'fun',
  'if',
  'in',
  'interface',
  'is',
  'null',
  'object',
  'package',
  'return',
  'super',
  'this',
  'throw',
  'true',
  'try',
  'typealias',
  'typeof',
  'val',
  'var',
  'when',
  'while',
  // GrammarDefinition member names that would clash with rule properties.
  'build',
  'buildFrom',
  'def',
  'get',
  'productionNames',
  'registerProduction',
  'rule',
};

Map<String, String> _buildKotlinNameMap(
  List<GrammarRule> rules, {
  bool reserveStart = false,
}) => buildUniqueNameMap(rules, (rule) => rule.name, (raw) {
  final candidate = _sanitizeKotlinIdentifier(raw);
  return reserveStart && candidate == 'start' ? 'startRule' : candidate;
}, reserved: {if (reserveStart) 'start'});

Map<String, String> _buildKotlinParamMap(List<String> params) =>
    buildUniqueNameMap(params, (p) => p, _sanitizeKotlinIdentifier);

String _sanitizeKotlinIdentifier(String raw) {
  var cleaned = raw.replaceAll('-', '_').replaceAll(_kotlinNonIdentChars, '_');
  if (cleaned.isEmpty) return 'rule';
  final first = cleaned.codeUnitAt(0);
  if (first >= 0x30 && first <= 0x39) {
    cleaned = 'r_$cleaned';
  }
  if (_kotlinReservedWords.contains(cleaned) ||
      _kotlinUnderscoresOnly.hasMatch(cleaned)) {
    cleaned = '${cleaned}Rule';
  }
  return cleaned;
}

String _formatKotlinGeneric(String? raw) {
  final trimmed = raw?.trim();
  if (trimmed == null || trimmed.isEmpty) return '';
  if (trimmed.startsWith('<') && trimmed.endsWith('>')) return trimmed;
  return '<$trimmed>';
}

String _sanitizeKotlinClassName(String raw) => sanitizeExporterClassName(
  raw,
  nonIdentChars: _kotlinNonIdentChars,
  fallback: 'CustomGrammarDefinition',
  reserved: const {'GrammarDefinition'},
);

String _sanitizeKotlinDocLine(String line) => sanitizeBlockComment(line);

String _formatKotlinForeignActionComment(String lang, ActionExpr action) {
  final safeCode = _sanitizeKotlinDocLine(
    action.code.trim().replaceAll('\r\n', ' ').replaceAll('\n', ' '),
  );
  final desc = switch (action.kind) {
    ActionKind.map => '.map { $safeCode }',
    ActionKind.where =>
      action.message == null
          ? '.where { $safeCode }'
          : ".where({ $safeCode }, message: '${_sanitizeKotlinDocLine(action.message!)}')",
    ActionKind.cast => '.cast<$safeCode>()',
    ActionKind.castList => '.castList<$safeCode>()',
    ActionKind.constant => '.constant { $safeCode }',
    ActionKind.callCC => '.callCC { $safeCode }',
  };
  return '/* $lang $desc */';
}

String _emitKotlinExpr(
  GrammarExpr expr, {
  required Map<String, String> paramMap,
  required Map<String, String?> paramTypes,
  required Map<String, String?> ruleTypes,
  required Map<String, String> nameMap,
  required Set<String> imports,
  required bool emitLiveActions,
  required bool emitForeignComments,
  required String foreignLang,
  bool listSequence = false,
}) {
  String sub(GrammarExpr e, {bool listSeq = false}) => _emitKotlinExpr(
    e,
    paramMap: paramMap,
    paramTypes: paramTypes,
    ruleTypes: ruleTypes,
    nameMap: nameMap,
    imports: imports,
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
      final ktName = nameMap[name] ?? _sanitizeKotlinIdentifier(name);
      imports.add('org.petitparser.core.definition.ref');
      if (arguments.isEmpty) {
        return 'ref(::$ktName)';
      }
      final args = arguments.map(sub).join(', ');
      if (arguments.length <= 9) {
        return 'ref(::$ktName, $args)';
      }
      return 'ref { $ktName($args) }';

    case StringLiteralExpr(:final value, :final ignoreCase):
      if (value.length == 1 && !ignoreCase) {
        imports.add('org.petitparser.core.parser.consumer.char');
        return "char('${_escapeKotlinChar(value.codeUnitAt(0))}')";
      }
      imports.add('org.petitparser.core.parser.consumer.string');
      final escaped = _escapeKotlinString(value);
      return ignoreCase
          ? 'string("$escaped", ignoreCase = true)'
          : 'string("$escaped")';

    case CharClassExpr(:final pattern):
      try {
        final normalized = normalizeCharClassPattern(pattern);
        if (normalized == null) {
          imports.add('org.petitparser.core.parser.consumer.char');
          return "char('^')";
        }
        imports.add('org.petitparser.core.parser.consumer.pattern');
        return 'pattern("${_escapeKotlinString(normalized)}")';
      } on FormatException {
        imports.add('org.petitparser.core.parser.consumer.pattern');
        return 'pattern("${_escapeKotlinString(pattern)}")';
      }

    case BuiltinCharExpr(:final kind):
      switch (kind) {
        case BuiltinChar.any:
          imports.add('org.petitparser.core.parser.consumer.any');
          return 'any()';
        case BuiltinChar.digit:
          imports.add('org.petitparser.core.parser.consumer.digit');
          return 'digit()';
        case BuiltinChar.letter:
          imports.add('org.petitparser.core.parser.consumer.letter');
          return 'letter()';
        case BuiltinChar.word:
          imports.add('org.petitparser.core.parser.consumer.word');
          return 'word()';
        case BuiltinChar.whitespace:
          imports.add('org.petitparser.core.parser.consumer.whitespace');
          return 'whitespace()';
        case BuiltinChar.uppercase:
          imports.add('org.petitparser.core.parser.consumer.uppercase');
          return 'uppercase()';
        case BuiltinChar.lowercase:
          imports.add('org.petitparser.core.parser.consumer.lowercase');
          return 'lowercase()';
        case BuiltinChar.newline:
          imports.add('org.petitparser.core.parser.consumer.newline');
          return 'newline()';
        case BuiltinChar.eof:
          imports.add('org.petitparser.core.parser.misc.endOfInput');
          return 'endOfInput()';
        case BuiltinChar.epsilon:
          imports.add('org.petitparser.core.parser.misc.epsilon');
          return 'epsilon()';
        case BuiltinChar.position:
          imports.add('org.petitparser.core.parser.misc.position');
          return 'position()';
      }

    case FailureExpr(:final message):
      imports.add('org.petitparser.core.parser.misc.failure');
      return 'failure<Nothing>("${_escapeKotlinString(message)}")';

    case SequenceExpr(:final children):
      final items = children.map(sub).toList();
      if (items.isEmpty) {
        imports.add('org.petitparser.core.parser.misc.epsilon');
        return 'epsilon()';
      }
      if (items.length == 1) return items.first;
      if (!listSequence && items.length <= 9) {
        imports.add('org.petitparser.core.parser.combinator.seq');
        return 'seq(${items.join(', ')})';
      }
      imports.add('org.petitparser.core.parser.combinator.seqOf');
      return 'seqOf(${items.join(', ')})';

    case ChoiceExpr(:final children, :final failureJoiner):
      final items = children.map((c) => sub(c, listSeq: listSequence)).toList();
      if (items.isEmpty) {
        imports.add('org.petitparser.core.parser.misc.failure');
        return 'failure<Nothing>("empty choice")';
      }
      if (items.length == 1) return items.first;
      imports.add('org.petitparser.core.parser.combinator.or');
      final joinerComment = failureJoiner == ChoiceFailureJoiner.selectLast
          ? ''
          : ' /* failureJoiner: ${failureJoiner.name} */';
      return 'or(${items.join(', ')})$joinerComment';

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
      String repeated;
      if (mode == RepeatMode.possessive) {
        repeated = switch ((min, max)) {
          (0, null) => () {
            imports.add('org.petitparser.core.parser.repeater.star');
            return '$inner.star()';
          }(),
          (1, null) => () {
            imports.add('org.petitparser.core.parser.repeater.plus');
            return '$inner.plus()';
          }(),
          (final n, final m) when n == m => () {
            imports.add('org.petitparser.core.parser.repeater.times');
            return '$inner.times($n)';
          }(),
          (final n, null) => () {
            imports.add('org.petitparser.core.parser.repeater.repeat');
            return '$inner.repeat($n, Int.MAX_VALUE)';
          }(),
          (final n, final m) => () {
            imports.add('org.petitparser.core.parser.repeater.repeat');
            return '$inner.repeat($n, $m)';
          }(),
        };
      } else {
        final String limitCode;
        if (limit == null) {
          imports.add('org.petitparser.core.parser.misc.endOfInput');
          limitCode = 'endOfInput()';
        } else {
          limitCode = sub(limit);
        }
        final suffix = mode == RepeatMode.greedy ? 'Greedy' : 'Lazy';
        repeated = switch ((min, max)) {
          (0, null) => () {
            imports.add('org.petitparser.core.parser.repeater.star$suffix');
            return '$inner.star$suffix($limitCode)';
          }(),
          (1, null) => () {
            imports.add('org.petitparser.core.parser.repeater.plus$suffix');
            return '$inner.plus$suffix($limitCode)';
          }(),
          (final n, null) => () {
            imports.add('org.petitparser.core.parser.repeater.repeat$suffix');
            return '$inner.repeat$suffix($limitCode, $n, Int.MAX_VALUE)';
          }(),
          (final n, final m) => () {
            imports.add('org.petitparser.core.parser.repeater.repeat$suffix');
            return '$inner.repeat$suffix($limitCode, $n, $m)';
          }(),
        };
      }
      if (asString) {
        imports.add('org.petitparser.core.parser.action.flatten');
        return message == null
            ? '$repeated.flatten()'
            : '$repeated.flatten("${_escapeKotlinString(message)}")';
      }
      return repeated;

    case SeparatedExpr(
      :final element,
      :final separator,
      :final min,
      :final max,
      :final optionalSeparatorAtEnd,
    ):
      final elem = sub(element);
      final sep = sub(separator);
      String baseCode;
      if (min == 0 && max == null) {
        imports.add('org.petitparser.core.parser.repeater.starSeparated');
        baseCode = '$elem.starSeparated($sep)';
      } else if (min == 1 && max == null) {
        imports.add('org.petitparser.core.parser.repeater.plusSeparated');
        baseCode = '$elem.plusSeparated($sep)';
      } else if (max != null && min == max) {
        imports.add('org.petitparser.core.parser.repeater.timesSeparated');
        baseCode = '$elem.timesSeparated($sep, $min)';
      } else {
        imports.add('org.petitparser.core.parser.repeater.repeatSeparated');
        final maxCode = max?.toString() ?? 'Int.MAX_VALUE';
        baseCode = '$elem.repeatSeparated($sep, $min, $maxCode)';
      }
      if (optionalSeparatorAtEnd) {
        imports.add('org.petitparser.core.parser.combinator.optional');
        imports.add('org.petitparser.core.parser.combinator.skip');
        return '$baseCode.skip(after = $sep.optional())';
      }
      return baseCode;

    case OptionalExpr(:final child, :final defaultValue):
      imports.add('org.petitparser.core.parser.combinator.optional');
      final inner = sub(child);
      if (defaultValue != null && defaultValue.trim().isNotEmpty) {
        if (emitLiveActions) {
          return '$inner.optionalWith(${defaultValue.trim()})';
        }
        if (emitForeignComments) {
          final safe = _sanitizeKotlinDocLine(
            defaultValue.trim().replaceAll('\r\n', ' ').replaceAll('\n', ' '),
          );
          return '$inner.optional() /* $foreignLang .optionalWith { $safe } */';
        }
      }
      return '$inner.optional()';

    case LookaheadExpr(:final child, :final positive):
      final inner = sub(child);
      if (positive) {
        imports.add('org.petitparser.core.parser.combinator.and');
        return '$inner.and()';
      }
      imports.add('org.petitparser.core.parser.combinator.not');
      return '$inner.not()';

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
          imports.add('org.petitparser.core.parser.action.trim');
          if (before == null && after == null) return '$inner.trim()';
          if (before != null && (after == null || before == after)) {
            return '$inner.trim(${sub(before)})';
          }
          if (before == null && after != null) {
            return '$inner.trim(right = ${sub(after)})';
          }
          return '$inner.trim(${sub(before!)}, ${sub(after!)})';
        }(),
        GrammarModifier.flatten => () {
          imports.add('org.petitparser.core.parser.action.flatten');
          return message == null
              ? '$inner.flatten()'
              : '$inner.flatten("${_escapeKotlinString(message)}")';
        }(),
        GrammarModifier.token => () {
          imports.add('org.petitparser.core.parser.action.token');
          return '$inner.token()';
        }(),
        GrammarModifier.end => () {
          imports.add('org.petitparser.core.parser.misc.end');
          return message == null
              ? '$inner.end()'
              : '$inner.end("${_escapeKotlinString(message)}")';
        }(),
        GrammarModifier.skip => () {
          imports.add('org.petitparser.core.parser.combinator.skip');
          final args = [
            if (before != null) 'before = ${sub(before)}',
            if (after != null) 'after = ${sub(after)}',
          ];
          return '$inner.skip(${args.join(', ')})';
        }(),
        GrammarModifier.label => () {
          if (label == null) return inner;
          imports.add('org.petitparser.core.parser.misc.label');
          return '$inner.label("${_escapeKotlinString(label)}")';
        }(),
      };

    case PickExpr(:final child, :final index):
      imports.add('org.petitparser.core.parser.action.pick');
      final inner = sub(child, listSeq: true);
      if (!_isKotlinListExpr(
        child,
        paramMap: paramMap,
        paramTypes: paramTypes,
        ruleTypes: ruleTypes,
        emitLiveActions: emitLiveActions,
      )) {
        imports.add('org.petitparser.core.parser.action.castList');
        return '$inner.castList<Any?>().pick($index)';
      }
      return '$inner.pick($index)';

    case PermuteExpr(:final child, :final indexes):
      imports.add('org.petitparser.core.parser.action.permute');
      final inner = sub(child, listSeq: true);
      if (!_isKotlinListExpr(
        child,
        paramMap: paramMap,
        paramTypes: paramTypes,
        ruleTypes: ruleTypes,
        emitLiveActions: emitLiveActions,
      )) {
        imports.add('org.petitparser.core.parser.action.castList');
        return '$inner.castList<Any?>().permute(listOf(${indexes.join(', ')}))';
      }
      return '$inner.permute(listOf(${indexes.join(', ')}))';

    case CommentExpr(:final child, :final comment):
      return '/* ${_sanitizeKotlinDocLine(comment)} */ ${sub(child, listSeq: listSequence)}';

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
          return '$inner ${_formatKotlinForeignActionComment(foreignLang, expr)}';
        }
        return inner;
      }
      final resolved = code.trim();
      if (resolved.isEmpty) {
        return sub(child, listSeq: listSequence);
      }
      final isBraceLambda = resolved.startsWith('{');
      if (kind == ActionKind.map) {
        final (commentPrefix, core) = _unwrapKotlinComments(child);
        if (core is SequenceExpr &&
            core.children.length >= 2 &&
            core.children.length <= 9) {
          final inferredArity = _inferKotlinLambdaArity(resolved);
          final useSeqMap = isBraceLambda
              ? inferredArity == core.children.length
              : (inferredArity == core.children.length ||
                    (inferredArity == null && arity == core.children.length));
          if (useSeqMap) {
            imports.add('org.petitparser.core.parser.combinator.seqMap');
            final items = core.children.map(sub).join(', ');
            return isBraceLambda
                ? '${commentPrefix}seqMap($items) $resolved'
                : '${commentPrefix}seqMap($items, $resolved)';
          }
        }
        final inner = sub(child);
        imports.add('org.petitparser.core.parser.action.map');
        return isBraceLambda ? '$inner.map $resolved' : '$inner.map($resolved)';
      }
      final childListSeq =
          kind == ActionKind.castList ||
          (listSequence && kind == ActionKind.where);
      final inner = sub(child, listSeq: childListSeq);
      return switch (kind) {
        ActionKind.map => throw StateError('unreachable'),
        ActionKind.where => () {
          imports.add('org.petitparser.core.parser.action.filter');
          if (message != null) {
            final escaped = _escapeKotlinString(message);
            return isBraceLambda
                ? '$inner.filter("$escaped") $resolved'
                : '$inner.filter($resolved, message = "$escaped")';
          }
          return isBraceLambda
              ? '$inner.filter $resolved'
              : '$inner.filter($resolved)';
        }(),
        ActionKind.cast => () {
          imports.add('org.petitparser.core.parser.action.cast');
          return '$inner.cast<$resolved>()';
        }(),
        ActionKind.castList => () {
          imports.add('org.petitparser.core.parser.action.castList');
          return '$inner.castList<$resolved>()';
        }(),
        ActionKind.constant => () {
          imports.add('org.petitparser.core.parser.action.constant');
          return '$inner.constant($resolved)';
        }(),
        ActionKind.callCC => () {
          imports.add('org.petitparser.core.parser.action.callCC');
          return isBraceLambda
              ? '$inner.callCC $resolved'
              : '$inner.callCC($resolved)';
        }(),
      };
  }
}

(String, GrammarExpr) _unwrapKotlinComments(GrammarExpr expr) {
  final comments = StringBuffer();
  var current = expr;
  while (current is CommentExpr) {
    comments.write('/* ${_sanitizeKotlinDocLine(current.comment)} */ ');
    current = current.child;
  }
  return (comments.toString(), current);
}

int? _inferKotlinLambdaArity(String code) {
  final s = code.trim();
  if (s.startsWith('{') && s.endsWith('}')) {
    return _inferKotlinBraceLambdaArity(s);
  }
  if (s.startsWith('fun')) {
    var i = 3;
    while (i < s.length && _isKotlinWs(s.codeUnitAt(i))) {
      i++;
    }
    if (i < s.length && s.codeUnitAt(i) == 0x28 /* ( */ ) {
      return _countKotlinParenParams(s, i);
    }
  }
  return null;
}

int _inferKotlinBraceLambdaArity(String s) {
  final end = s.length - 1;
  var parenDepth = 0;
  var angleDepth = 0;
  var braceDepth = 0;
  var bracketDepth = 0;
  var commas = 0;
  var hasToken = false;
  var i = 1;
  while (i < end) {
    final c = s.codeUnitAt(i);
    if (_isKotlinWs(c)) {
      i++;
      continue;
    }
    // Line comment
    if (c == 0x2F && i + 1 < end && s.codeUnitAt(i + 1) == 0x2F) {
      i += 2;
      while (i < end && s.codeUnitAt(i) != 0x0A) {
        i++;
      }
      continue;
    }
    // Nested block comment
    if (c == 0x2F && i + 1 < end && s.codeUnitAt(i + 1) == 0x2A) {
      var depth = 1;
      i += 2;
      while (i + 1 < end && depth > 0) {
        final a = s.codeUnitAt(i);
        final b = s.codeUnitAt(i + 1);
        if (a == 0x2F && b == 0x2A) {
          depth++;
          i += 2;
        } else if (a == 0x2A && b == 0x2F) {
          depth--;
          i += 2;
        } else {
          i++;
        }
      }
      continue;
    }
    final atTop =
        parenDepth == 0 &&
        angleDepth == 0 &&
        braceDepth == 0 &&
        bracketDepth == 0;
    // String or char literal
    if (c == 0x22 || c == 0x27) {
      if (atTop) return 1;
      i = _skipKotlinStringOrChar(s, i, end);
      continue;
    }
    if (atTop &&
        c == 0x2D /* - */ &&
        i + 1 < end &&
        s.codeUnitAt(i + 1) == 0x3E /* > */ ) {
      return hasToken ? commas + 1 : 0;
    }
    if (atTop && c == 0x3B /* ; */ ) {
      return 1;
    }
    if (atTop && c == 0x2C /* , */ ) {
      commas++;
      i++;
      continue;
    }
    if (atTop) hasToken = true;
    switch (c) {
      case 0x28: // (
        parenDepth++;
      case 0x29: // )
        if (parenDepth > 0) parenDepth--;
      case 0x3C: // <
        angleDepth++;
      case 0x3E: // >
        if (angleDepth > 0) angleDepth--;
      case 0x7B: // {
        braceDepth++;
      case 0x7D: // }
        if (braceDepth > 0) braceDepth--;
      case 0x5B: // [
        bracketDepth++;
      case 0x5D: // ]
        if (bracketDepth > 0) bracketDepth--;
    }
    i++;
  }
  return 1;
}

int? _countKotlinParenParams(String s, int openParen) {
  final len = s.length;
  var depth = 0;
  var angleDepth = 0;
  var commas = 0;
  var hasToken = false;
  var i = openParen + 1;
  while (i < len) {
    final c = s.codeUnitAt(i);
    if (_isKotlinWs(c)) {
      i++;
      continue;
    }
    if (c == 0x22 || c == 0x27) {
      i = _skipKotlinStringOrChar(s, i, len);
      continue;
    }
    if (c == 0x28) {
      depth++;
      hasToken = true;
    } else if (c == 0x29) {
      if (depth == 0) return hasToken ? commas + 1 : 0;
      depth--;
    } else if (c == 0x3C) {
      angleDepth++;
      hasToken = true;
    } else if (c == 0x3E) {
      if (angleDepth > 0) angleDepth--;
    } else if (c == 0x2C && depth == 0 && angleDepth == 0) {
      commas++;
    } else {
      hasToken = true;
    }
    i++;
  }
  return null;
}

int _skipKotlinStringOrChar(String s, int pos, int end) {
  final q = s.codeUnitAt(pos);
  final isTriple =
      q == 0x22 &&
      pos + 2 < end &&
      s.codeUnitAt(pos + 1) == 0x22 &&
      s.codeUnitAt(pos + 2) == 0x22;
  var i = pos + (isTriple ? 3 : 1);
  while (i < end) {
    final c = s.codeUnitAt(i);
    if (!isTriple && c == 0x5C && i + 1 < end) {
      i += 2;
    } else if (isTriple) {
      if (c == 0x22 &&
          i + 2 < end &&
          s.codeUnitAt(i + 1) == 0x22 &&
          s.codeUnitAt(i + 2) == 0x22) {
        return i + 3;
      }
      i++;
    } else {
      i++;
      if (c == q) return i;
    }
  }
  return end;
}

bool _isKotlinWs(int c) => c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D;

bool _isKotlinListType(String? type) {
  if (type == null) return false;
  final trimmed = type.trim();
  return trimmed.startsWith('List<') ||
      trimmed.startsWith('MutableList<') ||
      trimmed.startsWith('ArrayList<');
}

bool _isKotlinListExpr(
  GrammarExpr expr, {
  required Map<String, String> paramMap,
  required Map<String, String?> paramTypes,
  required Map<String, String?> ruleTypes,
  required bool emitLiveActions,
}) {
  switch (expr) {
    case SequenceExpr(:final children):
      if (children.length == 1) {
        return _isKotlinListExpr(
          children.first,
          paramMap: paramMap,
          paramTypes: paramTypes,
          ruleTypes: ruleTypes,
          emitLiveActions: emitLiveActions,
        );
      }
      return children.length >= 2;
    case ChoiceExpr(:final children):
      return children.isNotEmpty &&
          children.every(
            (c) => _isKotlinListExpr(
              c,
              paramMap: paramMap,
              paramTypes: paramTypes,
              ruleTypes: ruleTypes,
              emitLiveActions: emitLiveActions,
            ),
          );
    case RepeatExpr(:final asString):
      return !asString;
    case PermuteExpr():
      return true;
    case CommentExpr(:final child):
      return _isKotlinListExpr(
        child,
        paramMap: paramMap,
        paramTypes: paramTypes,
        ruleTypes: ruleTypes,
        emitLiveActions: emitLiveActions,
      );
    case ModifierExpr(:final child, :final kind):
      return switch (kind) {
        GrammarModifier.trim ||
        GrammarModifier.end ||
        GrammarModifier.skip ||
        GrammarModifier.label => _isKotlinListExpr(
          child,
          paramMap: paramMap,
          paramTypes: paramTypes,
          ruleTypes: ruleTypes,
          emitLiveActions: emitLiveActions,
        ),
        GrammarModifier.flatten || GrammarModifier.token => false,
      };
    case ActionExpr(:final child, :final kind, :final code):
      if (!emitLiveActions || code.trim().isEmpty) {
        return _isKotlinListExpr(
          child,
          paramMap: paramMap,
          paramTypes: paramTypes,
          ruleTypes: ruleTypes,
          emitLiveActions: emitLiveActions,
        );
      }
      if (kind == ActionKind.castList) return true;
      if (kind == ActionKind.where) {
        return _isKotlinListExpr(
          child,
          paramMap: paramMap,
          paramTypes: paramTypes,
          ruleTypes: ruleTypes,
          emitLiveActions: emitLiveActions,
        );
      }
      return false;
    case RefExpr(:final name, :final arguments):
      if (arguments.isEmpty && paramMap.containsKey(name)) {
        return _isKotlinListType(paramTypes[name]);
      }
      return _isKotlinListType(ruleTypes[name]);
    default:
      return false;
  }
}

String _escapeKotlinChar(int code) => switch (code) {
  0x0A => r'\n',
  0x0D => r'\r',
  0x09 => r'\t',
  0x08 => r'\b',
  0x27 => r"\'",
  0x5C => r'\\',
  _ when code < 0x20 || code >= 0x7F =>
    '\\u${code.toRadixString(16).padLeft(4, '0')}',
  _ => String.fromCharCode(code),
};

String _escapeKotlinString(String value) {
  final buffer = StringBuffer();
  for (final code in value.codeUnits) {
    switch (code) {
      case 0x0A:
        buffer.write(r'\n');
      case 0x0D:
        buffer.write(r'\r');
      case 0x09:
        buffer.write(r'\t');
      case 0x08:
        buffer.write(r'\b');
      case 0x22: // "
        buffer.write(r'\"');
      case 0x24: // $
        buffer.write(r'\$');
      case 0x5C: // \
        buffer.write(r'\\');
      default:
        if (code < 0x20 ||
            (code >= 0x7F && code <= 0x9F) ||
            (code >= 0xD800 && code <= 0xDFFF) ||
            code >= 0xFFFE) {
          buffer.write(r'\u');
          buffer.write(code.toRadixString(16).padLeft(4, '0'));
        } else {
          buffer.writeCharCode(code);
        }
    }
  }
  return buffer.toString();
}
