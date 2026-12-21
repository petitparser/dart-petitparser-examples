import 'compiler.dart';
import 'exporter_utils.dart';
import 'model.dart';

/// Exports a [GrammarModel] as idiomatic Java PetitParser
/// (`org.petitparser.tools.GrammarDefinition`) source code.
///
/// Targets <https://github.com/petitparser/java-petitparser>. Non-parameterized
/// productions are registered in the constructor via `def(name, parser)` and
/// referenced via `ref(name)`. Parameterized productions are emitted as
/// `protected Parser` helper methods.
///
/// When [includeActions] is `true` (default) and [model] targets Java (or has
/// no explicit language), `header`, `member`, generic parameters, and actions
/// (`.map`, `.where`, `.cast`, `.castList`, `.constant`, `.callCC`) are emitted
/// as live Java code. When [model] targets a different language, foreign
/// headers, members, and actions are emitted as comments so the exported Java
/// remains compilable.
String exportJavaGrammar(
  GrammarModel model, {
  String? className,
  bool includeImports = true,
  bool includeActions = true,
}) {
  final isJava = model.matchesLanguage('java');
  final emitLiveActions = includeActions && isJava;
  final emitForeignComments = includeActions && !isJava;
  final foreignLang = model.language ?? 'foreign';

  final resolvedClass = _sanitizeJavaClassName(
    model.resolveClassName(overrideClassName: className),
  );
  final seenRuleNames = <String>{};
  final uniqueRules = [
    for (final rule in model.rules)
      if (seenRuleNames.add(rule.name)) rule,
  ];
  final paramRules = [
    for (final rule in uniqueRules)
      if (rule.parameters.isNotEmpty) rule,
  ];
  final regularRules = [
    for (final rule in uniqueRules)
      if (rule.parameters.isEmpty) rule,
  ];
  final helperNameMap = _buildJavaMethodNameMap(paramRules);
  final imports = <String>{
    'org.petitparser.parser.Parser',
    'org.petitparser.tools.GrammarDefinition',
  };

  final headerPackages = <String>[];
  final headerImports = <String>[];
  final headerDecls = <String>[];
  if (emitLiveActions) {
    for (final header in model.headers) {
      if (header.trim().isEmpty) continue;
      _splitJavaHeader(header, headerPackages, headerImports, headerDecls);
    }
  }

  final ctorBody = StringBuffer();
  final startName = model.effectiveStartRule;
  final hasRegularStartTarget =
      startName != null && regularRules.any((r) => r.name == startName);
  final needsSyntheticStart = hasRegularStartTarget && startName != 'start';
  final regularNameMap = <String, String>{};
  if (needsSyntheticStart && regularRules.any((r) => r.name == 'start')) {
    final usedNames = {for (final r in regularRules) r.name, 'start'};
    var renamed = 'startRule';
    var idx = 2;
    while (!usedNames.add(renamed)) {
      renamed = 'startRule_$idx';
      idx++;
    }
    regularNameMap['start'] = renamed;
  }
  if (needsSyntheticStart) {
    final mappedStart = regularNameMap[startName] ?? startName;
    ctorBody.writeln(
      '    def("start", ref("${_escapeJavaString(mappedStart)}"));',
    );
    if (regularRules.isNotEmpty) {
      ctorBody.writeln();
    }
  }

  for (var i = 0; i < regularRules.length; i++) {
    final rule = regularRules[i];
    if (i > 0) ctorBody.writeln();
    final doc = rule.docComment;
    if (doc != null && doc.isNotEmpty) {
      for (final line in doc.split('\n')) {
        ctorBody.writeln(
          line.isEmpty ? '    //' : '    // ${_sanitizeJavaCommentLine(line)}',
        );
      }
    }
    final exprCode = _emitJavaExpr(
      rule.expression,
      paramMap: const {},
      regularNameMap: regularNameMap,
      helperNameMap: helperNameMap,
      imports: imports,
      emitLiveActions: emitLiveActions,
      emitForeignComments: emitForeignComments,
      foreignLang: foreignLang,
    );
    final defName = regularNameMap[rule.name] ?? rule.name;
    ctorBody.writeln('    def("${_escapeJavaString(defName)}", $exprCode);');
  }

  final helperMethods = StringBuffer();
  if (emitLiveActions) {
    for (final member in model.members) {
      if (member.trim().isEmpty) continue;
      helperMethods.writeln();
      for (final line in member.trimRight().split('\n')) {
        helperMethods.writeln(line.isEmpty ? '' : '  $line');
      }
    }
  } else if (emitForeignComments) {
    for (final member in model.members) {
      final trimmed = member.trim();
      if (trimmed.isEmpty) continue;
      helperMethods
        ..writeln()
        ..writeln('  // $foreignLang member:');
      for (final line in trimmed.split('\n')) {
        helperMethods.writeln(
          line.isEmpty ? '  //' : '  // ${_sanitizeJavaCommentLine(line)}',
        );
      }
    }
  }

  for (final rule in paramRules) {
    final methodName =
        helperNameMap[rule.name] ?? _sanitizeJavaIdentifier(rule.name);
    helperMethods.writeln();
    final doc = rule.docComment;
    if (doc != null && doc.isNotEmpty) {
      helperMethods.writeln('  /**');
      for (final line in doc.split('\n')) {
        helperMethods.writeln('   * ${_sanitizeJavaDocLine(line)}');
      }
      helperMethods.writeln('   */');
    }
    final genericRaw = emitLiveActions ? rule.generic : null;
    final generic = _formatJavaGeneric(genericRaw);
    final genericPrefix = generic.isEmpty ? '' : '$generic ';
    final typeParams = _extractJavaTypeParams(genericRaw);
    final paramMap = _buildJavaParamMap(rule.parameterNames);
    final paramsSig = rule.parameters
        .map((p) => 'Parser ${paramMap[p.name]}')
        .join(', ');
    final exprCode = _emitJavaExpr(
      rule.expression,
      paramMap: paramMap,
      regularNameMap: regularNameMap,
      helperNameMap: helperNameMap,
      imports: imports,
      emitLiveActions: emitLiveActions,
      emitForeignComments: emitForeignComments,
      foreignLang: foreignLang,
      typeParams: typeParams,
    );
    helperMethods
      ..writeln('  protected ${genericPrefix}Parser $methodName($paramsSig) {')
      ..writeln('    return $exprCode;')
      ..writeln('  }');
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
        for (final imp in imports) 'import $imp;',
      ...headerImports,
    }.toList()..sort();
    for (final imp in allImports) {
      buffer.writeln(imp);
    }
    buffer.writeln();
  }

  if (emitForeignComments) {
    for (final header in model.headers) {
      final trimmed = header.trim();
      if (trimmed.isEmpty) continue;
      buffer.writeln('// $foreignLang header:');
      for (final line in trimmed.split('\n')) {
        buffer.writeln(
          line.isEmpty ? '//' : '// ${_sanitizeJavaCommentLine(line)}',
        );
      }
      buffer.writeln();
    }
  }

  final grammarDoc = model.docComment;
  if (grammarDoc != null && grammarDoc.isNotEmpty) {
    buffer.writeln('/**');
    for (final line in grammarDoc.split('\n')) {
      buffer.writeln(' * ${_sanitizeJavaDocLine(line)}');
    }
    buffer.writeln(' */');
  }
  buffer
    ..writeln('public class $resolvedClass extends GrammarDefinition {')
    ..writeln()
    ..writeln('  public $resolvedClass() {')
    ..write(ctorBody)
    ..writeln('  }')
    ..write(helperMethods)
    ..writeln('}');
  for (final decl in headerDecls) {
    buffer
      ..writeln()
      ..writeln(decl);
  }
  return buffer.toString();
}

