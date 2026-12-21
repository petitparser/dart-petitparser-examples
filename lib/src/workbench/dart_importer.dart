import 'package:petitparser/petitparser.dart';

import '../../dart.dart';
import 'dart_import/doc_comments.dart';
import 'dart_import/expr_importer.dart';
import 'dart_import/literals.dart';
import 'dart_import/type_inference.dart';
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
///   (preserving operator and wrapper callbacks, including multiple builders in
///   a single block),
/// - Polymorphic `token(...)` / `keyword(...)` / `bracket(...)` helpers, and
/// - Full round-tripping of definition name, language (`dart`),
///   imports/top-level helpers (`header`), class members (`member`), doc
///   comments, rule/parameter types and generics, portable `.pick`/`.permute`/
///   `position`, and host-language actions (`.map`, `.where`, `.cast`,
///   `.castList`, `.constant`, `.callCC`).
GrammarModel importDartGrammar(String source) {
  final units = _parseDartUnits(source);
  if (units case _ParseFailure(:final message)) {
    return GrammarModel(
      name: 'Grammar',
      rules: const [],
      diagnostics: [GrammarDiagnostic(DiagnosticSeverity.error, message)],
    );
  }
  final docs = extractDartDocComments([source]);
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
        diagnostics: [GrammarDiagnostic(DiagnosticSeverity.error, message)],
      );
    }
    units.addAll((parsed as _ParsedUnits).units);
  }
  final docs = extractDartDocComments(sourceList);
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
  ExtractedDartDocs docs,
) {
  final diagnostics = <GrammarDiagnostic>[];
  final stringConsts = <String, String>{};
  final intConsts = <String, int>{};
  final boolConsts = <String, bool>{};
  final stringListConsts = <String, List<String>>{};
  final fieldInitializers = <String, ExpressionNode>{};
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
          fieldInitializers,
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

  for (final cls in grammarClasses) {
    for (final member in cls.members) {
      if (member is FieldDeclarationNode) {
        _collectConstants(
          member.variables,
          stringConsts,
          intConsts,
          boolConsts,
          stringListConsts,
          fieldInitializers,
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
          fieldInitializers,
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
              if (isParserType(member.type)) {
                uninitializedParserFields.add(v.name);
                uninitializedFieldTypes[v.name] = member.type;
                promotedParserFieldNames.add(v.name);
              } else {
                allPromoted = false;
              }
              continue;
            }
            if ((isParserType(member.type) ||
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

      if (uninitializedParserFields.isNotEmpty) {
        final factoryDefaults = _extractFactoryFieldDefaults(
          members,
          uninitializedParserFields,
        );
        if (factoryDefaults != null) {
          final (factoryName, defaults) = factoryDefaults;
          diagnostics.add(
            GrammarDiagnostic(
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
          if (isParserType(decl.type) ||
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

  // Collect `header { ... }` blocks (non-petitparser directives + top-level
  // helper declarations outside the grammar class/mixin).
  final headers = <String>[];
  if (headerDirectives.isNotEmpty) {
    headers.add(headerDirectives.join('\n'));
  }
  final helperDecls = <String>[];
  for (final decl in allDeclarations) {
    if (grammarDeclSet.contains(decl) || importedTopLevelDecls.contains(decl)) {
      continue;
    }
    helperDecls.add(printDartDeclaration(decl));
  }
  if (helperDecls.isNotEmpty) {
    headers.add(helperDecls.join('\n\n'));
  }

  // Collect `member { ... }` blocks (non-rule class members inside grammar
  // containers).
  final memberBlocks = <String>[];
  final seenMemberKeys = <String>{};
  final containerMembers = <DeclarationNode>[
    for (final cls in grammarClasses) ...cls.members,
    for (final mx in grammarMixins) ...mx.members,
  ];
  for (final member in containerMembers) {
    if (promotedMemberDecls.contains(member)) continue;
    if (member is FunctionDeclarationNode &&
        !member.isExternal &&
        (member.body == null || member.body is EmptyFunctionBodyNode)) {
      continue;
    }
    if (member is ConstructorDeclarationNode &&
        promotedParserFieldNames.isNotEmpty &&
        _constructorUsesPromotedFields(member, promotedParserFieldNames)) {
      continue;
    }
    final dedupeKey = _memberDedupeKey(member);
    if (dedupeKey != null && !seenMemberKeys.add(dedupeKey)) continue;
    memberBlocks.add(printDartDeclaration(member));
  }

  final knownRuleNames = <String>{...ruleFunctions.keys, ...parserFields.keys};

  final importer = DartExprImporter(
    stringConsts: stringConsts,
    intConsts: intConsts,
    boolConsts: boolConsts,
    stringListConsts: stringListConsts,
    fieldInitializers: fieldInitializers,
    petitparserPrefixes: petitparserPrefixes,
    ruleFunctions: ruleFunctions,
    knownRuleNames: knownRuleNames,
    memberDocs: docs.memberDocs,
    diagnostics: diagnostics,
  );

  importer.collectDynamicKeywordSets(ruleFunctionOrder);

  final rules = <GrammarRule>[];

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

  inferUntypedFieldRuleTypes(rules, parserFields.keys.toSet());

  if (rules.isEmpty) {
    diagnostics.add(
      const GrammarDiagnostic(
        DiagnosticSeverity.error,
        'No GrammarDefinition rules or Parser declarations found in Dart input.',
      ),
    );
  } else if (importer.indentSimplifications > 0) {
    diagnostics.add(
      GrammarDiagnostic(
        DiagnosticSeverity.info,
        'Simplified ${importer.indentSimplifications} stateful Indent '
        'combinator(s) (indent.same/during) for browser execution.',
      ),
    );
  }

  return GrammarModel(
    name: grammarName,
    definitionName: rules.isEmpty ? null : grammarName,
    language: rules.isEmpty ? null : 'dart',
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
  if (ctor.isFactory && ctor.body != null) {
    return _nodePassesNamedArg(ctor.body!, promotedFields);
  }
  return false;
}

bool _nodePassesNamedArg(DartNode node, Set<String> names) {
  switch (node) {
    case ExpressionFunctionBodyNode(:final expression):
      return _nodePassesNamedArg(expression, names);
    case BlockFunctionBodyNode(:final block):
      return block.statements.any((s) => _nodePassesNamedArg(s, names));
    case ReturnStatementNode(:final expression):
      return expression != null && _nodePassesNamedArg(expression, names);
    case InvocationExpressionNode(:final target, :final arguments):
      for (final arg in arguments) {
        if (arg.name != null && names.contains(arg.name)) return true;
        if (_nodePassesNamedArg(arg.value, names)) return true;
      }
      return _nodePassesNamedArg(target, names);
    case ParenthesizedExpressionNode(:final expression):
      return _nodePassesNamedArg(expression, names);
    default:
      return false;
  }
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

bool _looksLikeRule(FunctionDeclarationNode fn) =>
    fn.name == 'start' || isParserType(fn.returnType);

const _petitparserFactoryNames = <String>{
  'ref0',
  'ref1',
  'ref2',
  'ref3',
  'ref4',
  'ref5',
  'ref6',
  'ref7',
  'ref8',
  'ref9',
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
  'pattern',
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
      stringConsts.putIfAbsent(param.name, () => decodeDartString(def));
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
  Map<String, ExpressionNode> fieldInitializers,
) {
  for (final v in variables) {
    final init = v.initializer;
    if (init != null) {
      fieldInitializers.putIfAbsent(v.name, () => init);
    }
    if (init is StringLiteralNode) {
      stringConsts[v.name] = decodeDartString(init);
    } else if (init is IntegerLiteralNode) {
      intConsts[v.name] = init.value;
    } else if (init is BooleanLiteralNode) {
      boolConsts[v.name] = init.value;
    } else if (init is CollectionLiteralNode) {
      final keys = <String>[];
      var allStringKeys = init.elements.isNotEmpty;
      for (final elem in init.elements) {
        if (elem is MapEntryElementNode && elem.key is StringLiteralNode) {
          keys.add(decodeDartString(elem.key as StringLiteralNode));
        } else if (elem is ExpressionElementNode &&
            elem.expression is StringLiteralNode) {
          keys.add(decodeDartString(elem.expression as StringLiteralNode));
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
