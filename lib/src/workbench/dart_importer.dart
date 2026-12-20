import 'package:petitparser/petitparser.dart';

import '../../dart.dart';
import 'dart_exporter.dart' show inferDartLambdaArity;
import 'dart_printer.dart';
import 'model.dart';

/// Imports a Dart `GrammarDefinition` (or mixin / top-level PetitParser
/// definitions) into a [GrammarModel] using `lib/dart.dart`.
///
/// Supports:
/// - Single classes extending `GrammarDefinition`,
/// - Modular grammar `mixin` declarations (both standalone and concatenated
///   with a `GrammarDefinition` class across multiple files),
/// - Top-level `Parser` variables and immediately invoked `ExpressionBuilder`
///   functions,
/// - Full `ExpressionBuilder` translation into precedence-tiered rules
///   (preserving operator and wrapper callbacks),
/// - Polymorphic `token(...)` / `keyword(...)` / `bracket(...)` helpers, and
/// - Full round-tripping of definition name (`@name`), language (`@lang`),
///   imports/top-level helpers (`@header`), class members (`@member`), doc
///   comments, rule/parameter `@type`, `@generic`, portable `@pick`/`@permute`/
///   `position`, and host-language actions (`@map`, `@where`, `@cast`,
///   `@castList`, `@constant`, `@callCC`).
GrammarModel importDartGrammar(String source) {
  final units = _parseDartUnits(source);
  if (units case _ParseFailure(:final message)) {
    return GrammarModel(
      name: 'Grammar',
      rules: const [],
      diagnostics: [ImportDiagnostic(DiagnosticSeverity.error, message)],
    );
  }
  final docs = _extractDartDocComments([source]);
  return _importCompilationUnits((units as _ParsedUnits).units, docs);
}

/// Imports multiple Dart source files (such as a `GrammarDefinition` class and
/// its supporting `mixin` files) into a single merged [GrammarModel].
GrammarModel importDartGrammarFiles(Iterable<String> sources) {
  final sourceList = [
    for (final source in sources)
      if (source.trim().isNotEmpty) source,
  ];
  final units = <CompilationUnitNode>[];
  for (final source in sourceList) {
    final parsed = _parseDartUnits(source);
    if (parsed case _ParseFailure(:final message)) {
      return GrammarModel(
        name: 'Grammar',
        rules: const [],
        diagnostics: [ImportDiagnostic(DiagnosticSeverity.error, message)],
      );
    }
    units.addAll((parsed as _ParsedUnits).units);
  }
  final docs = _extractDartDocComments(sourceList);
  return _importCompilationUnits(units, docs);
}

sealed class _ParseOutcome {
  const new();
}

final class _ParsedUnits extends _ParseOutcome {
  const new(this.units);
  final List<CompilationUnitNode> units;
}

final class _ParseFailure extends _ParseOutcome {
  const new(this.message);
  final String message;
}

_ParseOutcome _parseDartUnits(String source) {
  try {
    return _ParsedUnits([parseDart(source)]);
  } on ParserException catch (firstError) {
    // Support pasting multiple concatenated Dart files (where `import` /
    // `library` / `export` / `part` directives appear mid-file).
    final hoisted = _hoistInterleavedDirectives(source);
    if (hoisted != null) {
      try {
        return _ParsedUnits([parseDart(hoisted)]);
      } on ParserException {
        // Fall through to original error message.
      }
    }
    return _ParseFailure(
      'Dart parse error at ${firstError.failure.toPositionString()}: '
      '${firstError.message}',
    );
  }
}

final _directiveLinePattern = RegExp(
  r'^\s*(?:import|export|part|library)\b[^;]*;\s*$',
);

String? _hoistInterleavedDirectives(String source) {
  final lines = source.split('\n');
  final directives = <String>[];
  final seenDirectives = <String>{};
  final body = <String>[];
  var seenNonDirective = false;
  var hadInterleavedDirective = false;

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final trimmed = line.trim();
    if (_directiveLinePattern.hasMatch(line)) {
      if (seenNonDirective) {
        hadInterleavedDirective = true;
      }
      if (!trimmed.startsWith('library ') &&
          !trimmed.startsWith('library;') &&
          !trimmed.startsWith('part ') &&
          seenDirectives.add(trimmed)) {
        directives.add(line);
      }
      continue;
    }
    if (trimmed.isNotEmpty &&
        !trimmed.startsWith('//') &&
        !trimmed.startsWith('/*') &&
        !trimmed.startsWith('*')) {
      seenNonDirective = true;
    }
    body.add(line);
  }
  if (!hadInterleavedDirective) return null;
  return '${directives.join('\n')}\n\n${body.join('\n')}';
}

GrammarModel _importCompilationUnits(
  List<CompilationUnitNode> units,
  _ExtractedDartDocs docs,
) {
  final diagnostics = <ImportDiagnostic>[];
  final stringConsts = <String, String>{};
  final intConsts = <String, int>{};
  final boolConsts = <String, bool>{};
  final stringListConsts = <String, List<String>>{};
  final petitparserPrefixes = <String>{};
  final headerDirectives = <String>[];
  final seenDirectives = <String>{};

  for (final unit in units) {
    for (final directive in unit.directives) {
      if (directive is ImportDirectiveNode &&
          directive.uri.startsWith('package:petitparser/') &&
          directive.asName != null) {
        petitparserPrefixes.add(directive.asName!);
      }
      if (!_isDefaultPetitParserImport(directive) &&
          directive is! PartDirectiveNode &&
          directive is! PartOfDirectiveNode) {
        final printed = printDartDirective(directive);
        if (seenDirectives.add(printed)) {
          headerDirectives.add(printed);
        }
      }
    }
    for (final decl in unit.declarations) {
      if (decl is FieldDeclarationNode) {
        _collectConstants(
          decl.variables,
          stringConsts,
          intConsts,
          boolConsts,
          stringListConsts,
        );
      }
    }
  }

  final allDeclarations = [for (final unit in units) ...unit.declarations];
  final classes = allDeclarations.whereType<ClassDeclarationNode>().toList();
  final mixins = allDeclarations.whereType<MixinDeclarationNode>().toList();

  final grammarClasses = <ClassDeclarationNode>[
    for (final cls in classes)
      if (_isGrammarClass(cls)) cls,
  ];
  final grammarMixins = <MixinDeclarationNode>[
    for (final mx in mixins)
      if (_isGrammarMixin(mx)) mx,
  ];
  final grammarDeclSet = Set<DeclarationNode>.identity()
    ..addAll(grammarClasses)
    ..addAll(grammarMixins);

  // Collect constants and default constructor field values from all grammar
  // containers.
  for (final cls in grammarClasses) {
    for (final member in cls.members) {
      if (member is FieldDeclarationNode) {
        _collectConstants(
          member.variables,
          stringConsts,
          intConsts,
          boolConsts,
          stringListConsts,
        );
      } else if (member is ConstructorDeclarationNode && !member.isFactory) {
        _collectConstructorDefaults(
          member,
          stringConsts,
          intConsts,
          boolConsts,
        );
      }
    }
  }
  for (final mx in grammarMixins) {
    for (final member in mx.members) {
      if (member is FieldDeclarationNode) {
        _collectConstants(
          member.variables,
          stringConsts,
          intConsts,
          boolConsts,
          stringListConsts,
        );
      }
    }
  }

  var grammarName = 'Grammar';
  String? grammarDoc;
  final ruleFunctions = <String, FunctionDeclarationNode>{};
  final ruleFunctionOrder = <FunctionDeclarationNode>[];
  final parserFields = <String, ExpressionNode>{};
  final parserFieldTypes = <String, TypeNode?>{};
  final parserFieldOrder = <(String, ExpressionNode)>[];
  final importedTopLevelDecls = Set<DeclarationNode>.identity();
  final promotedMemberDecls = Set<DeclarationNode>.identity();
  final promotedParserFieldNames = <String>{};

  if (grammarClasses.isNotEmpty || grammarMixins.isNotEmpty) {
    final primaryClass =
        grammarClasses.where((cls) {
          final sup = cls.superclass;
          return sup is NamedTypeNode && sup.name == 'GrammarDefinition';
        }).firstOrNull ??
        grammarClasses.firstOrNull;
    if (primaryClass != null) {
      grammarName = primaryClass.name;
      grammarDoc = docs.typeDocs[primaryClass.name];
    } else if (grammarMixins.isNotEmpty) {
      grammarName = grammarMixins.first.name;
      grammarDoc = docs.typeDocs[grammarMixins.first.name];
    }

    final containers = <List<DeclarationNode>>[
      for (final cls in grammarClasses) cls.members,
      for (final mx in grammarMixins) mx.members,
    ];

    for (final members in containers) {
      final uninitializedParserFields = <String>{};
      final uninitializedFieldTypes = <String, TypeNode?>{};
      for (final member in members) {
        if (member is FunctionDeclarationNode &&
            !member.isStatic &&
            !member.isAbstract &&
            !member.isSetter &&
            !member.isGetter &&
            member.body != null &&
            member.body is! EmptyFunctionBodyNode &&
            _looksLikeRule(member)) {
          promotedMemberDecls.add(member);
          if (!ruleFunctions.containsKey(member.name)) {
            ruleFunctions[member.name] = member;
            ruleFunctionOrder.add(member);
          }
        } else if (member is FieldDeclarationNode && !member.isStatic) {
          var allPromoted = member.variables.isNotEmpty;
          for (final v in member.variables) {
            final init = v.initializer;
            if (init == null) {
              if (_isParserType(member.type)) {
                uninitializedParserFields.add(v.name);
                uninitializedFieldTypes[v.name] = member.type;
                promotedParserFieldNames.add(v.name);
              } else {
                allPromoted = false;
              }
              continue;
            }
            if ((_isParserType(member.type) ||
                    _looksLikeParserExpr(init, petitparserPrefixes)) &&
                !_isBuildInvocation(init)) {
              promotedParserFieldNames.add(v.name);
              if (!parserFields.containsKey(v.name)) {
                parserFields[v.name] = init;
                parserFieldTypes[v.name] = member.type;
                parserFieldOrder.add((v.name, init));
              }
            } else {
              allPromoted = false;
            }
          }
          if (allPromoted) {
            promotedMemberDecls.add(member);
          }
        }
      }

      // If a GrammarDefinition class has uninitialized `final Parser<...> f;`
      // fields (e.g. `TabularDefinition`), populate defaults from its first
      // factory constructor (e.g. `factory csv() => TabularDefinition(...)`).
      if (uninitializedParserFields.isNotEmpty) {
        final factoryDefaults = _extractFactoryFieldDefaults(
          members,
          uninitializedParserFields,
        );
        if (factoryDefaults != null) {
          final (factoryName, defaults) = factoryDefaults;
          diagnostics.add(
            ImportDiagnostic(
              DiagnosticSeverity.info,
              'Initialized constructor-injected parser fields '
              '(${defaults.keys.join(', ')}) from factory $factoryName().',
            ),
          );
          for (final entry in defaults.entries) {
            if (!parserFields.containsKey(entry.key)) {
              parserFields[entry.key] = entry.value;
              parserFieldTypes[entry.key] = uninitializedFieldTypes[entry.key];
              parserFieldOrder.add((entry.key, entry.value));
            }
          }
        }
      }
    }
  } else {
    // Top-level parser functions and variables (e.g. `mathParser`, `uri`, etc.).
    for (final decl in allDeclarations) {
      if (decl is FunctionDeclarationNode &&
          decl.body != null &&
          decl.body is! EmptyFunctionBodyNode &&
          _looksLikeRule(decl)) {
        importedTopLevelDecls.add(decl);
        if (!ruleFunctions.containsKey(decl.name)) {
          ruleFunctions[decl.name] = decl;
          ruleFunctionOrder.add(decl);
        }
      } else if (decl is FieldDeclarationNode) {
        var anyPromoted = false;
        for (final v in decl.variables) {
          final init = v.initializer;
          if (init == null || _isBuildInvocation(init)) continue;
          if (_isParserType(decl.type) ||
              _looksLikeParserExpr(init, petitparserPrefixes)) {
            anyPromoted = true;
            if (!parserFields.containsKey(v.name)) {
              parserFields[v.name] = init;
              parserFieldTypes[v.name] = decl.type;
              parserFieldOrder.add((v.name, init));
            }
          }
        }
        if (anyPromoted) {
          importedTopLevelDecls.add(decl);
        }
      }
    }
    if (parserFieldOrder.isNotEmpty) {
      grammarName = _capitalize(parserFieldOrder.first.$1);
      grammarDoc = docs.memberDocs[parserFieldOrder.first.$1];
    } else if (ruleFunctionOrder.isNotEmpty) {
      grammarName = _capitalize(ruleFunctionOrder.first.name);
      grammarDoc = docs.memberDocs[ruleFunctionOrder.first.name];
    }
  }

  // Collect @header blocks (non-petitparser directives + top-level helper
  // declarations outside the grammar class/mixin).
  final headers = <TargetCode>[];
  if (headerDirectives.isNotEmpty) {
    headers.add(TargetCode.single(headerDirectives.join('\n')));
  }
  final helperDecls = <String>[];
  for (final decl in allDeclarations) {
    if (grammarDeclSet.contains(decl) || importedTopLevelDecls.contains(decl)) {
      continue;
    }
    helperDecls.add(printDartDeclaration(decl));
  }
  if (helperDecls.isNotEmpty) {
    headers.add(TargetCode.single(helperDecls.join('\n\n')));
  }

  // Collect @member blocks (non-rule class members inside grammar containers).
  final memberBlocks = <TargetCode>[];
  final seenMemberKeys = <String>{};
  final containerMembers = <DeclarationNode>[
    for (final cls in grammarClasses) ...cls.members,
    for (final mx in grammarMixins) ...mx.members,
  ];
  for (final member in containerMembers) {
    if (promotedMemberDecls.contains(member)) continue;
    // Skip abstract forward-reference stubs in mixins (e.g.
    // `Parser<ExpressionNode> expression();` or `Indent get indent;`).
    if (member is FunctionDeclarationNode &&
        !member.isExternal &&
        (member.body == null || member.body is EmptyFunctionBodyNode)) {
      continue;
    }
    // Skip constructors/factories that bind promoted parser fields (which are
    // now emitted as methods rather than fields).
    if (member is ConstructorDeclarationNode &&
        promotedParserFieldNames.isNotEmpty &&
        _constructorUsesPromotedFields(member, promotedParserFieldNames)) {
      continue;
    }
    final dedupeKey = _memberDedupeKey(member);
    if (dedupeKey != null && !seenMemberKeys.add(dedupeKey)) continue;
    memberBlocks.add(TargetCode.single(printDartDeclaration(member)));
  }

  final knownRuleNames = <String>{...ruleFunctions.keys, ...parserFields.keys};

  final importer = _DartExprImporter(
    stringConsts: stringConsts,
    intConsts: intConsts,
    boolConsts: boolConsts,
    stringListConsts: stringListConsts,
    petitparserPrefixes: petitparserPrefixes,
    ruleFunctions: ruleFunctions,
    knownRuleNames: knownRuleNames,
    memberDocs: docs.memberDocs,
    diagnostics: diagnostics,
  );

  // Pre-scan any dynamic `_keywords.add(...)` collections (e.g. Pascal's
  // `token('begin')` populates `_keywords` for `.where(!_keywords.contains)`).
  importer.collectDynamicKeywordSets(ruleFunctionOrder);

  final rules = <GrammarRule>[];

  // Determine which String-parameterized helper functions should be
  // specialized at call sites rather than emitted as standalone rules.
  final specializedOnlyHelpers = <String>{
    for (final fn in ruleFunctionOrder)
      if (importer.needsStringSpecialization(fn)) fn.name,
  };

  for (final fn in ruleFunctionOrder) {
    if (specializedOnlyHelpers.contains(fn.name)) continue;
    final imported = importer.importFunction(fn);
    rules.addAll(imported);
  }

  for (final (name, init) in parserFieldOrder) {
    final imported = importer.importFieldInitializer(
      name,
      init,
      fieldType: parserFieldTypes[name],
    );
    rules.addAll(imported);
  }

  _inferUntypedFieldRuleTypes(rules, parserFields.keys.toSet());

  if (rules.isEmpty) {
    diagnostics.add(
      const ImportDiagnostic(
        DiagnosticSeverity.error,
        'No GrammarDefinition rules or Parser declarations found in Dart input.',
      ),
    );
  } else {
    if (importer.indentSimplifications > 0) {
      diagnostics.add(
        ImportDiagnostic(
          DiagnosticSeverity.info,
          'Simplified ${importer.indentSimplifications} stateful Indent '
          'combinator(s) (indent.same/during) for browser execution.',
        ),
      );
    }
  }

  return GrammarModel(
    name: grammarName,
    definitionName: rules.isEmpty ? null : TargetCode.single(grammarName),
    defaultLanguage: rules.isEmpty ? null : 'dart',
    headers: rules.isEmpty ? const [] : headers,
    members: rules.isEmpty ? const [] : memberBlocks,
    docComment: grammarDoc,
    rules: rules,
    startRule: rules.any((r) => r.name == 'start')
        ? 'start'
        : rules.firstOrNull?.name,
    diagnostics: diagnostics,
  );
}