final _javaPackageLine = RegExp(
  r'^\s*package\s+[^;]+;\s*(?://.*|/\*.*\*/\s*)?$',
);
final _javaImportLine = RegExp(
  r'^\s*import\s+(?:static\s+)?[^;]+;\s*(?://.*|/\*.*\*/\s*)?$',
);
final _javaNonIdentChars = RegExp(r'[^A-Za-z0-9_]');
final _javaWhitespaceSplit = RegExp(r'\s+');

final _javaUnicodeBackslashes = RegExp(r'(\\+)(?=u)');

void _splitJavaHeader(
  String raw,
  List<String> packages,
  List<String> imports,
  List<String> declarations,
) {
  final declLines = <String>[];
  final pendingComments = <String>[];
  var inHeader = true;
  var inBlockComment = false;
  for (final line in raw.trim().split('\n')) {
    final trimmed = line.trim();
    if (inHeader) {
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
      if (_javaPackageLine.hasMatch(line)) {
        pendingComments.clear();
        if (!packages.contains(trimmed)) packages.add(trimmed);
        continue;
      }
      if (_javaImportLine.hasMatch(line)) {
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

const _javaReservedWords = <String>{
  'abstract',
  'assert',
  'boolean',
  'break',
  'byte',
  'case',
  'catch',
  'char',
  'class',
  'const',
  'continue',
  'default',
  'do',
  'double',
  'else',
  'enum',
  'extends',
  'false',
  'final',
  'finally',
  'float',
  'for',
  'goto',
  'if',
  'implements',
  'import',
  'instanceof',
  'int',
  'interface',
  'long',
  'native',
  'new',
  'null',
  'package',
  'private',
  'protected',
  'public',
  'return',
  'short',
  'static',
  'strictfp',
  'super',
  'switch',
  'synchronized',
  'this',
  'throw',
  'throws',
  'transient',
  'true',
  'try',
  'void',
  'volatile',
  'while',
  // Disallowed as a standalone identifier since Java 9.
  '_',
  // Reserved GrammarDefinition method names that would collide with helpers.
  'def',
  'redef',
  'ref',
  'action',
  'build',
  'production',
};

Map<String, String> _buildJavaMethodNameMap(List<GrammarRule> rules) =>
    buildUniqueNameMap(rules, (rule) => rule.name, _sanitizeJavaIdentifier);

Map<String, String> _buildJavaParamMap(List<String> params) =>
    buildUniqueNameMap(params, (p) => p, _sanitizeJavaIdentifier);

String _sanitizeJavaIdentifier(String raw) {
  var cleaned = raw.replaceAll('-', '_').replaceAll(_javaNonIdentChars, '_');
  if (cleaned.isEmpty) return 'rule';
  final first = cleaned.codeUnitAt(0);
  if (first >= 0x30 && first <= 0x39) {
    cleaned = 'r_$cleaned';
  }
  if (_javaReservedWords.contains(cleaned)) {
    cleaned = '${cleaned}Rule';
  }
  return cleaned;
}

String _formatJavaGeneric(String? raw) {
  final trimmed = raw?.trim();
  if (trimmed == null || trimmed.isEmpty) return '';
  if (trimmed.startsWith('<') && trimmed.endsWith('>')) return trimmed;
  return '<$trimmed>';
}

const _javaPrimitiveTypes = <String>{
  'boolean',
  'byte',
  'char',
  'short',
  'int',
  'long',
  'float',
  'double',
  'void',
};

final _javaClassLiteralType = RegExp(r'^[A-Za-z_$][A-Za-z0-9_$.]*(?:\[\])*$');

Set<String> _extractJavaTypeParams(String? raw) {
  final trimmed = raw?.trim();
  if (trimmed == null || trimmed.isEmpty) return const {};
  final inner = trimmed.startsWith('<') && trimmed.endsWith('>')
      ? trimmed.substring(1, trimmed.length - 1)
      : trimmed;
  final result = <String>{};
  var depth = 0;
  final current = StringBuffer();
  void flush() {
    final token = current.toString().trim();
    current.clear();
    if (token.isEmpty) return;
    final name = token.split(_javaWhitespaceSplit).first;
    if (name.isNotEmpty) result.add(name);
  }

  for (var i = 0; i < inner.length; i++) {
    final ch = inner[i];
    if (ch == '<') {
      depth++;
      current.write(ch);
    } else if (ch == '>') {
      if (depth > 0) depth--;
      current.write(ch);
    } else if (ch == ',' && depth == 0) {
      flush();
    } else {
      current.write(ch);
    }
  }
  flush();
  return result;
}

bool _canUseJavaClassLiteral(String type, Set<String> typeParams) {
  final trimmed = type.trim();
  if (trimmed.isEmpty) return false;
  if (_javaPrimitiveTypes.contains(trimmed)) return false;
  if (typeParams.contains(trimmed)) return false;
  return _javaClassLiteralType.hasMatch(trimmed);
}

String _sanitizeJavaClassName(String raw) => sanitizeExporterClassName(
  raw,
  nonIdentChars: _javaNonIdentChars,
  fallback: 'CustomGrammarDefinition',
  reserved: const {'GrammarDefinition'},
);

String _escapeJavaUnicodeInComment(String line) => line.replaceAllMapped(
  _javaUnicodeBackslashes,
  (m) => m[1]!.length.isOdd ? '${m[1]}\\' : m[1]!,
);

String _sanitizeJavaCommentLine(String line) =>
    _escapeJavaUnicodeInComment(line);

String _sanitizeJavaDocLine(String line) =>
    _escapeJavaUnicodeInComment(line).replaceAll('*/', '* /');

String _formatJavaForeignActionComment(String lang, ActionExpr action) {
  final safeCode = _sanitizeJavaDocLine(
    action.code.trim().replaceAll('\r\n', ' ').replaceAll('\n', ' '),
  );
  final desc = switch (action.kind) {
    ActionKind.map => '.map { $safeCode }',
    ActionKind.where =>
      action.message == null
          ? '.where { $safeCode }'
          : ".where({ $safeCode }, message: '${_sanitizeJavaDocLine(action.message!)}')",
    ActionKind.cast => '.cast<$safeCode>()',
    ActionKind.castList => '.castList<$safeCode>()',
    ActionKind.constant => '.constant { $safeCode }',
    ActionKind.callCC => '.callCC { $safeCode }',
  };
  return '/* $lang $desc */';
}

String _emitJavaExpr(
  GrammarExpr expr, {
  required Map<String, String> paramMap,
  required Map<String, String> regularNameMap,
  required Map<String, String> helperNameMap,
  required Set<String> imports,
  required bool emitLiveActions,
  required bool emitForeignComments,
  required String foreignLang,
  Set<String> typeParams = const {},
  bool listSequence = false,
}) {
  String sub(GrammarExpr e, {bool listSeq = false}) => _emitJavaExpr(
    e,
    paramMap: paramMap,
    regularNameMap: regularNameMap,
    helperNameMap: helperNameMap,
    imports: imports,
    emitLiveActions: emitLiveActions,
    emitForeignComments: emitForeignComments,
    foreignLang: foreignLang,
    typeParams: typeParams,
    listSequence: listSeq,
  );

  switch (expr) {
    case RefExpr(:final name, :final arguments):
      if (arguments.isEmpty && paramMap.containsKey(name)) {
        return paramMap[name]!;
      }
      if (arguments.isEmpty) {
        final target = regularNameMap[name] ?? name;
        return 'ref("${_escapeJavaString(target)}")';
      }
      final method = helperNameMap[name] ?? _sanitizeJavaIdentifier(name);
      final args = arguments.map(sub).join(', ');
      return '$method($args)';

    case StringLiteralExpr(:final value, :final ignoreCase):
      if (value.length == 1 && !ignoreCase) {
        imports.add('org.petitparser.parser.primitive.CharacterParser');
        return "CharacterParser.of('${_escapeJavaChar(value.codeUnitAt(0))}')";
      }
      imports.add('org.petitparser.parser.primitive.StringParser');
      final escaped = _escapeJavaString(value);
      return ignoreCase
          ? 'StringParser.ofIgnoringCase("$escaped")'
          : 'StringParser.of("$escaped")';

    case CharClassExpr(:final pattern):
      imports.add('org.petitparser.parser.primitive.CharacterParser');
      try {
        final normalized = normalizeCharClassPattern(pattern);
        if (normalized == null) return "CharacterParser.of('^')";
        return 'CharacterParser.pattern("${_escapeJavaString(normalized)}")';
      } on FormatException {
        return 'CharacterParser.pattern("${_escapeJavaString(pattern)}")';
      }

    case BuiltinCharExpr(:final kind):
      switch (kind) {
        case BuiltinChar.any:
          imports.add('org.petitparser.parser.primitive.CharacterParser');
          return 'CharacterParser.any()';
        case BuiltinChar.digit:
          imports.add('org.petitparser.parser.primitive.CharacterParser');
          return 'CharacterParser.digit()';
        case BuiltinChar.letter:
          imports.add('org.petitparser.parser.primitive.CharacterParser');
          return 'CharacterParser.letter()';
        case BuiltinChar.word:
          imports.add('org.petitparser.parser.primitive.CharacterParser');
          return 'CharacterParser.word()';
        case BuiltinChar.whitespace:
          imports.add('org.petitparser.parser.primitive.CharacterParser');
          return 'CharacterParser.whitespace()';
        case BuiltinChar.uppercase:
          imports.add('org.petitparser.parser.primitive.CharacterParser');
          return 'CharacterParser.upperCase()';
        case BuiltinChar.lowercase:
          imports.add('org.petitparser.parser.primitive.CharacterParser');
          return 'CharacterParser.lowerCase()';
        case BuiltinChar.newline:
          imports.add('org.petitparser.parser.primitive.NewlineParser');
          return 'NewlineParser.INSTANCE';
        case BuiltinChar.eof:
          imports.add('org.petitparser.parser.combinators.EndOfInputParser');
          return 'new EndOfInputParser("end of input expected")';
        case BuiltinChar.epsilon:
          imports.add('org.petitparser.parser.primitive.EpsilonParser');
          return 'EpsilonParser.INSTANCE';
        case BuiltinChar.position:
          imports.add('org.petitparser.parser.primitive.PositionParser');
          return 'PositionParser.INSTANCE';
      }

    case FailureExpr(:final message):
      imports.add('org.petitparser.parser.primitive.FailureParser');
      return 'FailureParser.withMessage("${_escapeJavaString(message)}")';

    case SequenceExpr(:final children):
      final items = children.map(sub).toList();
      if (items.isEmpty) {
        imports.add('org.petitparser.parser.primitive.EpsilonParser');
        return 'EpsilonParser.INSTANCE';
      }
      if (items.length == 1) return items.first;
      if (!listSequence && items.length <= 9) {
        return 'Parser.seq(${items.join(', ')})';
      }
      imports.add('org.petitparser.parser.combinators.SequenceParser');
      return 'new SequenceParser(${items.join(', ')})';

    case ChoiceExpr(:final children, :final failureJoiner):
      final items = children.map((c) => sub(c, listSeq: listSequence)).toList();
      if (items.isEmpty) {
        imports.add('org.petitparser.parser.primitive.FailureParser');
        return 'FailureParser.withMessage("empty choice")';
      }
      if (items.length == 1) return items.first;
      final joinerComment = failureJoiner == ChoiceFailureJoiner.selectLast
          ? ''
          : ' /* failureJoiner: ${failureJoiner.name} */';
      if (items.length == 2) {
        return '${items[0]}.or(${items[1]})$joinerComment';
      }
      if (items.length <= 9) {
        return 'Parser.or(${items.join(', ')})$joinerComment';
      }
      imports.add('org.petitparser.parser.combinators.ChoiceParser');
      return 'new ChoiceParser(${items.join(', ')})$joinerComment';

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
          (0, null) => '$inner.star()',
          (1, null) => '$inner.plus()',
          (final n, final m) when n == m => '$inner.times($n)',
          (final n, null) => () {
            imports.add('org.petitparser.parser.repeating.RepeatingParser');
            return '$inner.repeat($n, RepeatingParser.UNBOUNDED)';
          }(),
          (final n, final m) => '$inner.repeat($n, $m)',
        };
      } else {
        final String limitCode;
        if (limit == null) {
          imports.add('org.petitparser.parser.combinators.EndOfInputParser');
          limitCode = 'new EndOfInputParser("end of input expected")';
        } else {
          limitCode = sub(limit);
        }
        final suffix = mode == RepeatMode.greedy ? 'Greedy' : 'Lazy';
        repeated = switch ((min, max)) {
          (0, null) => '$inner.star$suffix($limitCode)',
          (1, null) => '$inner.plus$suffix($limitCode)',
          (final n, null) => () {
            imports.add('org.petitparser.parser.repeating.RepeatingParser');
            return '$inner.repeat$suffix($limitCode, $n, RepeatingParser.UNBOUNDED)';
          }(),
          (final n, final m) => '$inner.repeat$suffix($limitCode, $n, $m)',
        };
      }
      if (asString) {
        return message == null
            ? '$repeated.flatten()'
            : '$repeated.flatten("${_escapeJavaString(message)}")';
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
        baseCode = '$elem.starSeparated($sep)';
      } else if (min == 1 && max == null) {
        baseCode = '$elem.plusSeparated($sep)';
      } else if (max != null && min == max) {
        baseCode = '$elem.timesSeparated($sep, $min)';
      } else if (max == null) {
        imports.add('org.petitparser.parser.repeating.RepeatingParser');
        baseCode =
            '$elem.repeatSeparated($sep, $min, RepeatingParser.UNBOUNDED)';
      } else {
        baseCode = '$elem.repeatSeparated($sep, $min, $max)';
      }
      return optionalSeparatorAtEnd
          ? '$baseCode.skip(null, $sep.optional())'
          : baseCode;

    case OptionalExpr(:final child, :final defaultValue):
      final inner = sub(child);
      if (defaultValue != null && defaultValue.trim().isNotEmpty) {
        if (emitLiveActions) {
          return '$inner.optionalWith(${defaultValue.trim()})';
        }
        if (emitForeignComments) {
          final safe = _sanitizeJavaDocLine(
            defaultValue.trim().replaceAll('\r\n', ' ').replaceAll('\n', ' '),
          );
          return '$inner.optional() /* $foreignLang .optionalWith { $safe } */';
        }
      }
      return '$inner.optional()';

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
          if (before != null && (after == null || before == after)) {
            return '$inner.trim(${sub(before)})';
          }
          if (before == null && after != null) {
            imports.add('org.petitparser.parser.primitive.CharacterParser');
            return '$inner.trim(CharacterParser.whitespace(), ${sub(after)})';
          }
          return '$inner.trim(${sub(before!)}, ${sub(after!)})';
        }(),
        GrammarModifier.flatten =>
          message == null
              ? '$inner.flatten()'
              : '$inner.flatten("${_escapeJavaString(message)}")',
        GrammarModifier.token => '$inner.token()',
        GrammarModifier.end =>
          message == null
              ? '$inner.end()'
              : '$inner.end("${_escapeJavaString(message)}")',
        GrammarModifier.skip => () {
          final beforeCode = before == null ? 'null' : sub(before);
          final afterCode = after == null ? 'null' : sub(after);
          return '$inner.skip($beforeCode, $afterCode)';
        }(),
        GrammarModifier.label =>
          label == null
              ? inner
              : '$inner.labeled("${_escapeJavaString(label)}")',
      };

    case PickExpr(:final child, :final index):
      return '${sub(child, listSeq: true)}.pick($index)';

    case PermuteExpr(:final child, :final indexes):
      return '${sub(child, listSeq: true)}.permute(${indexes.join(', ')})';

    case CommentExpr(:final child, :final comment):
      return '/* ${_sanitizeJavaDocLine(comment)} */ ${sub(child, listSeq: listSequence)}';

    case ActionExpr(:final child, :final kind, :final code, :final message):
      if (!emitLiveActions) {
        final inner = sub(child, listSeq: listSequence);
        if (emitForeignComments && code.trim().isNotEmpty) {
          return '$inner ${_formatJavaForeignActionComment(foreignLang, expr)}';
        }
        return inner;
      }
      final trimmed = code.trim();
      if (trimmed.isEmpty) {
        return sub(child, listSeq: listSequence);
      }
      final childListSeq =
          kind == ActionKind.castList ||
          (listSequence && kind == ActionKind.where);
      final inner = sub(child, listSeq: childListSeq);
      return switch (kind) {
        ActionKind.map => '$inner.map($trimmed)',
        ActionKind.where =>
          message == null
              ? '$inner.where($trimmed)'
              : '$inner.where($trimmed, "${_escapeJavaString(message)}")',
        ActionKind.cast =>
          _canUseJavaClassLiteral(trimmed, typeParams)
              ? '$inner.cast($trimmed.class)'
              : '$inner.<$trimmed>cast()',
        ActionKind.castList =>
          _canUseJavaClassLiteral(trimmed, typeParams)
              ? '$inner.castList($trimmed.class)'
              : '$inner.<$trimmed>castList()',
        ActionKind.constant => '$inner.constant($trimmed)',
        ActionKind.callCC => '$inner.callCC($trimmed)',
      };
  }
}

String _escapeJavaChar(int code) => switch (code) {
  0x0A => r'\n',
  0x0D => r'\r',
  0x09 => r'\t',
  0x0C => r'\f',
  0x08 => r'\b',
  0x27 => r"\'",
  0x5C => r'\\',
  _ when code < 0x20 || code >= 0x7F =>
    '\\u${code.toRadixString(16).padLeft(4, '0')}',
  _ => String.fromCharCode(code),
};

String _escapeJavaString(String value) {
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
      case 0x22: // "
        buffer.write(r'\"');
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