bool _isDefaultPetitParserImport(DirectiveNode directive) =>
    directive is ImportDirectiveNode &&
    directive.uri == 'package:petitparser/petitparser.dart' &&
    directive.asName == null &&
    !directive.isDeferred &&
    directive.configurations.isEmpty &&
    directive.combinators.isEmpty;

bool _constructorUsesPromotedFields(
  ConstructorDeclarationNode ctor,
  Set<String> promotedFields,
) {
  for (final p in ctor.parameters) {
    if (p.isThis && promotedFields.contains(p.name)) return true;
  }
  if (ctor.isFactory) {
    final bodyText = ctor.body == null ? '' : printDartNode(ctor.body!);
    for (final field in promotedFields) {
      if (RegExp('\\b${RegExp.escape(field)}\\s*:').hasMatch(bodyText)) {
        return true;
      }
    }
  }
  return false;
}

String _capitalize(String name) {
  final trimmed = name.startsWith('_') ? name.substring(1) : name;
  if (trimmed.isEmpty) return 'Grammar';
  return trimmed[0].toUpperCase() + trimmed.substring(1);
}

bool _isGrammarClass(ClassDeclarationNode cls) {
  final superType = cls.superclass;
  if (superType is NamedTypeNode && superType.name == 'GrammarDefinition') {
    return true;
  }
  return cls.members.whereType<FunctionDeclarationNode>().any(_looksLikeRule);
}

bool _isGrammarMixin(MixinDeclarationNode mx) {
  for (final onType in mx.onTypes) {
    if (onType is NamedTypeNode && onType.name == 'GrammarDefinition') {
      return true;
    }
  }
  return mx.members.whereType<FunctionDeclarationNode>().any(_looksLikeRule);
}

bool _isParserType(TypeNode? type) =>
    type is NamedTypeNode &&
    (type.name == 'Parser' ||
        type.name == 'ChoiceParser' ||
        type.name == 'LabeledParser' ||
        type.name == 'SettableParser');

bool _looksLikeRule(FunctionDeclarationNode fn) =>
    fn.name == 'start' || _isParserType(fn.returnType);

const _petitparserFactoryNames = <String>{
  'ref0',
  'ref1',
  'ref2',
  'ref3',
  'ref4',
  'ref5',
  'seq2',
  'seq3',
  'seq4',
  'seq5',
  'seq6',
  'seq7',
  'seq8',
  'seq9',
  'char',
  'string',
  'stringIgnoreCase',
  'pattern',
  'patternIgnoreCase',
  'anyOf',
  'noneOf',
  'range',
  'any',
  'digit',
  'letter',
  'word',
  'whitespace',
  'uppercase',
  'lowercase',
  'newline',
  'endOfInput',
  'epsilon',
  'epsilonWith',
  'failure',
  'position',
  'undefined',
  'ExpressionBuilder',
};

const _petitparserMethodNames = <String>{
  'toChoiceParser',
  'toSequenceParser',
  'toParser',
  'star',
  'starString',
  'plus',
  'plusString',
  'optional',
  'optionalWith',
  'times',
  'timesString',
  'repeat',
  'repeatString',
  'starLazy',
  'plusLazy',
  'repeatLazy',
  'starGreedy',
  'plusGreedy',
  'repeatGreedy',
  'starSeparated',
  'plusSeparated',
  'repeatSeparated',
  'separatedBy',
  'trim',
  'flatten',
  'token',
  'end',
  'skip',
  'labeled',
  'and',
  'not',
  'neg',
  'seq',
  'then',
  'or',
};

bool _isBuildInvocation(ExpressionNode node) {
  if (node is InvocationExpressionNode) {
    final target = node.target;
    if (target is PropertyAccessNode &&
        (target.propertyName == 'build' ||
            target.propertyName == 'buildFrom')) {
      return true;
    }
    if (target is PropertyAccessNode) {
      return _isBuildInvocation(target.target);
    }
  }
  return false;
}

bool _looksLikeParserExpr(ExpressionNode node, Set<String> prefixes) {
  switch (node) {
    case ParenthesizedExpressionNode(:final expression):
      return _looksLikeParserExpr(expression, prefixes);
    case BinaryExpressionNode(:final left, :final operator, :final right):
      return (operator == '|' || operator == '&') &&
          (_looksLikeParserExpr(left, prefixes) ||
              _looksLikeParserExpr(right, prefixes));
    case InvocationExpressionNode(:final target):
      if (target is IdentifierNode) {
        return _petitparserFactoryNames.contains(target.name);
      }
      if (target is PropertyAccessNode) {
        if (target.target is IdentifierNode &&
            prefixes.contains((target.target as IdentifierNode).name) &&
            _petitparserFactoryNames.contains(target.propertyName)) {
          return true;
        }
        if (_petitparserMethodNames.contains(target.propertyName)) {
          return true;
        }
        return _looksLikeParserExpr(target.target, prefixes);
      }
      if (target is FunctionExpressionNode) {
        return _iifeLooksLikeParser(target, prefixes);
      }
      if (target is ParenthesizedExpressionNode &&
          target.expression is FunctionExpressionNode) {
        return _iifeLooksLikeParser(
          target.expression as FunctionExpressionNode,
          prefixes,
        );
      }
      return false;
    default:
      return false;
  }
}

bool _iifeLooksLikeParser(FunctionExpressionNode fn, Set<String> prefixes) {
  final body = fn.body;
  if (body is ExpressionFunctionBodyNode) {
    return _looksLikeParserExpr(body.expression, prefixes);
  }
  if (body is BlockFunctionBodyNode) {
    for (final stmt in body.block.statements) {
      if (stmt is VariableDeclarationStatementNode) {
        for (final v in stmt.variables) {
          var init = v.initializer;
          while (init is CascadeExpressionNode) {
            init = init.target;
          }
          if (init is InvocationExpressionNode &&
              init.target is IdentifierNode &&
              (init.target as IdentifierNode).name == 'ExpressionBuilder') {
            return true;
          }
        }
      }
      if (stmt is ReturnStatementNode && stmt.expression != null) {
        if (_looksLikeParserExpr(stmt.expression!, prefixes)) return true;
      }
    }
  }
  return false;
}

(String, Map<String, ExpressionNode>)? _extractFactoryFieldDefaults(
  List<DeclarationNode> members,
  Set<String> fieldNames,
) {
  for (final member in members) {
    if (member is! ConstructorDeclarationNode || !member.isFactory) continue;
    final body = member.body;
    ExpressionNode? returnExpr;
    if (body is ExpressionFunctionBodyNode) {
      returnExpr = body.expression;
    } else if (body is BlockFunctionBodyNode) {
      for (final stmt in body.block.statements) {
        if (stmt is ReturnStatementNode && stmt.expression != null) {
          returnExpr = stmt.expression;
          break;
        }
      }
    }
    if (returnExpr is! InvocationExpressionNode) continue;
    final defaults = <String, ExpressionNode>{};
    for (final arg in returnExpr.arguments) {
      if (arg.name != null && fieldNames.contains(arg.name)) {
        defaults[arg.name!] = arg.value;
      }
    }
    if (defaults.isNotEmpty) {
      final factoryName = member.constructorName ?? member.name;
      return (factoryName, defaults);
    }
  }
  return null;
}

void _collectConstructorDefaults(
  ConstructorDeclarationNode ctor,
  Map<String, String> stringConsts,
  Map<String, int> intConsts,
  Map<String, bool> boolConsts,
) {
  for (final param in ctor.parameters) {
    if (!param.isThis) continue;
    final def = param.defaultValue;
    if (def is BooleanLiteralNode) {
      boolConsts.putIfAbsent(param.name, () => def.value);
    } else if (def is StringLiteralNode) {
      stringConsts.putIfAbsent(param.name, () => _decodeDartString(def));
    } else if (def is IntegerLiteralNode) {
      intConsts.putIfAbsent(param.name, () => def.value);
    }
  }
}

void _collectConstants(
  List<VariableDeclaratorNode> variables,
  Map<String, String> stringConsts,
  Map<String, int> intConsts,
  Map<String, bool> boolConsts,
  Map<String, List<String>> stringListConsts,
) {
  for (final v in variables) {
    final init = v.initializer;
    if (init is StringLiteralNode) {
      stringConsts[v.name] = _decodeDartString(init);
    } else if (init is IntegerLiteralNode) {
      intConsts[v.name] = init.value;
    } else if (init is BooleanLiteralNode) {
      boolConsts[v.name] = init.value;
    } else if (init is CollectionLiteralNode) {
      final keys = <String>[];
      var allStringKeys = init.elements.isNotEmpty;
      for (final elem in init.elements) {
        if (elem is MapEntryElementNode && elem.key is StringLiteralNode) {
          keys.add(_decodeDartString(elem.key as StringLiteralNode));
        } else if (elem is ExpressionElementNode &&
            elem.expression is StringLiteralNode) {
          keys.add(_decodeDartString(elem.expression as StringLiteralNode));
        } else {
          allStringKeys = false;
          break;
        }
      }
      if (allStringKeys && keys.isNotEmpty) {
        stringListConsts[v.name] = keys;
      }
    }
  }
}

final class _DartExprImporter {
  new({
    required this.stringConsts,
    required this.intConsts,
    required this.boolConsts,
    required this.stringListConsts,
    required this.petitparserPrefixes,
    required this.ruleFunctions,
    required this.knownRuleNames,
    required this.memberDocs,
    required this.diagnostics,
  });

  final Map<String, String> stringConsts;
  final Map<String, int> intConsts;
  final Map<String, bool> boolConsts;
  final Map<String, List<String>> stringListConsts;
  final Set<String> petitparserPrefixes;
  final Map<String, FunctionDeclarationNode> ruleFunctions;
  final Set<String> knownRuleNames;
  final Map<String, String> memberDocs;
  final List<ImportDiagnostic> diagnostics;

  int indentSimplifications = 0;
  final Map<String, ({Set<String> words, bool ignoreCase})>
  _dynamicKeywordSets = {};

  /// Collects keyword strings added dynamically inside helper methods such as
  /// Pascal's `token(String string) { if (_isKeyword.accept(string)) { _keywords.add(string); ... } }`.
  void collectDynamicKeywordSets(List<FunctionDeclarationNode> functions) {
    final helperToSet = <String, ({String setName, bool ignoreCase})>{};
    for (final fn in functions) {
      if (fn.body case BlockFunctionBodyNode(:final block)) {
        for (final stmt in block.statements) {
          if (stmt is IfStatementNode) {
            final setName = _findSetAddName(stmt.thenBranch);
            if (setName != null) {
              final isCaseInsensitive = stmt.thenBranch.toString().contains(
                'ignoreCase',
              );
              helperToSet[fn.name] = (
                setName: setName,
                ignoreCase: isCaseInsensitive,
              );
            }
          }
        }
      }
    }
    if (helperToSet.isEmpty) return;

    void walk(DartNode? node) {
      if (node == null) return;
      if (node is InvocationExpressionNode) {
        if (node.target is IdentifierNode &&
            const {
              'ref1',
              'ref2',
              'ref3',
            }.contains((node.target as IdentifierNode).name) &&
            node.arguments.length >= 2) {
          final targetName = _extractRuleRefName(node.arguments[0].value);
          final info = helperToSet[targetName];
          final arg = node.arguments[1].value;
          if (info != null && arg is StringLiteralNode) {
            final word = _decodeDartString(arg);
            if (RegExp(r'^[A-Za-z0-9_]+$').hasMatch(word)) {
              final bucket = _dynamicKeywordSets.putIfAbsent(
                info.setName,
                () => (words: <String>{}, ignoreCase: info.ignoreCase),
              );
              bucket.words.add(word);
            }
          }
        }
        walk(node.target);
        for (final a in node.arguments) {
          walk(a.value);
        }
      } else if (node is PropertyAccessNode) {
        walk(node.target);
      } else if (node is BinaryExpressionNode) {
        walk(node.left);
        walk(node.right);
      } else if (node is ParenthesizedExpressionNode) {
        walk(node.expression);
      } else if (node is CollectionLiteralNode) {
        for (final e in node.elements) {
          if (e is ExpressionElementNode) walk(e.expression);
        }
      } else if (node is CascadeExpressionNode) {
        walk(node.target);
        for (final s in node.cascadeSections) {
          walk(s);
        }
      }
    }

    for (final fn in functions) {
      final body = fn.body;
      if (body is ExpressionFunctionBodyNode) {
        walk(body.expression);
      } else if (body is BlockFunctionBodyNode) {
        for (final stmt in body.block.statements) {
          if (stmt is ReturnStatementNode) walk(stmt.expression);
          if (stmt is ExpressionStatementNode) walk(stmt.expression);
        }
      }
    }
  }

  String? _findSetAddName(StatementNode stmt) {
    final stmts = stmt is BlockStatementNode ? stmt.statements : [stmt];
    for (final s in stmts) {
      if (s is ExpressionStatementNode &&
          s.expression is InvocationExpressionNode) {
        final inv = s.expression as InvocationExpressionNode;
        if (inv.target is PropertyAccessNode) {
          final prop = inv.target as PropertyAccessNode;
          if (prop.propertyName == 'add' && prop.target is IdentifierNode) {
            return (prop.target as IdentifierNode).name;
          }
        }
      }
    }
    return null;
  }

  /// Effective formal parser parameters for [fn], omitting optional
  /// diagnostic-only parameters such as `[String? message]`.
  List<GrammarParameter> effectiveParameters(FunctionDeclarationNode fn) {
    final params = <GrammarParameter>[];
    for (var i = 0; i < fn.parameters.length; i++) {
      final p = fn.parameters[i];
      if (_isOptionalDiagnosticParam(p, i, fn.parameters.length)) continue;
      final inferredType =
          _extractParserInnerType(p.type) ??
          _inferParameterInnerType(p, fn.body);
      params.add(GrammarParameter(p.name, type: inferredType));
    }
    return params;
  }

  List<String> effectiveParams(FunctionDeclarationNode fn) => [
    for (final p in effectiveParameters(fn)) p.name,
  ];

  bool _isOptionalDiagnosticParam(ParameterNode p, int index, int total) {
    if (index == 0 && total == 1) return false;
    final type = p.type;
    final isNullableString =
        type is NamedTypeNode && type.name == 'String' && type.isNullable;
    return isNullableString && (p.name == 'message' || p.name == 'expected');
  }

  /// Whether [fn] inspects a `String` parameter structurally (indexing,
  /// `ignoreCase`, or branching) and should be specialized at call sites.
  bool needsStringSpecialization(FunctionDeclarationNode fn) {
    final stringParams = <String>{
      for (final p in fn.parameters)
        if (p.type is NamedTypeNode &&
            (p.type as NamedTypeNode).name == 'String' &&
            !(p.type as NamedTypeNode).isNullable)
          p.name,
    };
    if (stringParams.isEmpty) return false;
    final body = fn.body;
    if (body == null) return false;
    return _bodyNeedsStringSpecialization(body, stringParams);
  }

  bool _bodyNeedsStringSpecialization(
    FunctionBodyNode body,
    Set<String> stringParams,
  ) {
    if (body is BlockFunctionBodyNode) {
      for (final stmt in body.block.statements) {
        if (stmt is IfStatementNode) return true;
        if (stmt is ReturnStatementNode &&
            stmt.expression != null &&
            _exprNeedsStringSpecialization(stmt.expression!, stringParams)) {
          return true;
        }
        if (stmt is VariableDeclarationStatementNode) {
          for (final v in stmt.variables) {
            if (v.initializer != null &&
                _exprNeedsStringSpecialization(v.initializer!, stringParams)) {
              return true;
            }
          }
        }
      }
      return false;
    }
    if (body is ExpressionFunctionBodyNode) {
      return _exprNeedsStringSpecialization(body.expression, stringParams);
    }
    return false;
  }

  bool _exprNeedsStringSpecialization(
    ExpressionNode node,
    Set<String> stringParams,
  ) {
    switch (node) {
      case IndexExpressionNode(:final target):
        if (target is IdentifierNode && stringParams.contains(target.name)) {
          return true;
        }
        return _exprNeedsStringSpecialization(target, stringParams);
      case InterpolatedStringNode(:final parts):
        for (final part in parts) {
          if (part is ExpressionNode &&
              _exprNeedsStringSpecialization(part, stringParams)) {
            return true;
          }
        }
        return false;
      case IdentifierNode(:final name):
        return stringParams.contains(name);
      case InvocationExpressionNode(:final target, :final arguments):
        if (target is IdentifierNode &&
            const {
              'char',
              'pattern',
              'patternIgnoreCase',
              'anyOf',
              'noneOf',
            }.contains(target.name)) {
          for (final arg in arguments) {
            if (_exprNeedsStringSpecialization(arg.value, stringParams)) {
              return true;
            }
          }
        }
        if (target is IdentifierNode && target.name == 'string') {
          final hasIgnoreCase = arguments.any(
            (a) =>
                a.name == 'ignoreCase' &&
                a.value is BooleanLiteralNode &&
                (a.value as BooleanLiteralNode).value,
          );
          if (hasIgnoreCase) {
            for (final arg in arguments) {
              if (_exprNeedsStringSpecialization(arg.value, stringParams)) {
                return true;
              }
            }
          }
          // Also specialize if argument is a compound expression using a
          // string parameter (e.g. `r'\' + quote`).
          if (arguments.isNotEmpty &&
              arguments.first.value is! IdentifierNode &&
              _exprNeedsStringSpecialization(
                arguments.first.value,
                stringParams,
              )) {
            return true;
          }
        }
        if (target is PropertyAccessNode && target.propertyName == 'toParser') {
          final hasIgnoreCase = arguments.any(
            (a) =>
                a.name == 'ignoreCase' &&
                a.value is BooleanLiteralNode &&
                (a.value as BooleanLiteralNode).value,
          );
          if (hasIgnoreCase &&
              _exprNeedsStringSpecialization(target.target, stringParams)) {
            return true;
          }
        }
        if (target is PropertyAccessNode &&
            _exprNeedsStringSpecialization(target.target, stringParams)) {
          return true;
        }
        for (final arg in arguments) {
          if (arg.name == 'message') continue;
          if (_exprNeedsStringSpecialization(arg.value, stringParams)) {
            // Only specialize when the param isn't simply forwarded directly to
            // `string(name)` without ignoreCase or `token(...)`.
            if (target is IdentifierNode &&
                (target.name == 'string' || target.name == 'token') &&
                arg.value is IdentifierNode) {
              continue;
            }
            return true;
          }
        }
        return false;
      case PropertyAccessNode(:final target):
        return _exprNeedsStringSpecialization(target, stringParams);
      case ParenthesizedExpressionNode(:final expression):
        return _exprNeedsStringSpecialization(expression, stringParams);
      case BinaryExpressionNode(:final left, :final right):
        return _exprNeedsStringSpecialization(left, stringParams) ||
            _exprNeedsStringSpecialization(right, stringParams);
      case CollectionLiteralNode(:final elements):
        for (final elem in elements) {
          if (elem is ExpressionElementNode &&
              _exprNeedsStringSpecialization(elem.expression, stringParams)) {
            return true;
          }
        }
        return false;
      default:
        return false;
    }
  }

  List<GrammarRule> importFunction(FunctionDeclarationNode fn) {
    final body = fn.body;
    if (body == null || body is EmptyFunctionBodyNode) return const [];
    final params = effectiveParameters(fn);
    final paramNames = {for (final p in params) p.name};
    final ruleType = _extractParserInnerType(fn.returnType);
    final ruleGeneric = fn.typeParameters.isEmpty
        ? null
        : TargetCode.single(
            fn.typeParameters.map(printDartTypeParameter).join(', '),
          );
    final doc = memberDocs[fn.name];

    if (body is ExpressionFunctionBodyNode) {
      final extraRules = <GrammarRule>[];
      final expr = convertExpr(
        body.expression,
        ruleName: fn.name,
        locals: const {},
        params: paramNames,
        extraRules: extraRules,
      );
      return [
        GrammarRule(
          name: fn.name,
          parameters: params,
          expression: expr,
          docComment: doc,
          type: ruleType,
          generic: ruleGeneric,
        ),
        ...extraRules,
      ];
    }

    if (body is BlockFunctionBodyNode) {
      return _importBlockBody(
        ruleName: fn.name,
        params: params,
        block: body.block,
        docComment: doc,
        ruleType: ruleType,
        ruleGeneric: ruleGeneric,
      );
    }

    return const [];
  }

  List<GrammarRule> importFieldInitializer(
    String name,
    ExpressionNode init, {
    TypeNode? fieldType,
  }) {
    final ruleType = _extractParserInnerType(fieldType);
    final doc = memberDocs[name];
    final unwrapped = init is ParenthesizedExpressionNode
        ? init.expression
        : init;
    // Handle top-level IIFEs: `final mathParser = () { ... }();`
    if (unwrapped is InvocationExpressionNode && unwrapped.arguments.isEmpty) {
      final target = unwrapped.target is ParenthesizedExpressionNode
          ? (unwrapped.target as ParenthesizedExpressionNode).expression
          : unwrapped.target;
      if (target is FunctionExpressionNode) {
        final body = target.body;
        if (body is BlockFunctionBodyNode) {
          return _importBlockBody(
            ruleName: name,
            params: const [],
            block: body.block,
            docComment: doc,
            ruleType: ruleType,
          );
        }
        if (body is ExpressionFunctionBodyNode) {
          final extraRules = <GrammarRule>[];
          final expr = convertExpr(
            body.expression,
            ruleName: name,
            extraRules: extraRules,
          );
          return [
            GrammarRule(
              name: name,
              expression: expr,
              docComment: doc,
              type: ruleType,
            ),
            ...extraRules,
          ];
        }
      }
    }

    final extraRules = <GrammarRule>[];
    final expr = convertExpr(init, ruleName: name, extraRules: extraRules);
    return [
      GrammarRule(
        name: name,
        expression: expr,
        docComment: doc,
        type: ruleType,
      ),
      ...extraRules,
    ];
  }

  List<GrammarRule> _importBlockBody({
    required String ruleName,
    required List<GrammarParameter> params,
    required BlockStatementNode block,
    String? docComment,
    TargetCode? ruleType,
    TargetCode? ruleGeneric,
    Map<String, GrammarExpr> initialLocals = const {},
    Map<String, String> stringParams = const {},
  }) {
    final locals = <String, GrammarExpr>{...initialLocals};
    final localStrings = <String, String>{...stringParams};
    final builders = <String, _ExprBuilderState>{};
    final groupVars = <String, _ExprGroupState>{};
    final extraRules = <GrammarRule>[];
    final paramSet = {for (final p in params) p.name};

    for (final stmt in block.statements) {
      if (stmt is VariableDeclarationStatementNode) {
        for (final v in stmt.variables) {
          final init = v.initializer;
          if (init == null) continue;
          if (init is CascadeExpressionNode) {
            final (rootTarget, sections) = _flattenCascade(init);
            if (_isExpressionBuilderInit(rootTarget)) {
              final builder = _ExprBuilderState(
                ruleName,
                valueType: _extractExpressionBuilderType(rootTarget),
              );
              builders[v.name] = builder;
              for (final section in sections) {
                _applyBuilderSection(
                  section,
                  builder: builder,
                  group: null,
                  ruleName: ruleName,
                  locals: locals,
                  params: paramSet,
                  stringParams: localStrings,
                  builders: builders,
                  extraRules: extraRules,
                );
              }
              continue;
            }
            if (_extractGroupOwner(rootTarget, builders) case final owner?) {
              final group = _ExprGroupState();
              for (final section in sections) {
                _applyBuilderSection(
                  section,
                  builder: owner,
                  group: group,
                  ruleName: ruleName,
                  locals: locals,
                  params: paramSet,
                  stringParams: localStrings,
                  builders: builders,
                  extraRules: extraRules,
                );
              }
              owner.groups.add(group);
              groupVars[v.name] = group;
              continue;
            }
          }
          if (_isExpressionBuilderInit(init)) {
            builders[v.name] = _ExprBuilderState(
              ruleName,
              valueType: _extractExpressionBuilderType(init),
            );
          } else if (_extractGroupOwner(init, builders) case final builder?) {
            final group = _ExprGroupState();
            builder.groups.add(group);
            groupVars[v.name] = group;
          } else if (init is StringLiteralNode) {
            localStrings[v.name] = _decodeDartString(init);
          } else {
            locals[v.name] = convertExpr(
              init,
              ruleName: ruleName,
              locals: locals,
              params: paramSet,
              stringParams: localStrings,
              builders: builders,
              extraRules: extraRules,
            );
          }
        }
      } else if (stmt is ExpressionStatementNode) {
        _tryApplyBuilderStatement(
          stmt.expression,
          builders: builders,
          groupVars: groupVars,
          ruleName: ruleName,
          locals: locals,
          params: paramSet,
          stringParams: localStrings,
          extraRules: extraRules,
        );
      } else if (stmt is IfStatementNode && stringParams.isNotEmpty) {
        final cond = _evalBoolCondition(stmt.condition, localStrings);
        if (cond == true) {
          final branchReturn = _extractSingleReturn(stmt.thenBranch);
          if (branchReturn != null) {
            final expr = convertExpr(
              branchReturn,
              ruleName: ruleName,
              locals: locals,
              params: paramSet,
              stringParams: localStrings,
              builders: builders,
              extraRules: extraRules,
            );
            return [
              GrammarRule(
                name: ruleName,
                parameters: params,
                expression: expr,
                docComment: docComment,
                type: ruleType,
                generic: ruleGeneric,
              ),
              ...extraRules,
            ];
          }
        } else if (cond == false && stmt.elseBranch != null) {
          final branchReturn = _extractSingleReturn(stmt.elseBranch!);
          if (branchReturn != null) {
            final expr = convertExpr(
              branchReturn,
              ruleName: ruleName,
              locals: locals,
              params: paramSet,
              stringParams: localStrings,
              builders: builders,
              extraRules: extraRules,
            );
            return [
              GrammarRule(
                name: ruleName,
                parameters: params,
                expression: expr,
                docComment: docComment,
                type: ruleType,
                generic: ruleGeneric,
              ),
              ...extraRules,
            ];
          }
        }
      } else if (stmt is ReturnStatementNode && stmt.expression != null) {
        final ret = stmt.expression!;
        final builderInfo = _findBuilderBuild(ret, builders);
        if (builderInfo != null) {
          final (builder, isWrapped) = builderInfo;
          final effectiveType =
              ruleType ??
              (builder.valueType != null && builder.valueType != 'Object?'
                  ? TargetCode.single(builder.valueType!)
                  : null);
          final loopbackName = isWrapped ? '${ruleName}_expr' : ruleName;
          final emitted = builder.emitRules(
            topRuleName: loopbackName,
            outerParams: isWrapped ? const [] : params,
            docComment: isWrapped ? null : docComment,
            outerType: isWrapped ? null : effectiveType,
            outerGeneric: isWrapped ? null : ruleGeneric,
          );
          if (!isWrapped) {
            return [...emitted, ...extraRules];
          }
          // Replace `builder.build()` inside the outer return expression
          // (e.g., `builder.build().end()`) with `RefExpr(loopbackName)`.
          final outerExpr = convertExpr(
            ret,
            ruleName: ruleName,
            locals: locals,
            params: paramSet,
            stringParams: localStrings,
            builders: builders,
            buildReplacement: (builder, RefExpr(loopbackName)),
            extraRules: extraRules,
          );
          return [
            GrammarRule(
              name: ruleName,
              parameters: params,
              expression: outerExpr,
              docComment: docComment,
              type: effectiveType,
              generic: ruleGeneric,
            ),
            ...emitted,
            ...extraRules,
          ];
        }
        return [
          GrammarRule(
            name: ruleName,
            parameters: params,
            expression: convertExpr(
              ret,
              ruleName: ruleName,
              locals: locals,
              params: paramSet,
              stringParams: localStrings,
              builders: builders,
              extraRules: extraRules,
            ),
            docComment: docComment,
            type: ruleType,
            generic: ruleGeneric,
          ),
          ...extraRules,
        ];
      }
    }

    diagnostics.add(
      ImportDiagnostic(
        DiagnosticSeverity.warning,
        'Could not extract a return expression from block body.',
        ruleName: ruleName,
      ),
    );
    return const [];
  }

  ExpressionNode? _extractSingleReturn(StatementNode stmt) {
    if (stmt is ReturnStatementNode) return stmt.expression;
    if (stmt is BlockStatementNode) {
      for (final s in stmt.statements) {
        if (s is ReturnStatementNode) return s.expression;
      }
    }
    return null;
  }

  bool? _evalBoolCondition(
    ExpressionNode cond,
    Map<String, String> stringParams,
  ) {
    if (cond is ParenthesizedExpressionNode) {
      return _evalBoolCondition(cond.expression, stringParams);
    }
    if (cond is BooleanLiteralNode) return cond.value;
    if (cond is IdentifierNode) return boolConsts[cond.name];
    if (cond is UnaryExpressionNode && cond.operator == '!') {
      final inner = _evalBoolCondition(cond.operand, stringParams);
      return inner == null ? null : !inner;
    }
    // Recognizes `_isKeyword.accept(string)` or `RegExp(...).hasMatch(string)`.
    if (cond is InvocationExpressionNode &&
        cond.target is PropertyAccessNode &&
        cond.arguments.length == 1) {
      final prop = cond.target as PropertyAccessNode;
      final argVal = _evalStringSilent(
        cond.arguments.first.value,
        stringParams,
      );
      if (argVal != null && prop.propertyName == 'accept') {
        // `_isKeyword` in PascalParserDefinition is `word().plusString().end()`.
        return RegExp(r'^[A-Za-z0-9_]+$').hasMatch(argVal);
      }
    }
    return null;
  }

  bool _isExpressionBuilderInit(ExpressionNode init) {
    if (init is InvocationExpressionNode) {
      final target = init.target;
      if (target is IdentifierNode) {
        return target.name == 'ExpressionBuilder';
      }
      if (target is PropertyAccessNode &&
          target.target is IdentifierNode &&
          petitparserPrefixes.contains(
            (target.target as IdentifierNode).name,
          )) {
        return target.propertyName == 'ExpressionBuilder';
      }
    }
    return false;
  }

  _ExprBuilderState? _extractGroupOwner(
    ExpressionNode node,
    Map<String, _ExprBuilderState> builders,
  ) {
    if (node is InvocationExpressionNode && node.target is PropertyAccessNode) {
      final prop = node.target as PropertyAccessNode;
      if (prop.propertyName == 'group' && prop.target is IdentifierNode) {
        return builders[(prop.target as IdentifierNode).name];
      }
    }
    return null;
  }

  (_ExprBuilderState, bool)? _findBuilderBuild(
    ExpressionNode node,
    Map<String, _ExprBuilderState> builders,
  ) {
    if (node is ParenthesizedExpressionNode) {
      return _findBuilderBuild(node.expression, builders);
    }
    if (node is InvocationExpressionNode && node.target is PropertyAccessNode) {
      final prop = node.target as PropertyAccessNode;
      if (prop.propertyName == 'build' && prop.target is IdentifierNode) {
        final builder = builders[(prop.target as IdentifierNode).name];
        if (builder != null) return (builder, false);
      }
      final nested = _findBuilderBuild(prop.target, builders);
      if (nested != null) return (nested.$1, true);
    }
    return null;
  }

  void _tryApplyBuilderStatement(
    ExpressionNode expr, {
    required Map<String, _ExprBuilderState> builders,
    required Map<String, _ExprGroupState> groupVars,
    required String ruleName,
    required Map<String, GrammarExpr> locals,
    required Set<String> params,
    required Map<String, String> stringParams,
    required List<GrammarRule> extraRules,
  }) {
    // Flatten left-nested cascades (`lib/dart.dart` parses `x..a()..b()` as
    // `CascadeExpressionNode(CascadeExpressionNode(x, [a]), [b])`).
    if (expr is CascadeExpressionNode) {
      final (rootTarget, allSections) = _flattenCascade(expr);
      if (rootTarget is IdentifierNode) {
        final targetName = rootTarget.name;
        final builder = builders[targetName];
        if (builder != null) {
          for (final section in allSections) {
            _applyBuilderSection(
              section,
              builder: builder,
              group: null,
              ruleName: ruleName,
              locals: locals,
              params: params,
              stringParams: stringParams,
              builders: builders,
              extraRules: extraRules,
            );
          }
          return;
        }
        final group = groupVars[targetName];
        if (group != null && builders.isNotEmpty) {
          final ownerBuilder = builders.values.first;
          for (final section in allSections) {
            _applyBuilderSection(
              section,
              builder: ownerBuilder,
              group: group,
              ruleName: ruleName,
              locals: locals,
              params: params,
              stringParams: stringParams,
              builders: builders,
              extraRules: extraRules,
            );
          }
          return;
        }
      }

      final builder = _extractGroupOwner(rootTarget, builders);
      if (builder != null) {
        final group = _ExprGroupState();
        for (final section in allSections) {
          _applyBuilderSection(
            section,
            builder: builder,
            group: group,
            ruleName: ruleName,
            locals: locals,
            params: params,
            stringParams: stringParams,
            builders: builders,
            extraRules: extraRules,
          );
        }
        builder.groups.add(group);
        return;
      }
    }

    // Single invocation on `builder` (`builder.primitive(...)`,
    // `builder.wrapper(...)`) or `builder.group().right(...)` or `g.left(...)`.
    if (expr is InvocationExpressionNode && expr.target is PropertyAccessNode) {
      final prop = expr.target as PropertyAccessNode;
      if (prop.target is IdentifierNode) {
        final targetName = (prop.target as IdentifierNode).name;
        final builder = builders[targetName];
        if (builder != null) {
          _applyBuilderSection(
            expr,
            builder: builder,
            group: null,
            ruleName: ruleName,
            locals: locals,
            params: params,
            stringParams: stringParams,
            builders: builders,
            extraRules: extraRules,
          );
          return;
        }
        final group = groupVars[targetName];
        if (group != null && builders.isNotEmpty) {
          _applyBuilderSection(
            expr,
            builder: builders.values.first,
            group: group,
            ruleName: ruleName,
            locals: locals,
            params: params,
            stringParams: stringParams,
            builders: builders,
            extraRules: extraRules,
          );
          return;
        }
      }
      final ownerBuilder = _extractGroupOwner(prop.target, builders);
      if (ownerBuilder != null) {
        final group = _ExprGroupState();
        _applyBuilderSection(
          expr,
          builder: ownerBuilder,
          group: group,
          ruleName: ruleName,
          locals: locals,
          params: params,
          stringParams: stringParams,
          builders: builders,
          extraRules: extraRules,
        );
        ownerBuilder.groups.add(group);
      }
    }
  }

  (ExpressionNode, List<ExpressionNode>) _flattenCascade(
    CascadeExpressionNode node,
  ) {
    final sections = <ExpressionNode>[];
    ExpressionNode current = node;
    while (current is CascadeExpressionNode) {
      sections.insertAll(0, current.cascadeSections);
      current = current.target;
    }
    return (current, sections);
  }

  void _applyBuilderSection(
    ExpressionNode section, {
    required _ExprBuilderState builder,
    required _ExprGroupState? group,
    required String ruleName,
    required Map<String, GrammarExpr> locals,
    required Set<String> params,
    required Map<String, String> stringParams,
    required Map<String, _ExprBuilderState> builders,
    required List<GrammarRule> extraRules,
  }) {
    if (section is! InvocationExpressionNode) return;
    final sectionTarget = section.target;
    final methodName = switch (sectionTarget) {
      PropertyAccessNode(:final propertyName) => propertyName,
      IdentifierNode(:final name) => name,
      _ => null,
    };
    if (methodName == null) return;

    if (methodName == 'optional') {
      if (group != null) {
        group.isOptional = true;
        if (section.arguments.isNotEmpty) {
          group.optionalDefault = section.arguments.first.value;
        }
      }
      return;
    }

    if (section.arguments.isEmpty) return;

    GrammarExpr sub(ExpressionNode node) => convertExpr(
      node,
      ruleName: ruleName,
      locals: locals,
      params: params,
      stringParams: stringParams,
      builders: builders,
      extraRules: extraRules,
    );

    final firstArg = sub(section.arguments.first.value);
    switch (methodName) {
      case 'primitive':
        builder.primitives.add(firstArg);
      case 'wrapper':
        if (section.arguments.length >= 2) {
          final rightArg = sub(section.arguments[1].value);
          final actionNode = section.arguments.length >= 3
              ? section.arguments[2].value
              : null;
          builder.wrappers.add((firstArg, rightArg, actionNode));
        }
      case 'prefix':
        final actionNode = section.arguments.length >= 2
            ? section.arguments[1].value
            : null;
        (group ?? _ensureGroup(builder)).prefixes.add((firstArg, actionNode));
      case 'postfix':
        final actionNode = section.arguments.length >= 2
            ? section.arguments[1].value
            : null;
        (group ?? _ensureGroup(builder)).postfixes.add((firstArg, actionNode));
      case 'left':
        final actionNode = section.arguments.length >= 2
            ? section.arguments[1].value
            : null;
        (group ?? _ensureGroup(builder)).leftOps.add((firstArg, actionNode));
      case 'right':
        final actionNode = section.arguments.length >= 2
            ? section.arguments[1].value
            : null;
        (group ?? _ensureGroup(builder)).rightOps.add((firstArg, actionNode));
    }
  }

  _ExprGroupState _ensureGroup(_ExprBuilderState builder) {
    final g = _ExprGroupState();
    builder.groups.add(g);
    return g;
  }

  GrammarExpr convertExpr(
    ExpressionNode node, {
    required String ruleName,
    Map<String, GrammarExpr> locals = const {},
    Set<String> params = const {},
    Map<String, String> stringParams = const {},
    Map<String, _ExprBuilderState> builders = const {},
    (_ExprBuilderState, GrammarExpr)? buildReplacement,
    List<GrammarRule>? extraRules,
    int inlineDepth = 0,
  }) {
    GrammarExpr sub(ExpressionNode child) => convertExpr(
      child,
      ruleName: ruleName,
      locals: locals,
      params: params,
      stringParams: stringParams,
      builders: builders,
      buildReplacement: buildReplacement,
      extraRules: extraRules,
      inlineDepth: inlineDepth,
    );

    switch (node) {
      case ParenthesizedExpressionNode(:final expression):
        return sub(expression);

      case StringLiteralNode():
        return StringLiteralExpr(_decodeDartString(node));

      case PropertyAccessNode(:final target, :final propertyName):
        // Handle `builder.loopback`.
        if (target is IdentifierNode &&
            propertyName == 'loopback' &&
            builders.containsKey(target.name)) {
          return const RefExpr(_loopbackPlaceholder);
        }
        // Handle `indent.same`, `indent.increase`, `indent.decrease`.
        if (target is IdentifierNode &&
            target.name == 'indent' &&
            (propertyName == 'same' ||
                propertyName == 'increase' ||
                propertyName == 'decrease')) {
          indentSimplifications++;
          return CommentExpr(
            const BuiltinCharExpr(BuiltinChar.epsilon),
            'indent.$propertyName',
          );
        }
        // Handle `this.fieldName`.
        if (target is ThisExpressionNode &&
            knownRuleNames.contains(propertyName)) {
          return RefExpr(propertyName);
        }
        diagnostics.add(
          ImportDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported property access "$node"; substituted any().',
            ruleName: ruleName,
          ),
        );
        return const BuiltinCharExpr(BuiltinChar.any);

      case IdentifierNode(:final name):
        final local = locals[name];
        if (local != null) return local;
        final strVal = stringParams[name];
        if (strVal != null) return StringLiteralExpr(strVal);
        if (params.contains(name)) return RefExpr(name);
        if (knownRuleNames.contains(name)) return RefExpr(name);
        diagnostics.add(
          ImportDiagnostic(
            DiagnosticSeverity.warning,
            'Unrecognized identifier "$name"; substituted any().',
            ruleName: ruleName,
          ),
        );
        return const BuiltinCharExpr(BuiltinChar.any);

      case ConditionalExpressionNode(
        :final condition,
        :final thenExpression,
        :final elseExpression,
      ):
        final cond = _evalBoolCondition(condition, stringParams);
        if (cond == true) return sub(thenExpression);
        if (cond == false) return sub(elseExpression);
        return sub(thenExpression);

      case SwitchExpressionNode(:final expression, :final cases):
        return _convertSwitchExpr(
          expression,
          cases,
          ruleName: ruleName,
          locals: locals,
          params: params,
          stringParams: stringParams,
          builders: builders,
          buildReplacement: buildReplacement,
          extraRules: extraRules,
          inlineDepth: inlineDepth,
        );

      case BinaryExpressionNode(:final left, :final operator, :final right):
        final lhs = sub(left);
        final rhs = sub(right);
        if (operator == '|') {
          final items = <GrammarExpr>[
            if (lhs is ChoiceExpr) ...lhs.children else lhs,
            if (rhs is ChoiceExpr) ...rhs.children else rhs,
          ];
          return ChoiceExpr(items);
        }
        if (operator == '&') {
          final items = <GrammarExpr>[
            if (lhs is SequenceExpr) ...lhs.children else lhs,
            if (rhs is SequenceExpr) ...rhs.children else rhs,
          ];
          return SequenceExpr(items);
        }
        diagnostics.add(
          ImportDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported binary operator "$operator"; substituted left operand.',
            ruleName: ruleName,
          ),
        );
        return lhs;

      case InvocationExpressionNode(
        :final target,
        :final typeArguments,
        :final arguments,
      ):
        if (target is IdentifierNode) {
          return _convertFunctionCall(
            target.name,
            arguments,
            ruleName: ruleName,
            locals: locals,
            params: params,
            stringParams: stringParams,
            builders: builders,
            buildReplacement: buildReplacement,
            extraRules: extraRules,
            inlineDepth: inlineDepth,
          );
        }
        if (target is PropertyAccessNode) {
          // Handle `builder.build()` replacement when wrapped by `.end()` etc.
          if (buildReplacement != null &&
              target.propertyName == 'build' &&
              target.target is IdentifierNode &&
              builders[(target.target as IdentifierNode).name] ==
                  buildReplacement.$1) {
            return buildReplacement.$2;
          }
          // Handle prefixed PetitParser imports (e.g. `pp.newline()`).
          if (target.target is IdentifierNode &&
              petitparserPrefixes.contains(
                (target.target as IdentifierNode).name,
              )) {
            return _convertFunctionCall(
              target.propertyName,
              arguments,
              ruleName: ruleName,
              locals: locals,
              params: params,
              stringParams: stringParams,
              builders: builders,
              buildReplacement: buildReplacement,
              extraRules: extraRules,
              inlineDepth: inlineDepth,
            );
          }
          // Handle `indent.during(parser)`.
          if (target.target is IdentifierNode &&
              (target.target as IdentifierNode).name == 'indent' &&
              target.propertyName == 'during' &&
              arguments.isNotEmpty) {
            indentSimplifications++;
            return CommentExpr(sub(arguments.first.value), 'indent.during');
          }
          return _convertMethodCall(
            target.target,
            target.propertyName,
            arguments,
            typeArguments: typeArguments,
            ruleName: ruleName,
            locals: locals,
            params: params,
            stringParams: stringParams,
            builders: builders,
            buildReplacement: buildReplacement,
            extraRules: extraRules,
            inlineDepth: inlineDepth,
          );
        }
        diagnostics.add(
          ImportDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported call target "$target"; substituted any().',
            ruleName: ruleName,
          ),
        );
        return const BuiltinCharExpr(BuiltinChar.any);

      default:
        diagnostics.add(
          ImportDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported Dart expression "$node"; substituted any().',
            ruleName: ruleName,
          ),
        );
        return const BuiltinCharExpr(BuiltinChar.any);
    }
  }

  GrammarExpr _convertSwitchExpr(
    ExpressionNode switched,
    List<SwitchExpressionCaseNode> cases, {
    required String ruleName,
    required Map<String, GrammarExpr> locals,
    required Set<String> params,
    required Map<String, String> stringParams,
    required Map<String, _ExprBuilderState> builders,
    required (_ExprBuilderState, GrammarExpr)? buildReplacement,
    required List<GrammarRule>? extraRules,
    required int inlineDepth,
  }) {
    // Handle polymorphic `token(Object input) => switch (input) { final Parser p => ..., final String s => ... }`.
    final switchedParam = switched is IdentifierNode ? switched.name : null;
    final switchedStr = switchedParam != null
        ? stringParams[switchedParam]
        : null;

    SwitchExpressionCaseNode? parserCase;
    SwitchExpressionCaseNode? stringCase;
    String? parserVarName;
    String? stringVarName;

    for (final c in cases) {
      if (c.pattern case VariablePatternNode(:final name, :final type)) {
        if (_isParserType(type)) {
          parserCase ??= c;
          parserVarName ??= name;
        } else if (type is NamedTypeNode && type.name == 'String') {
          stringCase ??= c;
          stringVarName ??= name;
        }
      }
    }

    if (switchedStr != null && stringCase != null) {
      final nextStrings = <String, String>{
        ...stringParams,
        ?stringVarName: switchedStr,
      };
      return convertExpr(
        stringCase.body,
        ruleName: ruleName,
        locals: locals,
        params: params,
        stringParams: nextStrings,
        builders: builders,
        buildReplacement: buildReplacement,
        extraRules: extraRules,
        inlineDepth: inlineDepth,
      );
    }

    if (parserCase != null) {
      final targetExpr = switchedParam != null && params.contains(switchedParam)
          ? RefExpr(switchedParam)
          : (locals[switchedParam] ?? const BuiltinCharExpr(BuiltinChar.any));
      final nextLocals = <String, GrammarExpr>{
        ...locals,
        ?parserVarName: targetExpr,
      };
      return convertExpr(
        parserCase.body,
        ruleName: ruleName,
        locals: nextLocals,
        params: params,
        stringParams: stringParams,
        builders: builders,
        buildReplacement: buildReplacement,
        extraRules: extraRules,
        inlineDepth: inlineDepth,
      );
    }

    if (stringCase != null) {
      final targetExpr = switchedParam != null && params.contains(switchedParam)
          ? RefExpr(switchedParam)
          : const BuiltinCharExpr(BuiltinChar.any);
      final nextLocals = <String, GrammarExpr>{
        ...locals,
        ?stringVarName: targetExpr,
      };
      return convertExpr(
        stringCase.body,
        ruleName: ruleName,
        locals: nextLocals,
        params: params,
        stringParams: stringParams,
        builders: builders,
        buildReplacement: buildReplacement,
        extraRules: extraRules,
        inlineDepth: inlineDepth,
      );
    }

    diagnostics.add(
      ImportDiagnostic(
        DiagnosticSeverity.warning,
        'Unsupported switch expression; substituted any().',
        ruleName: ruleName,
      ),
    );
    return const BuiltinCharExpr(BuiltinChar.any);
  }

  GrammarExpr _convertFunctionCall(
    String name,
    List<ArgumentNode> arguments, {
    required String ruleName,
    required Map<String, GrammarExpr> locals,
    required Set<String> params,
    required Map<String, String> stringParams,
    required Map<String, _ExprBuilderState> builders,
    required (_ExprBuilderState, GrammarExpr)? buildReplacement,
    required List<GrammarRule>? extraRules,
    required int inlineDepth,
  }) {
    final posArgs = arguments.where((a) => a.name == null).toList();
    ArgumentNode? namedArg(String key) {
      for (final arg in arguments) {
        if (arg.name == key) return arg;
      }
      return null;
    }

    GrammarExpr sub(ExpressionNode child) => convertExpr(
      child,
      ruleName: ruleName,
      locals: locals,
      params: params,
      stringParams: stringParams,
      builders: builders,
      buildReplacement: buildReplacement,
      extraRules: extraRules,
      inlineDepth: inlineDepth,
    );

    switch (name) {
      case 'ref0':
      case 'ref1':
      case 'ref2':
      case 'ref3':
      case 'ref4':
      case 'ref5':
        if (posArgs.isEmpty) {
          return const RefExpr('unknown');
        }
        final targetName = _extractRuleRefName(posArgs.first.value);
        if (targetName == null) {
          diagnostics.add(
            ImportDiagnostic(
              DiagnosticSeverity.warning,
              'Dynamic reference in $name(...); substituted any().',
              ruleName: ruleName,
            ),
          );
          return const BuiltinCharExpr(BuiltinChar.any);
        }
        return _buildRuleInvocation(
          targetName,
          posArgs.skip(1).toList(),
          ruleName: ruleName,
          locals: locals,
          params: params,
          stringParams: stringParams,
          builders: builders,
          buildReplacement: buildReplacement,
          extraRules: extraRules,
          inlineDepth: inlineDepth,
        );

      case 'seq2':
      case 'seq3':
      case 'seq4':
      case 'seq5':
      case 'seq6':
      case 'seq7':
      case 'seq8':
      case 'seq9':
        return SequenceExpr([for (final arg in posArgs) sub(arg.value)]);

      case 'char':
        if (posArgs.isEmpty) return const BuiltinCharExpr(BuiltinChar.any);
        final str = _evalString(
          posArgs.first.value,
          ruleName: ruleName,
          stringParams: stringParams,
        );
        if (str != null) return StringLiteralExpr(str);
        return const BuiltinCharExpr(BuiltinChar.any);

      case 'string':
      case 'stringIgnoreCase':
        if (posArgs.isEmpty) return const StringLiteralExpr('');
        final argNode = posArgs.first.value;
        final ignoreCase =
            name == 'stringIgnoreCase' ||
            (namedArg('ignoreCase')?.value is BooleanLiteralNode &&
                (namedArg('ignoreCase')!.value as BooleanLiteralNode).value);
        final str = _evalStringSilent(argNode, stringParams);
        if (str != null) {
          return StringLiteralExpr(str, ignoreCase: ignoreCase);
        }
        if (argNode is IdentifierNode && params.contains(argNode.name)) {
          return RefExpr(argNode.name);
        }
        final evaled = _evalString(
          argNode,
          ruleName: ruleName,
          stringParams: stringParams,
        );
        if (evaled != null) {
          return StringLiteralExpr(evaled, ignoreCase: ignoreCase);
        }
        return const BuiltinCharExpr(BuiltinChar.any);

      case 'pattern':
      case 'patternIgnoreCase':
        if (posArgs.isEmpty) return const BuiltinCharExpr(BuiltinChar.any);
        final pat = _evalString(
          posArgs.first.value,
          ruleName: ruleName,
          stringParams: stringParams,
        );
        if (pat != null) {
          final ignoreCase =
              name == 'patternIgnoreCase' ||
              (namedArg('ignoreCase')?.value is BooleanLiteralNode &&
                  (namedArg('ignoreCase')!.value as BooleanLiteralNode).value);
          final effectivePat = ignoreCase ? _expandPatternIgnoreCase(pat) : pat;
          return CharClassExpr(_escapePatternForPeg(effectivePat));
        }
        return const BuiltinCharExpr(BuiltinChar.any);

      case 'anyOf':
        if (posArgs.isEmpty) return const BuiltinCharExpr(BuiltinChar.any);
        final chars = _evalString(
          posArgs.first.value,
          ruleName: ruleName,
          stringParams: stringParams,
        );
        if (chars != null) {
          return CharClassExpr(_escapeForCharClass(chars));
        }
        return const BuiltinCharExpr(BuiltinChar.any);

      case 'noneOf':
        if (posArgs.isEmpty) return const BuiltinCharExpr(BuiltinChar.any);
        final chars = _evalString(
          posArgs.first.value,
          ruleName: ruleName,
          stringParams: stringParams,
        );
        if (chars != null) {
          return CharClassExpr('^${_escapeForCharClass(chars)}');
        }
        return const BuiltinCharExpr(BuiltinChar.any);

      case 'range':
        if (posArgs.length >= 2) {
          final start = _evalString(
            posArgs[0].value,
            ruleName: ruleName,
            stringParams: stringParams,
          );
          final stop = _evalString(
            posArgs[1].value,
            ruleName: ruleName,
            stringParams: stringParams,
          );
          if (start != null && stop != null) {
            return CharClassExpr(
              '${_escapeForCharClass(start)}-${_escapeForCharClass(stop)}',
            );
          }
        }
        return const BuiltinCharExpr(BuiltinChar.any);

      case 'any':
        return const BuiltinCharExpr(BuiltinChar.any);
      case 'digit':
        return const BuiltinCharExpr(BuiltinChar.digit);
      case 'letter':
        return const BuiltinCharExpr(BuiltinChar.letter);
      case 'word':
        return const BuiltinCharExpr(BuiltinChar.word);
      case 'whitespace':
        return const BuiltinCharExpr(BuiltinChar.whitespace);
      case 'uppercase':
        return const BuiltinCharExpr(BuiltinChar.uppercase);
      case 'lowercase':
        return const BuiltinCharExpr(BuiltinChar.lowercase);
      case 'newline':
        return const BuiltinCharExpr(BuiltinChar.newline);
      case 'endOfInput':
        return const BuiltinCharExpr(BuiltinChar.eof);
      case 'epsilon':
        return const BuiltinCharExpr(BuiltinChar.epsilon);
      case 'epsilonWith':
        final valNode = posArgs.firstOrNull?.value;
        if (valNode == null) return const BuiltinCharExpr(BuiltinChar.epsilon);
        return ActionExpr(
          const BuiltinCharExpr(BuiltinChar.epsilon),
          ActionKind.constant,
          TargetCode.single(printDartExpression(valNode)),
        );
      case 'position':
        return const BuiltinCharExpr(BuiltinChar.position);

      case 'failure':
        final msgNode =
            namedArg('message')?.value ?? posArgs.firstOrNull?.value;
        final msg = msgNode == null
            ? 'failure'
            : (_evalStringSilent(msgNode, stringParams) ?? 'failure');
        return FailureExpr(msg);

      default:
        // Direct call to a sibling rule/helper method (e.g. `token(...)` or
        // `_radixVal(prefix: 'x', ...)`).
        if (ruleFunctions.containsKey(name) || knownRuleNames.contains(name)) {
          return _buildRuleInvocation(
            name,
            arguments,
            ruleName: ruleName,
            locals: locals,
            params: params,
            stringParams: stringParams,
            builders: builders,
            buildReplacement: buildReplacement,
            extraRules: extraRules,
            inlineDepth: inlineDepth,
          );
        }
        diagnostics.add(
          ImportDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported function "$name(...)"; substituted any().',
            ruleName: ruleName,
          ),
        );
        return const BuiltinCharExpr(BuiltinChar.any);
    }
  }

  bool _hasPolymorphicStringSwitch(FunctionDeclarationNode fn) {
    final body = fn.body;
    if (body is! ExpressionFunctionBodyNode) return false;
    final expr = body.expression;
    if (expr is! SwitchExpressionNode) return false;
    final switched = expr.expression;
    if (switched is! IdentifierNode) return false;
    if (!fn.parameters.any((p) => p.name == switched.name)) return false;
    var hasStringCase = false;
    var hasParserCase = false;
    for (final c in expr.cases) {
      if (c.pattern case VariablePatternNode(:final type)) {
        if (_isParserType(type)) {
          hasParserCase = true;
        } else if (type is NamedTypeNode && type.name == 'String') {
          hasStringCase = true;
        }
      }
    }
    return hasStringCase && hasParserCase;
  }

  GrammarExpr _buildRuleInvocation(
    String targetName,
    List<ArgumentNode> arguments, {
    required String ruleName,
    required Map<String, GrammarExpr> locals,
    required Set<String> params,
    required Map<String, String> stringParams,
    required Map<String, _ExprBuilderState> builders,
    required (_ExprBuilderState, GrammarExpr)? buildReplacement,
    required List<GrammarRule>? extraRules,
    required int inlineDepth,
  }) {
    final targetFn = ruleFunctions[targetName];
    if (targetFn != null &&
        inlineDepth < 8 &&
        (needsStringSpecialization(targetFn) ||
            (_hasPolymorphicStringSwitch(targetFn) &&
                arguments.any(
                  (a) => _evalStringSilent(a.value, stringParams) != null,
                )))) {
      final specialized = _trySpecializeHelper(
        targetFn,
        arguments,
        callerRule: ruleName,
        callerLocals: locals,
        callerParams: params,
        callerStringParams: stringParams,
        builders: builders,
        buildReplacement: buildReplacement,
        extraRules: extraRules,
        inlineDepth: inlineDepth + 1,
      );
      if (specialized != null) return specialized;
    }

    final argNodes = [for (final a in arguments) a.value];
    // Truncate extra optional diagnostic arguments (e.g. `ref2(token, ..., 'msg')`
    // where `token`'s 2nd parameter `[String? message]` was dropped).
    final expectedArity = targetFn == null
        ? argNodes.length
        : effectiveParams(targetFn).length;
    final usedArgs = argNodes.length > expectedArity
        ? argNodes.sublist(0, expectedArity)
        : argNodes;

    final refArgs = [
      for (final arg in usedArgs)
        convertExpr(
          arg,
          ruleName: ruleName,
          locals: locals,
          params: params,
          stringParams: stringParams,
          builders: builders,
          buildReplacement: buildReplacement,
          extraRules: extraRules,
          inlineDepth: inlineDepth,
        ),
    ];
    return RefExpr(targetName, arguments: refArgs);
  }

  GrammarExpr? _trySpecializeHelper(
    FunctionDeclarationNode fn,
    List<ArgumentNode> arguments, {
    required String callerRule,
    required Map<String, GrammarExpr> callerLocals,
    required Set<String> callerParams,
    required Map<String, String> callerStringParams,
    required Map<String, _ExprBuilderState> builders,
    required (_ExprBuilderState, GrammarExpr)? buildReplacement,
    required List<GrammarRule>? extraRules,
    required int inlineDepth,
  }) {
    final nextLocals = <String, GrammarExpr>{};
    final nextStrings = <String, String>{};
    final positionalArgs = [
      for (final a in arguments)
        if (a.name == null) a.value,
    ];
    final namedArgs = <String, ExpressionNode>{
      for (final a in arguments)
        if (a.name != null) a.name!: a.value,
    };

    var posIdx = 0;
    for (var i = 0; i < fn.parameters.length; i++) {
      final param = fn.parameters[i];
      if (_isOptionalDiagnosticParam(param, i, fn.parameters.length)) {
        if (!param.isNamed) posIdx++;
        continue;
      }
      final ExpressionNode? argNode;
      if (param.isNamed) {
        argNode = namedArgs[param.name] ?? param.defaultValue;
      } else {
        argNode = posIdx < positionalArgs.length
            ? positionalArgs[posIdx++]
            : param.defaultValue;
      }
      if (argNode == null) continue;
      final typeName = param.type is NamedTypeNode
          ? (param.type as NamedTypeNode).name
          : null;
      if (typeName == 'int' || typeName == 'double' || typeName == 'bool') {
        // Non-parser scalar parameters (e.g. `radix: 16`) are only used in
        // stripped semantic actions; do not convert them as parsers.
        continue;
      }
      final strVal = _evalStringSilent(argNode, callerStringParams);
      if (strVal != null &&
          (typeName == 'String' ||
              typeName == 'Object' ||
              typeName == 'dynamic')) {
        nextStrings[param.name] = strVal;
      } else {
        nextLocals[param.name] = convertExpr(
          argNode,
          ruleName: callerRule,
          locals: callerLocals,
          params: callerParams,
          stringParams: callerStringParams,
          builders: builders,
          buildReplacement: buildReplacement,
          extraRules: extraRules,
          inlineDepth: inlineDepth,
        );
      }
    }

    final body = fn.body;
    if (body is ExpressionFunctionBodyNode) {
      return convertExpr(
        body.expression,
        ruleName: callerRule,
        locals: nextLocals,
        params: const {},
        stringParams: nextStrings,
        builders: builders,
        buildReplacement: buildReplacement,
        extraRules: extraRules,
        inlineDepth: inlineDepth,
      );
    }
    if (body is BlockFunctionBodyNode) {
      final rules = _importBlockBody(
        ruleName: callerRule,
        params: const [],
        block: body.block,
        initialLocals: nextLocals,
        stringParams: nextStrings,
      );
      if (rules.isNotEmpty) {
        return rules.first.expression;
      }
    }
    return null;
  }

  GrammarExpr _convertMethodCall(
    ExpressionNode receiver,
    String method,
    List<ArgumentNode> arguments, {
    List<TypeNode> typeArguments = const [],
    required String ruleName,
    required Map<String, GrammarExpr> locals,
    required Set<String> params,
    required Map<String, String> stringParams,
    required Map<String, _ExprBuilderState> builders,
    required (_ExprBuilderState, GrammarExpr)? buildReplacement,
    required List<GrammarRule>? extraRules,
    required int inlineDepth,
  }) {
    final posArgs = arguments.where((a) => a.name == null).toList();
    ArgumentNode? namedArg(String key) {
      for (final arg in arguments) {
        if (arg.name == key) return arg;
      }
      return null;
    }

    GrammarExpr sub(ExpressionNode child) => convertExpr(
      child,
      ruleName: ruleName,
      locals: locals,
      params: params,
      stringParams: stringParams,
      builders: builders,
      buildReplacement: buildReplacement,
      extraRules: extraRules,
      inlineDepth: inlineDepth,
    );

    // Handle `string.toParser(...)`.
    if (method == 'toParser') {
      final ignoreCase =
          namedArg('ignoreCase')?.value is BooleanLiteralNode &&
          (namedArg('ignoreCase')!.value as BooleanLiteralNode).value;
      final str = _evalStringSilent(receiver, stringParams);
      if (str != null) {
        return StringLiteralExpr(str, ignoreCase: ignoreCase);
      }
      return sub(receiver);
    }

    // Handle list/record conversion methods directly.
    if (method == 'toChoiceParser') {
      if (receiver is CollectionLiteralNode) {
        return ChoiceExpr(
          _convertCollection(
            receiver,
            ruleName,
            locals,
            params,
            stringParams,
            builders,
            buildReplacement,
            extraRules,
            inlineDepth,
          ),
        );
      }
      // Handle `['a', 'b', ...].map(string).toChoiceParser()`,
      // `(...).map(string).toList().toChoiceParser()`, or `.map(char)`.
      var choiceSource = receiver;
      if (choiceSource is InvocationExpressionNode &&
          choiceSource.target is PropertyAccessNode &&
          (choiceSource.target as PropertyAccessNode).propertyName ==
              'toList' &&
          choiceSource.arguments.isEmpty) {
        choiceSource = (choiceSource.target as PropertyAccessNode).target;
      }
      if (choiceSource is InvocationExpressionNode &&
          choiceSource.target is PropertyAccessNode &&
          (choiceSource.target as PropertyAccessNode).propertyName == 'map' &&
          choiceSource.arguments.length == 1) {
        final mapTarget = (choiceSource.target as PropertyAccessNode).target;
        final mapper = choiceSource.arguments.first.value;
        final items = _evalStringList(mapTarget);
        if (items != null &&
            mapper is IdentifierNode &&
            (mapper.name == 'string' || mapper.name == 'char')) {
          return ChoiceExpr([
            for (final item in items) StringLiteralExpr(item),
          ]);
        }
      }
    }
    if (method == 'toSequenceParser') {
      if (receiver is CollectionLiteralNode) {
        return SequenceExpr(
          _convertCollection(
            receiver,
            ruleName,
            locals,
            params,
            stringParams,
            builders,
            buildReplacement,
            extraRules,
            inlineDepth,
          ),
        );
      }
      if (receiver is RecordLiteralNode) {
        return SequenceExpr([
          for (final field in receiver.fields) sub(field.value),
        ]);
      }
    }

    final base = sub(receiver);

    switch (method) {
      case 'star':
        return RepeatExpr(base, 0, null);
      case 'starString':
        final msgNode = namedArg('message')?.value;
        return ModifierExpr(
          RepeatExpr(base, 0, null),
          GrammarModifier.flatten,
          message: msgNode == null
              ? null
              : _evalStringSilent(msgNode, stringParams),
        );
      case 'plus':
        return RepeatExpr(base, 1, null);
      case 'plusString':
        final msgNode = namedArg('message')?.value;
        return ModifierExpr(
          RepeatExpr(base, 1, null),
          GrammarModifier.flatten,
          message: msgNode == null
              ? null
              : _evalStringSilent(msgNode, stringParams),
        );
      case 'optional':
        return OptionalExpr(base);
      case 'optionalWith':
        final defaultNode = posArgs.firstOrNull?.value;
        if (defaultNode == null) return OptionalExpr(base);
        return ActionExpr(
          OptionalExpr(base),
          ActionKind.map,
          TargetCode.single(_formatDefaultValueMap(defaultNode)),
        );
      case 'times':
        final count = posArgs.isEmpty
            ? 1
            : (_evalInt(posArgs.first.value, ruleName: ruleName) ?? 1);
        return RepeatExpr(base, count, count);
      case 'timesString':
        final count = posArgs.isEmpty
            ? 1
            : (_evalInt(posArgs.first.value, ruleName: ruleName) ?? 1);
        final msgNode = namedArg('message')?.value;
        return ModifierExpr(
          RepeatExpr(base, count, count),
          GrammarModifier.flatten,
          message: msgNode == null
              ? null
              : _evalStringSilent(msgNode, stringParams),
        );
      case 'repeat':
        final min = posArgs.isEmpty
            ? 0
            : (_evalInt(posArgs.first.value, ruleName: ruleName) ?? 0);
        final max = posArgs.length < 2
            ? min
            : _evalIntOrUnbounded(posArgs[1].value, ruleName: ruleName);
        return RepeatExpr(base, min, max);
      case 'repeatString':
        final min = posArgs.isEmpty
            ? 0
            : (_evalInt(posArgs.first.value, ruleName: ruleName) ?? 0);
        final max = posArgs.length < 2
            ? min
            : _evalIntOrUnbounded(posArgs[1].value, ruleName: ruleName);
        final msgNode = namedArg('message')?.value;
        return ModifierExpr(
          RepeatExpr(base, min, max),
          GrammarModifier.flatten,
          message: msgNode == null
              ? null
              : _evalStringSilent(msgNode, stringParams),
        );
      case 'starLazy':
        final limit = posArgs.isEmpty ? null : sub(posArgs.first.value);
        return RepeatExpr(base, 0, null, mode: RepeatMode.lazy, limit: limit);
      case 'plusLazy':
        final limit = posArgs.isEmpty ? null : sub(posArgs.first.value);
        return RepeatExpr(base, 1, null, mode: RepeatMode.lazy, limit: limit);
      case 'repeatLazy':
        final limit = posArgs.isEmpty ? null : sub(posArgs.first.value);
        final min = posArgs.length < 2
            ? 0
            : (_evalInt(posArgs[1].value, ruleName: ruleName) ?? 0);
        final max = posArgs.length < 3
            ? null
            : _evalIntOrUnbounded(posArgs[2].value, ruleName: ruleName);
        return RepeatExpr(base, min, max, mode: RepeatMode.lazy, limit: limit);
      case 'starGreedy':
        final limit = posArgs.isEmpty ? null : sub(posArgs.first.value);
        return RepeatExpr(base, 0, null, mode: RepeatMode.greedy, limit: limit);
      case 'plusGreedy':
        final limit = posArgs.isEmpty ? null : sub(posArgs.first.value);
        return RepeatExpr(base, 1, null, mode: RepeatMode.greedy, limit: limit);
      case 'repeatGreedy':
        final limit = posArgs.isEmpty ? null : sub(posArgs.first.value);
        final min = posArgs.length < 2
            ? 0
            : (_evalInt(posArgs[1].value, ruleName: ruleName) ?? 0);
        final max = posArgs.length < 3
            ? null
            : _evalIntOrUnbounded(posArgs[2].value, ruleName: ruleName);
        return RepeatExpr(
          base,
          min,
          max,
          mode: RepeatMode.greedy,
          limit: limit,
        );
      case 'starSeparated':
      case 'separatedBy':
        final sep = posArgs.isEmpty
            ? const StringLiteralExpr(',')
            : sub(posArgs.first.value);
        return SeparatedExpr(base, sep, min: 0);
      case 'plusSeparated':
        final sep = posArgs.isEmpty
            ? const StringLiteralExpr(',')
            : sub(posArgs.first.value);
        return SeparatedExpr(base, sep, min: 1);
      case 'repeatSeparated':
        final sep = posArgs.isEmpty
            ? const StringLiteralExpr(',')
            : sub(posArgs.first.value);
        final min = posArgs.length < 2
            ? 0
            : (_evalInt(posArgs[1].value, ruleName: ruleName) ?? 0);
        final max = posArgs.length < 3
            ? null
            : _evalIntOrUnbounded(posArgs[2].value, ruleName: ruleName);
        return SeparatedExpr(base, sep, min: min, max: max);
      case 'trim':
        final before =
            posArgs.isNotEmpty && posArgs[0].value is! NullLiteralNode
            ? sub(posArgs[0].value)
            : null;
        final after = posArgs.length >= 2
            ? (posArgs[1].value is NullLiteralNode
                  ? null
                  : sub(posArgs[1].value))
            : before;
        return ModifierExpr(
          base,
          GrammarModifier.trim,
          before: before,
          after: after,
        );
      case 'flatten':
        final msgNode =
            namedArg('message')?.value ?? posArgs.firstOrNull?.value;
        final msg = msgNode == null
            ? null
            : _evalStringSilent(msgNode, stringParams);
        return ModifierExpr(base, GrammarModifier.flatten, message: msg);
      case 'token':
        return ModifierExpr(base, GrammarModifier.token);
      case 'end':
        final msgNode =
            namedArg('message')?.value ?? posArgs.firstOrNull?.value;
        final msg = msgNode == null
            ? null
            : _evalStringSilent(msgNode, stringParams);
        return ModifierExpr(base, GrammarModifier.end, message: msg);
      case 'skip':
        final beforeNode = namedArg('before')?.value;
        final afterNode = namedArg('after')?.value;
        return ModifierExpr(
          base,
          GrammarModifier.skip,
          before: beforeNode == null ? null : sub(beforeNode),
          after: afterNode == null ? null : sub(afterNode),
        );
      case 'labeled':
        final label = posArgs.isEmpty
            ? null
            : _evalStringSilent(posArgs.first.value, stringParams);
        return ModifierExpr(base, GrammarModifier.label, label: label);
      case 'and':
        return LookaheadExpr(base, positive: true);
      case 'not':
        return LookaheadExpr(base, positive: false);
      case 'neg':
        // In PetitParser, `p.neg()` consumes 1 character that does NOT match `p`
        // and returns that character (`Parser<String>`): equivalent to `[^x]`
        // for a single-char literal, or `any@skip(before: !p)` in general.
        if (base is StringLiteralExpr &&
            base.value.length == 1 &&
            !base.ignoreCase) {
          return CharClassExpr('^${_escapeForCharClass(base.value)}');
        }
        return ModifierExpr(
          const BuiltinCharExpr(BuiltinChar.any),
          GrammarModifier.skip,
          before: LookaheadExpr(base, positive: false),
        );
      case 'then':
      case 'seq':
        if (posArgs.isEmpty) return base;
        final next = sub(posArgs.first.value);
        return SequenceExpr([
          if (base is SequenceExpr) ...base.children else base,
          next,
        ]);
      case 'or':
        if (posArgs.isEmpty) return base;
        final next = sub(posArgs.first.value);
        return ChoiceExpr([
          if (base is ChoiceExpr) ...base.children else base,
          next,
        ]);
      case 'pick':
        final idxNode = posArgs.firstOrNull?.value;
        final idx = idxNode == null
            ? null
            : _evalInt(idxNode, ruleName: ruleName);
        if (idx != null) return PickExpr(base, idx);
        return base;
      case 'permute':
        final indexes = _evalIntList(
          posArgs.firstOrNull?.value,
          ruleName: ruleName,
        );
        if (indexes != null && indexes.isNotEmpty) {
          return PermuteExpr(base, indexes);
        }
        return base;
      case 'where':
        // Translate `.where((id) => !keywords.contains(id))` into a negative
        // keyword lookahead when `keywords` is a known constant or collected
        // keyword set (e.g. Pascal, Dart, Python identifiers) so the grammar
        // remains executable in the browser Playground while preserving the
        // host-language predicate and failure message.
        final predNode = posArgs.firstOrNull?.value;
        final kwGuard = _tryBuildKeywordExclusionGuard(predNode);
        final msgNode = namedArg('message')?.value;
        final msg = msgNode == null
            ? null
            : _evalStringSilent(msgNode, stringParams);
        final guarded = kwGuard == null
            ? base
            : ModifierExpr(base, GrammarModifier.skip, before: kwGuard);
        if (predNode == null) return guarded;
        return ActionExpr(
          guarded,
          ActionKind.where,
          TargetCode.single(printDartExpression(predNode)),
          message: msg,
        );
      case 'map':
        final fnNode = posArgs.firstOrNull?.value;
        if (fnNode == null) return base;
        return ActionExpr(
          base,
          ActionKind.map,
          TargetCode.single(printDartExpression(fnNode)),
        );
      case 'map2':
      case 'map3':
      case 'map4':
      case 'map5':
      case 'map6':
      case 'map7':
      case 'map8':
      case 'map9':
        final fnNode = posArgs.firstOrNull?.value;
        if (fnNode == null) return base;
        final expectedArity = int.parse(method.substring(3));
        final printed = printDartExpression(fnNode);
        final inferredFromLambda =
            inferDartLambdaArity(printed) == expectedArity;
        return ActionExpr(
          base,
          ActionKind.map,
          TargetCode.single(printed),
          arity: inferredFromLambda ? null : expectedArity,
        );
      case 'cast':
        final castType = typeArguments.isNotEmpty
            ? printDartType(typeArguments.first)
            : 'Object?';
        return ActionExpr(base, ActionKind.cast, TargetCode.single(castType));
      case 'castList':
        final elemType = typeArguments.isNotEmpty
            ? printDartType(typeArguments.first)
            : 'Object?';
        return ActionExpr(
          base,
          ActionKind.castList,
          TargetCode.single(elemType),
        );
      case 'constant':
        final valNode = posArgs.firstOrNull?.value;
        if (valNode == null) return base;
        return ActionExpr(
          base,
          ActionKind.constant,
          TargetCode.single(printDartExpression(valNode)),
        );
      case 'callCC':
        final handlerNode = posArgs.firstOrNull?.value;
        if (handlerNode == null) return base;
        return ActionExpr(
          base,
          ActionKind.callCC,
          TargetCode.single(printDartExpression(handlerNode)),
        );
      default:
        diagnostics.add(
          ImportDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported method ".$method(...)"; ignored wrapper.',
            ruleName: ruleName,
          ),
        );
        return base;
    }
  }

  List<GrammarExpr> _convertCollection(
    CollectionLiteralNode collection,
    String ruleName,
    Map<String, GrammarExpr> locals,
    Set<String> params,
    Map<String, String> stringParams,
    Map<String, _ExprBuilderState> builders,
    (_ExprBuilderState, GrammarExpr)? buildReplacement,
    List<GrammarRule>? extraRules,
    int inlineDepth,
  ) {
    final result = <GrammarExpr>[];
    for (final element in collection.elements) {
      if (element is ExpressionElementNode) {
        result.add(
          convertExpr(
            element.expression,
            ruleName: ruleName,
            locals: locals,
            params: params,
            stringParams: stringParams,
            builders: builders,
            buildReplacement: buildReplacement,
            extraRules: extraRules,
            inlineDepth: inlineDepth,
          ),
        );
      } else if (element is ForInElementNode) {
        final items = _evalStringList(element.iterable);
        final loopVar = element.variable?.variables.firstOrNull?.name;
        if (items != null &&
            loopVar != null &&
            element.body is ExpressionElementNode) {
          final bodyExpr = (element.body as ExpressionElementNode).expression;
          for (final item in items) {
            result.add(
              convertExpr(
                bodyExpr,
                ruleName: ruleName,
                locals: locals,
                params: params,
                stringParams: {...stringParams, loopVar: item},
                builders: builders,
                buildReplacement: buildReplacement,
                extraRules: extraRules,
                inlineDepth: inlineDepth,
              ),
            );
          }
          continue;
        }
        diagnostics.add(
          ImportDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported collection element "$element".',
            ruleName: ruleName,
          ),
        );
      } else if (element is IfElementNode) {
        final cond = _evalBoolCondition(element.condition, stringParams);
        final chosen = cond == false
            ? element.elseElement
            : element.thenElement;
        if (chosen is ExpressionElementNode) {
          result.add(
            convertExpr(
              chosen.expression,
              ruleName: ruleName,
              locals: locals,
              params: params,
              stringParams: stringParams,
              builders: builders,
              buildReplacement: buildReplacement,
              extraRules: extraRules,
              inlineDepth: inlineDepth,
            ),
          );
        }
      } else {
        diagnostics.add(
          ImportDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported collection element "$element".',
            ruleName: ruleName,
          ),
        );
      }
    }
    return result;
  }

  List<String>? _evalStringList(ExpressionNode node) {
    if (node is ParenthesizedExpressionNode) {
      return _evalStringList(node.expression);
    }
    if (node is CascadeExpressionNode) {
      final (root, sections) = _flattenCascade(node);
      final base = _evalStringList(root);
      if (base == null) return null;
      final copy = List<String>.of(base);
      for (final section in sections) {
        if (section is InvocationExpressionNode &&
            section.target is PropertyAccessNode &&
            (section.target as PropertyAccessNode).propertyName == 'sort') {
          // Longest-first ordering matches PEG ordered choice priority (e.g.
          // `..sort((a, b) => b.length.compareTo(a.length))`).
          copy.sort((a, b) => b.length.compareTo(a.length));
        }
      }
      return copy;
    }
    if (node is InvocationExpressionNode &&
        node.target is PropertyAccessNode &&
        (node.target as PropertyAccessNode).propertyName == 'toList' &&
        node.arguments.isEmpty) {
      return _evalStringList((node.target as PropertyAccessNode).target);
    }
    if (node is IdentifierNode) {
      return stringListConsts[node.name];
    }
    if (node is PropertyAccessNode &&
        node.propertyName == 'keys' &&
        node.target is IdentifierNode) {
      return stringListConsts[(node.target as IdentifierNode).name];
    }
    if (node is CollectionLiteralNode) {
      final out = <String>[];
      for (final elem in node.elements) {
        if (elem is ExpressionElementNode &&
            elem.expression is StringLiteralNode) {
          out.add(_decodeDartString(elem.expression as StringLiteralNode));
        } else {
          return null;
        }
      }
      return out;
    }
    return null;
  }

  GrammarExpr? _tryBuildKeywordExclusionGuard(ExpressionNode? predicateNode) {
    if (predicateNode is! FunctionExpressionNode) return null;
    if (predicateNode.body is! ExpressionFunctionBodyNode) return null;
    final bodyExpr =
        (predicateNode.body as ExpressionFunctionBodyNode).expression;
    if (bodyExpr is! UnaryExpressionNode || bodyExpr.operator != '!') {
      return null;
    }
    final operand = bodyExpr.operand;
    if (operand is! InvocationExpressionNode ||
        operand.target is! PropertyAccessNode) {
      return null;
    }
    final prop = operand.target as PropertyAccessNode;
    if (prop.propertyName != 'contains' || prop.target is! IdentifierNode) {
      return null;
    }
    final setName = (prop.target as IdentifierNode).name;
    List<String>? words;
    var ignoreCase = false;
    final dynamicSet = _dynamicKeywordSets[setName];
    if (dynamicSet != null && dynamicSet.words.isNotEmpty) {
      words = dynamicSet.words.toList();
      ignoreCase = dynamicSet.ignoreCase;
    } else if (stringListConsts[setName] case final constWords?
        when constWords.isNotEmpty) {
      words = List.of(constWords);
    }
    if (words == null || words.isEmpty) return null;
    // Sort longest first so longer keywords match before prefixes.
    words.sort((a, b) => b.length.compareTo(a.length));
    final wordChoice = ChoiceExpr([
      for (final w in words) StringLiteralExpr(w, ignoreCase: ignoreCase),
    ]);
    return LookaheadExpr(
      SequenceExpr([
        wordChoice,
        const LookaheadExpr(BuiltinCharExpr(BuiltinChar.word), positive: false),
      ]),
      positive: false,
    );
  }

  String? _extractRuleRefName(ExpressionNode node) => switch (node) {
    IdentifierNode(:final name) => name,
    PropertyAccessNode(:final propertyName) => propertyName,
    _ => null,
  };

  String? _evalStringSilent(
    ExpressionNode node,
    Map<String, String> stringParams,
  ) {
    switch (node) {
      case ParenthesizedExpressionNode(:final expression):
        return _evalStringSilent(expression, stringParams);
      case ConditionalExpressionNode(
        :final condition,
        :final thenExpression,
        :final elseExpression,
      ):
        final cond = _evalBoolCondition(condition, stringParams);
        if (cond == true) {
          return _evalStringSilent(thenExpression, stringParams);
        }
        if (cond == false) {
          return _evalStringSilent(elseExpression, stringParams);
        }
        return _evalStringSilent(thenExpression, stringParams);
      case StringLiteralNode():
        return _decodeDartString(node);
      case InterpolatedStringNode(:final parts):
        final buffer = StringBuffer();
        for (final part in parts) {
          if (part is! ExpressionNode) return null;
          final piece = _evalStringSilent(part, stringParams);
          if (piece == null) return null;
          buffer.write(piece);
        }
        return buffer.toString();
      case IntegerLiteralNode(:final value):
        return String.fromCharCode(value);
      case IdentifierNode(:final name):
        return stringParams[name] ?? stringConsts[name];
      case IndexExpressionNode(:final target, :final index):
        final str = _evalStringSilent(target, stringParams);
        final idx = index is IntegerLiteralNode ? index.value : null;
        if (str != null && idx != null && idx >= 0 && idx < str.length) {
          return str[idx];
        }
        return null;
      case BinaryExpressionNode(:final left, operator: '+', :final right):
        final l = _evalStringSilent(left, stringParams);
        final r = _evalStringSilent(right, stringParams);
        return (l != null && r != null) ? '$l$r' : null;
      case InvocationExpressionNode(:final target, :final arguments):
        // Handle `map.keys.join()`.
        if (target is PropertyAccessNode && target.propertyName == 'join') {
          final items = _evalStringList(target.target);
          if (items != null) {
            final sep = arguments.isEmpty
                ? ''
                : (_evalStringSilent(arguments.first.value, stringParams) ??
                      '');
            return items.join(sep);
          }
        }
        // Handle `String.fromCharCode(code)`.
        if (target is PropertyAccessNode &&
            target.target is IdentifierNode &&
            (target.target as IdentifierNode).name == 'String' &&
            target.propertyName == 'fromCharCode' &&
            arguments.length == 1 &&
            arguments.first.value is IntegerLiteralNode) {
          return String.fromCharCode(
            (arguments.first.value as IntegerLiteralNode).value,
          );
        }
        return null;
      default:
        return null;
    }
  }

  String? _evalString(
    ExpressionNode node, {
    required String ruleName,
    required Map<String, String> stringParams,
  }) {
    final value = _evalStringSilent(node, stringParams);
    if (value != null) return value;
    diagnostics.add(
      ImportDiagnostic(
        DiagnosticSeverity.warning,
        'Non-constant string expression "$node"; substituted any().',
        ruleName: ruleName,
      ),
    );
    return null;
  }

  int? _evalInt(ExpressionNode node, {required String ruleName}) {
    if (node is ParenthesizedExpressionNode) {
      return _evalInt(node.expression, ruleName: ruleName);
    }
    if (node is IntegerLiteralNode) return node.value;
    if (node is UnaryExpressionNode &&
        node.isPrefix &&
        (node.operator == '-' || node.operator == '+')) {
      final inner = _evalInt(node.operand, ruleName: ruleName);
      if (inner != null) return node.operator == '-' ? -inner : inner;
    }
    if (node is IdentifierNode) {
      final value = intConsts[node.name];
      if (value != null) return value;
    }
    diagnostics.add(
      ImportDiagnostic(
        DiagnosticSeverity.warning,
        'Non-constant integer expression "$node".',
        ruleName: ruleName,
      ),
    );
    return null;
  }

  List<int>? _evalIntList(ExpressionNode? node, {required String ruleName}) {
    if (node is! CollectionLiteralNode) return null;
    final out = <int>[];
    for (final elem in node.elements) {
      if (elem is! ExpressionElementNode) return null;
      final val = _evalInt(elem.expression, ruleName: ruleName);
      if (val == null) return null;
      out.add(val);
    }
    return out;
  }

  int? _evalIntOrUnbounded(ExpressionNode node, {required String ruleName}) {
    if (node is IdentifierNode && node.name == 'unbounded') return null;
    return _evalInt(node, ruleName: ruleName);
  }
}

String? _memberDedupeKey(DeclarationNode member) => switch (member) {
  FunctionDeclarationNode(:final name, :final isGetter, :final isSetter) =>
    '${isGetter
        ? 'get:'
        : isSetter
        ? 'set:'
        : 'fn:'}$name',
  FieldDeclarationNode(:final variables) when variables.length == 1 =>
    'field:${variables.first.name}',
  _ => null,
};

TargetCode? _extractParserInnerType(TypeNode? type) {
  if (type is! NamedTypeNode || !_isParserType(type)) return null;
  if (type.typeArguments.isEmpty) return null;
  final printed = printDartType(type.typeArguments.first);
  if (printed == 'Object?') return null;
  return TargetCode.single(printed);
}

TargetCode? _inferParameterInnerType(
  ParameterNode param,
  FunctionBodyNode? body,
) {
  final type = param.type;
  if (type is NamedTypeNode && type.name == 'String' && !type.isNullable) {
    return const TargetCode.single('String');
  }
  if (body == null) return null;
  // Detect polymorphic helpers such as:
  // `Parser<Token<T>> token<T>(Object input) => switch (input) { final Parser<T> p => ... }`
  ExpressionNode? expr;
  if (body is ExpressionFunctionBodyNode) {
    expr = body.expression;
  } else if (body is BlockFunctionBodyNode) {
    for (final stmt in body.block.statements) {
      if (stmt is IfStatementNode) {
        final cond = stmt.condition;
        if (cond is TypeTestExpressionNode &&
            !cond.isNegated &&
            cond.expression is IdentifierNode &&
            (cond.expression as IdentifierNode).name == param.name) {
          final inner = _extractParserInnerType(cond.type);
          if (inner != null) return inner;
        }
      } else if (stmt is ReturnStatementNode && stmt.expression != null) {
        expr = stmt.expression;
      }
    }
  }
  if (expr is SwitchExpressionNode &&
      expr.expression is IdentifierNode &&
      (expr.expression as IdentifierNode).name == param.name) {
    TargetCode? candidate;
    for (final c in expr.cases) {
      final pattern = c.pattern;
      final caseType = switch (pattern) {
        VariablePatternNode(:final type) => type,
        ObjectPatternNode(:final type) => type,
        _ => null,
      };
      if (caseType is NamedTypeNode && _isParserType(caseType)) {
        final inner = _extractParserInnerType(caseType);
        if (inner == null) return null;
        if (candidate != null && candidate != inner) return null;
        candidate = inner;
      }
    }
    return candidate;
  }
  return null;
}

void _inferUntypedFieldRuleTypes(
  List<GrammarRule> rules,
  Set<String> fieldRuleNames,
) {
  if (fieldRuleNames.isEmpty) return;
  final knownTypes = <String, String>{
    for (final r in rules)
      if (r.type?.defaultValue != null) r.name: r.type!.defaultValue!,
  };
  var changed = true;
  while (changed) {
    changed = false;
    for (var i = 0; i < rules.length; i++) {
      final rule = rules[i];
      if (!fieldRuleNames.contains(rule.name) || rule.type != null) continue;
      final inferred = _inferExprDartType(rule.expression, knownTypes);
      if (inferred != null && inferred != 'Object?') {
        knownTypes[rule.name] = inferred;
        rules[i] = rule.copyWith(type: TargetCode.single(inferred));
        changed = true;
      }
    }
  }
}

String? _inferExprDartType(GrammarExpr expr, Map<String, String> knownTypes) =>
    switch (expr) {
      StringLiteralExpr() || CharClassExpr() => 'String',
      BuiltinCharExpr(:final kind) => switch (kind) {
        BuiltinChar.position => 'int',
        BuiltinChar.eof || BuiltinChar.epsilon => null,
        _ => 'String',
      },
      RefExpr(:final name, :final arguments) when arguments.isEmpty =>
        knownTypes[name],
      OptionalExpr(:final child) => () {
        final inner = _inferExprDartType(child, knownTypes);
        if (inner == null) return null;
        return inner.endsWith('?') ? inner : '$inner?';
      }(),
      SequenceExpr(:final children)
          when children.length >= 2 && children.length <= 9 =>
        () {
          final types = <String>[];
          for (final c in children) {
            final t = _inferExprDartType(c, knownTypes);
            if (t == null) return null;
            types.add(t);
          }
          return '(${types.join(', ')})';
        }(),
      ModifierExpr(:final kind, :final child) => switch (kind) {
        GrammarModifier.flatten => 'String',
        GrammarModifier.trim ||
        GrammarModifier.skip ||
        GrammarModifier.end ||
        GrammarModifier.label => _inferExprDartType(child, knownTypes),
        GrammarModifier.token => null,
      },
      ChoiceExpr(:final children) when children.isNotEmpty => () {
        final first = _inferExprDartType(children.first, knownTypes);
        if (first == null) return null;
        return children.every((c) => _inferExprDartType(c, knownTypes) == first)
            ? first
            : null;
      }(),
      CommentExpr(:final child) => _inferExprDartType(child, knownTypes),
      _ => null,
    };

String _formatDefaultValueMap(ExpressionNode defaultNode) {
  final code = printDartExpression(defaultNode);
  final needsParens =
      defaultNode is BinaryExpressionNode ||
      defaultNode is ConditionalExpressionNode ||
      defaultNode is IfNullExpressionNode ||
      defaultNode is CascadeExpressionNode;
  return needsParens
      ? r'($v) => $v ?? ('
            '$code)'
      : r'($v) => $v ?? '
            '$code';
}

bool _isVoidExpr(GrammarExpr expr) =>
    expr is BuiltinCharExpr && expr.kind == BuiltinChar.epsilon;

String? _extractExpressionBuilderType(ExpressionNode init) {
  if (init is InvocationExpressionNode && init.typeArguments.isNotEmpty) {
    return printDartType(init.typeArguments.first);
  }
  return null;
}

const _loopbackPlaceholder = '__expression_builder_loopback__';

final class _ExprBuilderState {
  new(this.baseName, {this.valueType});

  final String baseName;
  final String? valueType;
  final List<GrammarExpr> primitives = [];
  final List<(GrammarExpr, GrammarExpr, ExpressionNode?)> wrappers = [];
  final List<_ExprGroupState> groups = [];

  /// Translates this `ExpressionBuilder` into stratified, left-recursion-free
  /// precedence-tiered rules matching PetitParser's `ExpressionBuilder`
  /// semantics (including wrappers, prefix > postfix > right > left > optional
  /// intra-group order, lower-prefix RHS support on higher infix groups, and
  /// all operator/wrapper semantic action callbacks).
  List<GrammarRule> emitRules({
    required String topRuleName,
    List<GrammarParameter> outerParams = const [],
    String? docComment,
    TargetCode? outerType,
    TargetCode? outerGeneric,
  }) {
    GrammarExpr resolveLoopback(GrammarExpr expr) =>
        _replaceRef(expr, _loopbackPlaceholder, topRuleName);

    final dartType = valueType ?? 'Object?';
    final tierType =
        outerType ??
        (valueType != null && valueType != 'Object?'
            ? TargetCode.single(valueType!)
            : null);

    final nonEmptyGroups = [
      for (final g in groups)
        if (!g.isEmpty) g,
    ];

    final baseAlts = <GrammarExpr>[
      for (final (left, right, actionNode) in wrappers)
        () {
          final seq = SequenceExpr([
            resolveLoopback(left),
            RefExpr(topRuleName),
            resolveLoopback(right),
          ]);
          if (actionNode == null) return seq;
          final printed = printDartExpression(actionNode);
          final inferred = inferDartLambdaArity(printed) == 3;
          return ActionExpr(
            seq,
            ActionKind.map,
            TargetCode.single(printed),
            arity: inferred ? null : 3,
          );
        }(),
      for (final p in primitives) resolveLoopback(p),
    ];
    final primitiveExpr = baseAlts.isEmpty
        ? const BuiltinCharExpr(BuiltinChar.any)
        : (baseAlts.length == 1 ? baseAlts.first : ChoiceExpr(baseAlts));

    if (nonEmptyGroups.isEmpty) {
      return [
        GrammarRule(
          name: topRuleName,
          parameters: outerParams,
          expression: primitiveExpr,
          docComment: docComment,
          type: tierType,
          generic: outerGeneric,
        ),
      ];
    }

    // Identify infix groups that have strictly lower prefix groups (for
    // asymmetric expressions like `2 ^ -3`).
    final lowerPrefixRuleForGroup = List<String?>.filled(
      nonEmptyGroups.length,
      null,
    );
    final strictPrefixRuleNames = <int, String>{};
    var hasLowerPrefix = false;
    String? currentLowerRule;
    for (var i = nonEmptyGroups.length - 1; i >= 0; i--) {
      final g = nonEmptyGroups[i];
      if (hasLowerPrefix && (g.rightOps.isNotEmpty || g.leftOps.isNotEmpty)) {
        currentLowerRule ??= '${baseName}_lower_prefix_${i + 1}';
        lowerPrefixRuleForGroup[i] = currentLowerRule;
      }
      if (g.prefixes.isNotEmpty) {
        hasLowerPrefix = true;
        currentLowerRule = null;
      }
    }

    final emitted = <GrammarRule>[];
    final primRuleName = '${baseName}_primitive';
    emitted.add(
      GrammarRule(
        name: primRuleName,
        expression: primitiveExpr,
        type: tierType,
      ),
    );

    var prevRuleName = primRuleName;
    var hasHigherInfix = false;

    for (var i = 0; i < nonEmptyGroups.length; i++) {
      final g = nonEmptyGroups[i];
      final isLast = i == nonEmptyGroups.length - 1;
      final tierName = isLast
          ? topRuleName
          : '${baseName}_${g.kindHint}_${i + 1}';
      final lowerPrefixRule = lowerPrefixRuleForGroup[i];

      GrammarExpr current = RefExpr(prevRuleName);

      if (g.prefixes.isNotEmpty) {
        final hasActions = g.prefixes.any((e) => e.$2 != null);
        final preOp = _choiceOrSingle([
          for (final (op, action) in g.prefixes)
            () {
              final resolvedOp = resolveLoopback(op);
              if (!hasActions) return resolvedOp;
              final isVoid = _isVoidExpr(resolvedOp);
              final opParam = isVoid ? '_' : r'$op';
              final opArg = isVoid ? 'null' : r'$op';
              return ActionExpr(
                resolvedOp,
                ActionKind.map,
                TargetCode.single(
                  action == null
                      ? '($opParam) => ($dartType '
                            r'$v) => $v'
                      : '($opParam) => ($dartType '
                            r'$v) => ('
                            '${printDartExpression(action)}'
                            ')($opArg, '
                            r'$v)',
                ),
              );
            }(),
        ]);
        const foldPrefix =
            r'($ops, $v) => $ops.reversed.fold($v, ($acc, $fn) => $fn($acc))';
        if (hasHigherInfix) {
          final strictName = '${baseName}_strict_prefix_${i + 1}';
          strictPrefixRuleNames[i] = strictName;
          GrammarExpr strictExpr = SequenceExpr([
            RepeatExpr(preOp, 1, null),
            RefExpr(prevRuleName),
          ]);
          if (hasActions) {
            strictExpr = ActionExpr(
              strictExpr,
              ActionKind.map,
              const TargetCode.single(foldPrefix),
            );
          }
          emitted.add(
            GrammarRule(
              name: strictName,
              expression: strictExpr,
              type: tierType,
            ),
          );
        }
        current = SequenceExpr([RepeatExpr(preOp, 0, null), current]);
        if (hasActions) {
          current = ActionExpr(
            current,
            ActionKind.map,
            const TargetCode.single(foldPrefix),
          );
        }
      }

      if (g.postfixes.isNotEmpty) {
        final hasActions = g.postfixes.any((e) => e.$2 != null);
        final postOp = _choiceOrSingle([
          for (final (op, action) in g.postfixes)
            () {
              final resolvedOp = resolveLoopback(op);
              if (!hasActions) return resolvedOp;
              final isVoid = _isVoidExpr(resolvedOp);
              final opParam = isVoid ? '_' : r'$op';
              final opArg = isVoid ? 'null' : r'$op';
              return ActionExpr(
                resolvedOp,
                ActionKind.map,
                TargetCode.single(
                  action == null
                      ? '($opParam) => ($dartType '
                            r'$v) => $v'
                      : '($opParam) => ($dartType '
                            r'$v) => ('
                            '${printDartExpression(action)}'
                            r')($v, '
                            '$opArg)',
                ),
              );
            }(),
        ]);
        current = SequenceExpr([current, RepeatExpr(postOp, 0, null)]);
        if (hasActions) {
          current = ActionExpr(
            current,
            ActionKind.map,
            const TargetCode.single(
              r'($v, $ops) => $ops.fold($v, ($acc, $fn) => $fn($acc))',
            ),
          );
        }
      }

      if (g.rightOps.isNotEmpty) {
        final hasActions = g.rightOps.any((e) => e.$2 != null);
        final op = _choiceOrSingle([
          for (final (r, action) in g.rightOps)
            () {
              final resolvedOp = resolveLoopback(r);
              if (!hasActions) return resolvedOp;
              final isVoid = _isVoidExpr(resolvedOp);
              final opParam = isVoid ? '_' : r'$op';
              final opArg = isVoid ? 'null' : r'$op';
              return ActionExpr(
                resolvedOp,
                ActionKind.map,
                TargetCode.single(
                  action == null
                      ? '($opParam) => ($dartType '
                            r'$a, '
                            '$dartType '
                            r'$b) => $a'
                      : '($opParam) => ($dartType '
                            r'$a, '
                            '$dartType '
                            r'$b) => ('
                            '${printDartExpression(action)}'
                            r')($a, '
                            '$opArg, '
                            r'$b)',
                ),
              );
            }(),
        ]);
        final sep = SeparatedExpr(current, op, min: 1);
        if (lowerPrefixRule == null) {
          current = hasActions
              ? ActionExpr(
                  sep,
                  ActionKind.map,
                  const TargetCode.single(
                    r'($list) => $list.foldRight(($a, $fn, $b) => $fn($a, $b))',
                  ),
                )
              : sep;
        } else {
          final seq = SequenceExpr([
            sep,
            OptionalExpr(SequenceExpr([op, RefExpr(lowerPrefixRule)])),
          ]);
          current = hasActions
              ? ActionExpr(
                  seq,
                  ActionKind.map,
                  const TargetCode.single(
                    r'($list, $tail) => $tail == null '
                    r'? $list.foldRight(($a, $fn, $b) => $fn($a, $b)) '
                    r': SeparatedList([...$list.elements, $tail.$2], [...$list.separators, $tail.$1])'
                    r'.foldRight(($a, $fn, $b) => $fn($a, $b))',
                  ),
                )
              : seq;
        }
      }

      if (g.leftOps.isNotEmpty) {
        final hasActions = g.leftOps.any((e) => e.$2 != null);
        final op = _choiceOrSingle([
          for (final (l, action) in g.leftOps)
            () {
              final resolvedOp = resolveLoopback(l);
              if (!hasActions) return resolvedOp;
              final isVoid = _isVoidExpr(resolvedOp);
              final opParam = isVoid ? '_' : r'$op';
              final opArg = isVoid ? 'null' : r'$op';
              return ActionExpr(
                resolvedOp,
                ActionKind.map,
                TargetCode.single(
                  action == null
                      ? '($opParam) => ($dartType '
                            r'$a, '
                            '$dartType '
                            r'$b) => $a'
                      : '($opParam) => ($dartType '
                            r'$a, '
                            '$dartType '
                            r'$b) => ('
                            '${printDartExpression(action)}'
                            r')($a, '
                            '$opArg, '
                            r'$b)',
                ),
              );
            }(),
        ]);
        final sep = SeparatedExpr(current, op, min: 1);
        if (lowerPrefixRule == null) {
          current = hasActions
              ? ActionExpr(
                  sep,
                  ActionKind.map,
                  const TargetCode.single(
                    r'($list) => $list.foldLeft(($a, $fn, $b) => $fn($a, $b))',
                  ),
                )
              : sep;
        } else {
          final seq = SequenceExpr([
            sep,
            OptionalExpr(SequenceExpr([op, RefExpr(lowerPrefixRule)])),
          ]);
          current = hasActions
              ? ActionExpr(
                  seq,
                  ActionKind.map,
                  const TargetCode.single(
                    r'($list, $tail) { '
                    r'final $v = $list.foldLeft(($a, $fn, $b) => $fn($a, $b)); '
                    r'return $tail == null ? $v : $tail.$1($v, $tail.$2); '
                    r'}',
                  ),
                )
              : seq;
        }
      }

      if (g.isOptional) {
        current = OptionalExpr(current);
        if (g.optionalDefault case final defNode?) {
          current = ActionExpr(
            current,
            ActionKind.map,
            TargetCode.single(_formatDefaultValueMap(defNode)),
          );
        }
      }

      emitted.add(
        GrammarRule(
          name: tierName,
          parameters: isLast ? outerParams : const [],
          expression: current,
          docComment: isLast ? docComment : null,
          type: tierType,
          generic: isLast ? outerGeneric : null,
        ),
      );
      prevRuleName = tierName;
      if (lowerPrefixRule != null) {
        hasHigherInfix = true;
      }
    }

    // Emit any lower-prefix union rules needed by higher infix groups.
    final emittedLowerRules = <String>{};
    final lowerStrict = <GrammarExpr>[];
    for (var i = nonEmptyGroups.length - 1; i >= 0; i--) {
      final lowerName = lowerPrefixRuleForGroup[i];
      if (lowerName != null &&
          lowerStrict.isNotEmpty &&
          emittedLowerRules.add(lowerName)) {
        emitted.add(
          GrammarRule(
            name: lowerName,
            expression: _choiceOrSingle(List.of(lowerStrict)),
            type: tierType,
          ),
        );
      }
      final strictName = strictPrefixRuleNames[i];
      if (strictName != null) {
        lowerStrict.add(RefExpr(strictName));
      }
    }

    // Place the top-level rule first so callers/UI see the entry rule at top.
    final topIndex = emitted.indexWhere((r) => r.name == topRuleName);
    if (topIndex > 0) {
      final top = emitted.removeAt(topIndex);
      emitted.insert(0, top);
    }
    return emitted;
  }
}

final class _ExprGroupState {
  final List<(GrammarExpr, ExpressionNode?)> prefixes = [];
  final List<(GrammarExpr, ExpressionNode?)> postfixes = [];
  final List<(GrammarExpr, ExpressionNode?)> leftOps = [];
  final List<(GrammarExpr, ExpressionNode?)> rightOps = [];
  bool isOptional = false;
  ExpressionNode? optionalDefault;

  bool get isEmpty =>
      prefixes.isEmpty &&
      postfixes.isEmpty &&
      leftOps.isEmpty &&
      rightOps.isEmpty &&
      !isOptional;

  String get kindHint {
    if (leftOps.isNotEmpty) return 'left';
    if (rightOps.isNotEmpty) return 'right';
    if (prefixes.isNotEmpty) return 'prefix';
    if (postfixes.isNotEmpty) return 'postfix';
    return 'group';
  }
}

GrammarExpr _choiceOrSingle(List<GrammarExpr> items) =>
    items.length == 1 ? items.first : ChoiceExpr(items);

GrammarExpr _replaceRef(GrammarExpr expr, String from, String to) =>
    switch (expr) {
      RefExpr(:final name, :final arguments) => RefExpr(
        name == from ? to : name,
        arguments: [for (final a in arguments) _replaceRef(a, from, to)],
      ),
      SequenceExpr(:final children) => SequenceExpr([
        for (final c in children) _replaceRef(c, from, to),
      ]),
      ChoiceExpr(:final children) => ChoiceExpr([
        for (final c in children) _replaceRef(c, from, to),
      ]),
      RepeatExpr(
        :final child,
        :final min,
        :final max,
        :final mode,
        :final limit,
      ) =>
        RepeatExpr(
          _replaceRef(child, from, to),
          min,
          max,
          mode: mode,
          limit: limit == null ? null : _replaceRef(limit, from, to),
        ),
      SeparatedExpr(
        :final element,
        :final separator,
        :final min,
        :final max,
        :final includeSeparators,
        :final optionalSeparatorAtEnd,
      ) =>
        SeparatedExpr(
          _replaceRef(element, from, to),
          _replaceRef(separator, from, to),
          min: min,
          max: max,
          includeSeparators: includeSeparators,
          optionalSeparatorAtEnd: optionalSeparatorAtEnd,
        ),
      OptionalExpr(:final child) => OptionalExpr(_replaceRef(child, from, to)),
      LookaheadExpr(:final child, :final positive) => LookaheadExpr(
        _replaceRef(child, from, to),
        positive: positive,
      ),
      ModifierExpr(
        :final child,
        :final kind,
        :final before,
        :final after,
        :final label,
        :final message,
      ) =>
        ModifierExpr(
          _replaceRef(child, from, to),
          kind,
          before: before == null ? null : _replaceRef(before, from, to),
          after: after == null ? null : _replaceRef(after, from, to),
          label: label,
          message: message,
        ),
      PickExpr(:final child, :final index) => PickExpr(
        _replaceRef(child, from, to),
        index,
      ),
      PermuteExpr(:final child, :final indexes) => PermuteExpr(
        _replaceRef(child, from, to),
        indexes,
      ),
      CommentExpr(:final child, :final comment) => CommentExpr(
        _replaceRef(child, from, to),
        comment,
      ),
      ActionExpr(
        :final child,
        :final kind,
        :final code,
        :final arity,
        :final message,
      ) =>
        ActionExpr(
          _replaceRef(child, from, to),
          kind,
          code,
          arity: arity,
          message: message,
        ),
      _ => expr,
    };

final class _ExtractedDartDocs {
  const new(this.typeDocs, this.memberDocs);

  final Map<String, String> typeDocs;
  final Map<String, String> memberDocs;
}

/// Scans raw Dart [sources] to extract `///` and `/** ... */` doc comments
/// preceding class/mixin declarations and rule method/field declarations.
_ExtractedDartDocs _extractDartDocComments(Iterable<String> sources) {
  final typeDocs = <String, String>{};
  final memberDocs = <String, String>{};

  for (final source in sources) {
    final len = source.length;
    var i = 0;
    var braceDepth = 0;
    final pendingDocLines = <String>[];

    bool isIdentStart(int c) =>
        (c >= 0x41 && c <= 0x5A) ||
        (c >= 0x61 && c <= 0x7A) ||
        c == 0x5F ||
        c == 0x24;
    bool isIdentPart(int c) => isIdentStart(c) || (c >= 0x30 && c <= 0x39);

    int skipString(int pos) {
      var p = pos;
      var isRaw = false;
      if (p < len && source.codeUnitAt(p) == 0x72 /* r */ ) {
        isRaw = true;
        p++;
      }
      if (p >= len) return p;
      final q = source.codeUnitAt(p);
      final isTriple =
          p + 2 < len &&
          source.codeUnitAt(p + 1) == q &&
          source.codeUnitAt(p + 2) == q;
      p += isTriple ? 3 : 1;
      while (p < len) {
        final c = source.codeUnitAt(p);
        if (!isRaw && c == 0x5C && p + 1 < len) {
          p += 2;
        } else if (isTriple) {
          if (c == q &&
              p + 2 < len &&
              source.codeUnitAt(p + 1) == q &&
              source.codeUnitAt(p + 2) == q) {
            return p + 3;
          }
          p++;
        } else {
          p++;
          if (c == q) return p;
        }
      }
      return len;
    }

    int skipBalanced(int pos, int open, int close) {
      var p = pos + 1;
      var depth = 1;
      while (p < len && depth > 0) {
        final c = source.codeUnitAt(p);
        if (c == 0x27 || c == 0x22) {
          p = skipString(p);
        } else if (c == open) {
          depth++;
          p++;
        } else if (c == close) {
          depth--;
          p++;
        } else {
          p++;
        }
      }
      return p;
    }

    void attachPendingDoc(int declStart, int depth) {
      if (pendingDocLines.isEmpty) return;
      final doc = pendingDocLines.join('\n').trim();
      pendingDocLines.clear();
      if (doc.isEmpty) return;

      // Scan ahead past `@annotations(...)` and read the declaration header.
      var p = declStart;
      while (p < len) {
        while (p < len && _isSpaceCode(source.codeUnitAt(p))) {
          p++;
        }
        if (p < len && source.codeUnitAt(p) == 0x40 /* @ */ ) {
          p++;
          while (p < len &&
              (isIdentPart(source.codeUnitAt(p)) ||
                  source.codeUnitAt(p) == 0x2E)) {
            p++;
          }
          while (p < len && _isSpaceCode(source.codeUnitAt(p))) {
            p++;
          }
          if (p < len && source.codeUnitAt(p) == 0x28 /* ( */ ) {
            p = skipBalanced(p, 0x28, 0x29);
          }
          continue;
        }
        break;
      }

      // Extract identifiers up to `{`, `(`, `=`, or `;` (skipping `<...>`).
      final idents = <String>[];
      while (p < len) {
        final c = source.codeUnitAt(p);
        if (c == 0x7B || c == 0x28 || c == 0x3D || c == 0x3B) break;
        if (c == 0x3C /* < */ ) {
          p = skipBalanced(p, 0x3C, 0x3E);
          continue;
        }
        if (c == 0x27 || c == 0x22) {
          p = skipString(p);
          continue;
        }
        if (isIdentStart(c)) {
          final start = p;
          p++;
          while (p < len && isIdentPart(source.codeUnitAt(p))) {
            p++;
          }
          idents.add(source.substring(start, p));
          continue;
        }
        p++;
      }
      if (idents.isEmpty) return;

      if (depth == 0) {
        final classIdx = idents.indexOf('class');
        if (classIdx >= 0 && classIdx + 1 < idents.length) {
          typeDocs.putIfAbsent(idents[classIdx + 1], () => doc);
          return;
        }
        final mixinIdx = idents.indexOf('mixin');
        if (mixinIdx >= 0 && mixinIdx + 1 < idents.length) {
          typeDocs.putIfAbsent(idents[mixinIdx + 1], () => doc);
          return;
        }
        memberDocs.putIfAbsent(idents.last, () => doc);
      } else if (depth == 1) {
        memberDocs.putIfAbsent(idents.last, () => doc);
      }
    }

    while (i < len) {
      final c = source.codeUnitAt(i);
      if (_isSpaceCode(c)) {
        i++;
        continue;
      }

      // Doc line comment: /// ...
      if (c == 0x2F &&
          i + 2 < len &&
          source.codeUnitAt(i + 1) == 0x2F &&
          source.codeUnitAt(i + 2) == 0x2F &&
          !(i + 3 < len && source.codeUnitAt(i + 3) == 0x2F)) {
        i += 3;
        final start = i;
        while (i < len &&
            source.codeUnitAt(i) != 0x0A &&
            source.codeUnitAt(i) != 0x0D) {
          i++;
        }
        var line = source.substring(start, i).trimRight();
        if (line.startsWith(' ')) line = line.substring(1);
        if (braceDepth <= 1) {
          pendingDocLines.add(line);
        }
        continue;
      }

      // Regular line comment: // ...
      if (c == 0x2F && i + 1 < len && source.codeUnitAt(i + 1) == 0x2F) {
        i += 2;
        while (i < len &&
            source.codeUnitAt(i) != 0x0A &&
            source.codeUnitAt(i) != 0x0D) {
          i++;
        }
        continue;
      }

      // Doc block comment: /** ... */
      if (c == 0x2F &&
          i + 2 < len &&
          source.codeUnitAt(i + 1) == 0x2A &&
          source.codeUnitAt(i + 2) == 0x2A &&
          !(i + 3 < len && source.codeUnitAt(i + 3) == 0x2F)) {
        i += 3;
        final start = i;
        while (i + 1 < len &&
            !(source.codeUnitAt(i) == 0x2A &&
                source.codeUnitAt(i + 1) == 0x2F)) {
          i++;
        }
        final raw = source.substring(start, i);
        i = i + 1 < len ? i + 2 : len;
        if (braceDepth <= 1) {
          for (final rawLine in raw.split('\n')) {
            var s = rawLine.trim();
            if (s.startsWith('*')) {
              s = s.substring(1);
              if (s.startsWith(' ')) s = s.substring(1);
            }
            if (pendingDocLines.isNotEmpty || s.isNotEmpty) {
              pendingDocLines.add(s);
            }
          }
          while (pendingDocLines.isNotEmpty && pendingDocLines.last.isEmpty) {
            pendingDocLines.removeLast();
          }
        }
        continue;
      }

      // Regular block comment: /* ... */
      if (c == 0x2F && i + 1 < len && source.codeUnitAt(i + 1) == 0x2A) {
        i += 2;
        while (i + 1 < len &&
            !(source.codeUnitAt(i) == 0x2A &&
                source.codeUnitAt(i + 1) == 0x2F)) {
          i++;
        }
        i = i + 1 < len ? i + 2 : len;
        continue;
      }

      // String literals (including raw strings)
      if (c == 0x27 ||
          c == 0x22 ||
          (c == 0x72 &&
              i + 1 < len &&
              (source.codeUnitAt(i + 1) == 0x27 ||
                  source.codeUnitAt(i + 1) == 0x22))) {
        i = skipString(i);
        continue;
      }

      if (pendingDocLines.isNotEmpty && braceDepth <= 1) {
        attachPendingDoc(i, braceDepth);
      }

      if (c == 0x7B /* { */ ) {
        braceDepth++;
        pendingDocLines.clear();
        i++;
        continue;
      }
      if (c == 0x7D /* } */ ) {
        if (braceDepth > 0) braceDepth--;
        pendingDocLines.clear();
        i++;
        continue;
      }

      i++;
    }
  }

  return _ExtractedDartDocs(typeDocs, memberDocs);
}

bool _isSpaceCode(int c) => c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D;

/// Decodes Dart escape sequences inside a non-raw [StringLiteralNode].
String _decodeDartString(StringLiteralNode node) {
  if (node.isRaw) return node.value;
  final raw = node.value;
  if (!raw.contains(r'\')) return raw;
  final out = StringBuffer();
  var i = 0;
  while (i < raw.length) {
    final ch = raw.codeUnitAt(i++);
    if (ch != 0x5C || i >= raw.length) {
      out.writeCharCode(ch);
      continue;
    }
    final esc = raw.codeUnitAt(i++);
    switch (esc) {
      case 0x6E: // n
        out.write('\n');
      case 0x72: // r
        out.write('\r');
      case 0x74: // t
        out.write('\t');
      case 0x66: // f
        out.write('\f');
      case 0x62: // b
        out.write('\b');
      case 0x76: // v
        out.write('\v');
      case 0x78 when i + 2 <= raw.length: // \xHH
        final hex = int.tryParse(raw.substring(i, i + 2), radix: 16);
        if (hex != null) {
          out.writeCharCode(hex);
          i += 2;
        } else {
          out.writeCharCode(esc);
        }
      case 0x75 when i < raw.length && raw.codeUnitAt(i) == 0x7B: // \u{H...}
        final close = raw.indexOf('}', i + 1);
        if (close > i + 1) {
          final hex = int.tryParse(raw.substring(i + 1, close), radix: 16);
          if (hex != null) {
            out.writeCharCode(hex);
            i = close + 1;
            continue;
          }
        }
        out.writeCharCode(esc);
      case 0x75 when i + 4 <= raw.length: // \uHHHH
        final hex = int.tryParse(raw.substring(i, i + 4), radix: 16);
        if (hex != null) {
          out.writeCharCode(hex);
          i += 4;
        } else {
          out.writeCharCode(esc);
        }
      default:
        out.writeCharCode(esc);
    }
  }
  return out.toString();
}

String _escapeForCharClass(String chars) {
  final buffer = StringBuffer();
  for (final code in chars.codeUnits) {
    switch (code) {
      case 0x5C: // \
      case 0x5D: // ]
      case 0x2D: // -
      case 0x5E: // ^
        buffer.write(r'\');
        buffer.writeCharCode(code);
      case 0x0A:
        buffer.write(r'\n');
      case 0x0D:
        buffer.write(r'\r');
      case 0x09:
        buffer.write(r'\t');
      default:
        buffer.writeCharCode(code);
    }
  }
  return buffer.toString();
}

/// Expands ASCII letters in a PetitParser `patternIgnoreCase(...)` string into
/// both lower- and upper-case ranges/characters.
String _expandPatternIgnoreCase(String pat) {
  if (pat.isEmpty) return pat;
  final out = StringBuffer();
  var i = 0;
  if (pat.startsWith('^')) {
    out.write('^');
    i = 1;
  }
  while (i < pat.length) {
    final start = pat.codeUnitAt(i);
    if (i + 2 < pat.length && pat.codeUnitAt(i + 1) == 0x2D) {
      final stop = pat.codeUnitAt(i + 2);
      out
        ..writeCharCode(start)
        ..write('-')
        ..writeCharCode(stop);
      if (start >= 0x61 && stop <= 0x7A) {
        out
          ..writeCharCode(start - 32)
          ..write('-')
          ..writeCharCode(stop - 32);
      } else if (start >= 0x41 && stop <= 0x5A) {
        out
          ..writeCharCode(start + 32)
          ..write('-')
          ..writeCharCode(stop + 32);
      }
      i += 3;
    } else {
      out.writeCharCode(start);
      if (start >= 0x61 && start <= 0x7A) {
        out.writeCharCode(start - 32);
      } else if (start >= 0x41 && start <= 0x5A) {
        out.writeCharCode(start + 32);
      }
      i++;
    }
  }
  return out.toString();
}

/// Converts a PetitParser `pattern(...)` string (where `\` is literal) into a
/// Workbench PEG char-class body (where `\` escapes metacharacters).
String _escapePatternForPeg(String pat) {
  final buffer = StringBuffer();
  for (var i = 0; i < pat.length; i++) {
    final code = pat.codeUnitAt(i);
    if (code == 0x5C) {
      buffer.write(r'\\');
    } else if (code == 0x5D) {
      buffer.write(r'\]');
    } else if (code == 0x0A) {
      buffer.write(r'\n');
    } else if (code == 0x0D) {
      buffer.write(r'\r');
    } else if (code == 0x09) {
      buffer.write(r'\t');
    } else {
      buffer.writeCharCode(code);
    }
  }
  return buffer.toString();
}
