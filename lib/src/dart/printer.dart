import 'ast.dart';

/// Prints a [DartNode] AST back into valid, idiomatic Dart 3 source code.
///
/// Exhaustively handles every [DartNode] subtype in `lib/src/dart/ast.dart`,
/// enabling lossless round-tripping of Dart `GrammarDefinition` headers,
/// members, types, type parameters, and semantic action expressions.
String printDartNode(DartNode node, {int indent = 0}) => switch (node) {
  CompilationUnitNode() => printDartCompilationUnit(node),
  DirectiveNode() => printDartDirective(node),
  DeclarationNode() => printDartDeclaration(node, indent: indent),
  ExpressionNode() => printDartExpression(node),
  StatementNode() => printDartStatement(node, indent: indent),
  TypeNode() => printDartType(node),
  TypeParameterNode() => printDartTypeParameter(node),
  PatternNode() => printDartPattern(node),
  ParameterNode() => _printParameter(node),
  FunctionBodyNode() => _printFunctionBody(node, indent: indent),
  AnnotationNode() => _printAnnotation(node),
  ArgumentNode() => _printArgument(node),
  CombinatorNode() => _printCombinator(node),
  ConfigurationUriNode() => _printConfigurationUri(node),
  EnumConstantNode() => _printEnumConstant(node),
  ConstructorInitializerNode() => _printConstructorInitializer(node),
  VariableDeclaratorNode() => _printVariableDeclarator(node),
  RecordTypeFieldNode() => _printRecordTypeField(node),
  SwitchPatternCaseNode() => _printSwitchPatternCase(node, indent: indent),
  CatchClauseNode() => _printCatchClause(node, indent: indent),
  MapPatternEntryNode() =>
    '${printDartExpression(node.key)}: ${printDartPattern(node.value)}',
  PatternFieldNode() => _printPatternField(node),
  SwitchExpressionCaseNode() => _printSwitchExpressionCase(node),
  CollectionElementNode() => _printCollectionElement(node),
  RecordLiteralFieldNode() => _printRecordLiteralField(node),
};

/// Prints a [CompilationUnitNode] as Dart source code.
String printDartCompilationUnit(CompilationUnitNode unit) {
  final out = StringBuffer();
  if (unit.hashbang != null) {
    out.writeln(unit.hashbang);
  }
  for (final directive in unit.directives) {
    out.writeln(printDartDirective(directive));
  }
  if (unit.directives.isNotEmpty && unit.declarations.isNotEmpty) {
    out.writeln();
  }
  for (var i = 0; i < unit.declarations.length; i++) {
    if (i > 0) out.writeln();
    out.writeln(printDartDeclaration(unit.declarations[i]));
  }
  return out.toString();
}

/// Prints a [DirectiveNode] (`library`, `import`, `export`, `part`, `part of`).
String printDartDirective(DirectiveNode directive) => switch (directive) {
  LibraryDirectiveNode(:final name) =>
    name == null || name.isEmpty ? 'library;' : 'library $name;',
  PartOfDirectiveNode(:final library, :final isUri) =>
    isUri ? "part of '${_escapeSingleQuote(library)}';" : 'part of $library;',
  PartDirectiveNode(:final uri) => "part '${_escapeSingleQuote(uri)}';",
  ImportDirectiveNode(
    :final uri,
    :final configurations,
    :final isDeferred,
    :final asName,
    :final combinators,
  ) =>
    () {
      final parts = <String>["import '${_escapeSingleQuote(uri)}'"];
      for (final config in configurations) {
        parts.add(_printConfigurationUri(config));
      }
      if (isDeferred) parts.add('deferred');
      if (asName != null) parts.add('as $asName');
      for (final comb in combinators) {
        parts.add(_printCombinator(comb));
      }
      return '${parts.join(' ')};';
    }(),
  ExportDirectiveNode(:final uri, :final configurations, :final combinators) =>
    () {
      final parts = <String>["export '${_escapeSingleQuote(uri)}'"];
      for (final config in configurations) {
        parts.add(_printConfigurationUri(config));
      }
      for (final comb in combinators) {
        parts.add(_printCombinator(comb));
      }
      return '${parts.join(' ')};';
    }(),
};

/// Prints a top-level or class-member [DeclarationNode].
String printDartDeclaration(DeclarationNode decl, {int indent = 0}) {
  final pad = ' ' * indent;
  return switch (decl) {
    ClassDeclarationNode(
      :final name,
      :final modifiers,
      :final typeParameters,
      :final superclass,
      :final mixins,
      :final interfaces,
      :final members,
    ) =>
      () {
        final header = StringBuffer(pad);
        for (final m in modifiers) {
          header.write('$m ');
        }
        header.write('class $name${_printTypeParameters(typeParameters)}');
        if (superclass != null) {
          header.write(' extends ${printDartType(superclass)}');
        }
        if (mixins.isNotEmpty) {
          header.write(' with ${mixins.map(printDartType).join(', ')}');
        }
        if (interfaces.isNotEmpty) {
          header.write(
            ' implements ${interfaces.map(printDartType).join(', ')}',
          );
        }
        return _printMemberContainer(header.toString(), members, indent);
      }(),
    MixinDeclarationNode(
      :final name,
      :final isBase,
      :final typeParameters,
      :final onTypes,
      :final interfaces,
      :final members,
    ) =>
      () {
        final header = StringBuffer(pad);
        if (isBase) header.write('base ');
        header.write('mixin $name${_printTypeParameters(typeParameters)}');
        if (onTypes.isNotEmpty) {
          header.write(' on ${onTypes.map(printDartType).join(', ')}');
        }
        if (interfaces.isNotEmpty) {
          header.write(
            ' implements ${interfaces.map(printDartType).join(', ')}',
          );
        }
        return _printMemberContainer(header.toString(), members, indent);
      }(),
    ExtensionDeclarationNode(
      :final name,
      :final typeParameters,
      :final onType,
      :final members,
    ) =>
      () {
        final header = StringBuffer('${pad}extension');
        if (name != null) header.write(' $name');
        header.write('${_printTypeParameters(typeParameters)} on ');
        header.write(printDartType(onType));
        return _printMemberContainer(header.toString(), members, indent);
      }(),
    ExtensionTypeDeclarationNode(
      :final name,
      :final constructorName,
      :final isConst,
      :final typeParameters,
      :final representationType,
      :final representationName,
      :final interfaces,
      :final members,
    ) =>
      () {
        final header = StringBuffer('${pad}extension type ');
        if (isConst) header.write('const ');
        header.write('$name${_printTypeParameters(typeParameters)}');
        if (constructorName != null) header.write('.$constructorName');
        header.write(
          '(${printDartType(representationType)} $representationName)',
        );
        if (interfaces.isNotEmpty) {
          header.write(
            ' implements ${interfaces.map(printDartType).join(', ')}',
          );
        }
        return _printMemberContainer(header.toString(), members, indent);
      }(),
    EnumDeclarationNode(
      :final name,
      :final typeParameters,
      :final mixins,
      :final interfaces,
      :final constants,
      :final members,
    ) =>
      () {
        final out = StringBuffer(
          '${pad}enum $name${_printTypeParameters(typeParameters)}',
        );
        if (mixins.isNotEmpty) {
          out.write(' with ${mixins.map(printDartType).join(', ')}');
        }
        if (interfaces.isNotEmpty) {
          out.write(' implements ${interfaces.map(printDartType).join(', ')}');
        }
        out.writeln(' {');
        final innerPad = ' ' * (indent + 2);
        for (var i = 0; i < constants.length; i++) {
          final isLast = i == constants.length - 1;
          final sep = isLast ? (members.isEmpty ? '' : ';') : ',';
          out.writeln('$innerPad${_printEnumConstant(constants[i])}$sep');
        }
        for (final member in members) {
          out.writeln(printDartDeclaration(member, indent: indent + 2));
        }
        out.write('$pad}');
        return out.toString();
      }(),
    TypeAliasDeclarationNode(:final name, :final typeParameters, :final type) =>
      '${pad}typedef $name${_printTypeParameters(typeParameters)} = '
          '${printDartType(type)};',
    FieldDeclarationNode(
      :final variables,
      :final type,
      :final isStatic,
      :final isFinal,
      :final isConst,
      :final isLate,
      :final isCovariant,
    ) =>
      () {
        final parts = <String>[];
        if (isStatic) parts.add('static');
        if (isCovariant) parts.add('covariant');
        if (isLate) parts.add('late');
        if (isConst) {
          parts.add('const');
        } else if (isFinal) {
          parts.add('final');
        }
        if (type != null) {
          parts.add(printDartType(type));
        } else if (!isConst && !isFinal) {
          parts.add('var');
        }
        parts.add(variables.map(_printVariableDeclarator).join(', '));
        return '$pad${parts.join(' ')};';
      }(),
    ConstructorDeclarationNode(
      :final name,
      :final constructorName,
      :final parameters,
      :final initializers,
      :final body,
      :final isConst,
      :final isFactory,
      :final isExternal,
      :final redirectedConstructor,
    ) =>
      () {
        final out = StringBuffer(pad);
        if (isExternal) out.write('external ');
        if (isConst) out.write('const ');
        if (isFactory) out.write('factory ');
        if (!isFactory || name != 'factory') {
          out.write(name);
          if (constructorName != null) out.write('.$constructorName');
        } else if (constructorName != null) {
          out.write(constructorName);
        }
        out.write('(${_printParameters(parameters)})');
        if (redirectedConstructor != null) {
          out.write(' = $redirectedConstructor;');
          return out.toString();
        }
        if (initializers.isNotEmpty) {
          out.write(
            ' : ${initializers.map(_printConstructorInitializer).join(', ')}',
          );
        }
        if (body == null || body is EmptyFunctionBodyNode) {
          out.write(';');
        } else {
          out.write(' ${_printFunctionBody(body, indent: indent)}');
        }
        return out.toString();
      }(),
    FunctionDeclarationNode(
      :final name,
      :final returnType,
      :final typeParameters,
      :final parameters,
      :final body,
      :final isStatic,
      :final isAbstract,
      :final isExternal,
      :final isGetter,
      :final isSetter,
      :final isOperator,
    ) =>
      () {
        final out = StringBuffer(pad);
        if (isExternal) out.write('external ');
        if (isStatic) out.write('static ');
        if (isAbstract && body == null) out.write('abstract ');
        if (returnType != null) {
          out.write('${printDartType(returnType)} ');
        }
        if (isGetter) {
          out.write('get $name');
        } else if (isSetter) {
          out.write('set $name(${_printParameters(parameters)})');
        } else if (isOperator) {
          out.write('operator $name(${_printParameters(parameters)})');
        } else {
          out.write(
            '$name${_printTypeParameters(typeParameters)}'
            '(${_printParameters(parameters)})',
          );
        }
        if (body == null || body is EmptyFunctionBodyNode) {
          out.write(';');
        } else {
          out.write(' ${_printFunctionBody(body, indent: indent)}');
        }
        return out.toString();
      }(),
  };
}

String _printMemberContainer(
  String header,
  List<DeclarationNode> members,
  int indent,
) {
  if (members.isEmpty) return '$header {}';
  final pad = ' ' * indent;
  final out = StringBuffer('$header {\n');
  for (final member in members) {
    out.writeln(printDartDeclaration(member, indent: indent + 2));
  }
  out.write('$pad}');
  return out.toString();
}

/// Prints a [TypeNode] as Dart type syntax.
String printDartType(TypeNode type) {
  final suffix = type.isNullable ? '?' : '';
  return switch (type) {
    NamedTypeNode(:final name, :final typeArguments) =>
      typeArguments.isEmpty
          ? '$name$suffix'
          : '$name<${typeArguments.map(printDartType).join(', ')}>$suffix',
    RecordTypeNode(:final positionalFields, :final namedFields) => () {
      final parts = <String>[
        for (final f in positionalFields) _printRecordTypeField(f),
      ];
      if (namedFields.isNotEmpty) {
        parts.add('{${namedFields.map(_printRecordTypeField).join(', ')}}');
      }
      final trailingComma = positionalFields.length == 1 && namedFields.isEmpty
          ? ','
          : '';
      return '(${parts.join(', ')}$trailingComma)$suffix';
    }(),
    FunctionTypeNode(
      :final returnType,
      :final typeParameters,
      :final parameters,
    ) =>
      () {
        final ret = returnType == null ? '' : '${printDartType(returnType)} ';
        final core =
            '${ret}Function${_printTypeParameters(typeParameters)}'
            '(${_printParameters(parameters)})';
        return type.isNullable ? '($core)?' : core;
      }(),
  };
}

/// Prints a [TypeParameterNode] (`T` or `T extends Bound`).
String printDartTypeParameter(TypeParameterNode param) => param.bound == null
    ? param.name
    : '${param.name} extends ${printDartType(param.bound!)}';

String _printTypeParameters(List<TypeParameterNode> params) =>
    params.isEmpty ? '' : '<${params.map(printDartTypeParameter).join(', ')}>';

/// Prints a [StatementNode] as Dart source code.
String printDartStatement(StatementNode stmt, {int indent = 0}) {
  final pad = ' ' * indent;
  return switch (stmt) {
    EmptyStatementNode() => '$pad;',
    BlockStatementNode(:final statements) => _printBlock(
      statements,
      indent: indent,
    ),
    ExpressionStatementNode(:final expression) =>
      '$pad${printDartExpression(expression)};',
    FunctionDeclarationStatementNode(:final declaration) =>
      printDartDeclaration(declaration, indent: indent),
    VariableDeclarationStatementNode() => '$pad${_printVarDeclInline(stmt)};',
    PatternVariableDeclarationStatementNode(
      :final keyword,
      :final pattern,
      :final expression,
    ) =>
      '$pad$keyword ${printDartPattern(pattern)} = '
          '${printDartExpression(expression)};',
    IfStatementNode(
      :final condition,
      :final casePattern,
      :final whenGuard,
      :final thenBranch,
      :final elseBranch,
    ) =>
      () {
        final cond = StringBuffer(printDartExpression(condition));
        if (casePattern != null) {
          cond.write(' case ${printDartPattern(casePattern)}');
          if (whenGuard != null) {
            cond.write(' when ${printDartExpression(whenGuard)}');
          }
        }
        final out = StringBuffer('${pad}if ($cond) ');
        out.write(_printBranchStatement(thenBranch, indent: indent));
        if (elseBranch != null) {
          out.write(
            ' else ${_printBranchStatement(elseBranch, indent: indent)}',
          );
        }
        return out.toString();
      }(),
    SwitchStatementNode(:final expression, :final cases) => () {
      final out = StringBuffer(
        '${pad}switch (${printDartExpression(expression)}) {\n',
      );
      for (final c in cases) {
        out.writeln(_printSwitchPatternCase(c, indent: indent + 2));
      }
      out.write('$pad}');
      return out.toString();
    }(),
    ForStatementNode(
      :final initialization,
      :final condition,
      :final updates,
      :final body,
    ) =>
      () {
        final initStr = switch (initialization) {
          null => '',
          final VariableDeclarationStatementNode v => _printVarDeclInline(v),
          final ExpressionStatementNode e => printDartExpression(e.expression),
          final other => printDartStatement(
            other,
          ).trim().replaceAll(RegExp(r';$'), ''),
        };
        final condStr = condition == null ? '' : printDartExpression(condition);
        final updStr = updates.map(printDartExpression).join(', ');
        return '${pad}for ($initStr; $condStr; $updStr) '
            '${_printBranchStatement(body, indent: indent)}';
      }(),
    ForInStatementNode(
      :final variable,
      :final pattern,
      :final iterable,
      :final body,
      :final isAsync,
    ) =>
      () {
        final prefix = isAsync ? 'await for' : 'for';
        final lhs = variable != null
            ? _printVarDeclInline(variable)
            : pattern != null
            ? 'final ${printDartPattern(pattern)}'
            : 'final _';
        return '$pad$prefix ($lhs in ${printDartExpression(iterable)}) '
            '${_printBranchStatement(body, indent: indent)}';
      }(),
    WhileStatementNode(:final condition, :final body) =>
      '${pad}while (${printDartExpression(condition)}) '
          '${_printBranchStatement(body, indent: indent)}',
    DoWhileStatementNode(:final body, :final condition) =>
      '${pad}do ${_printBranchStatement(body, indent: indent)} '
          'while (${printDartExpression(condition)});',
    TryStatementNode(:final body, :final catchClauses, :final finallyBlock) =>
      () {
        final out = StringBuffer(
          '${pad}try ${_printBlock(body.statements, indent: indent)}',
        );
        for (final clause in catchClauses) {
          out.write(' ${_printCatchClause(clause, indent: indent)}');
        }
        if (finallyBlock != null) {
          out.write(
            ' finally ${_printBlock(finallyBlock.statements, indent: indent)}',
          );
        }
        return out.toString();
      }(),
    ReturnStatementNode(:final expression) =>
      expression == null
          ? '${pad}return;'
          : '${pad}return ${printDartExpression(expression)};',
    BreakStatementNode(:final label) =>
      label == null ? '${pad}break;' : '${pad}break $label;',
    ContinueStatementNode(:final label) =>
      label == null ? '${pad}continue;' : '${pad}continue $label;',
    RethrowStatementNode() => '${pad}rethrow;',
    YieldStatementNode(:final expression, :final isStar) =>
      '$pad${isStar ? 'yield*' : 'yield'} ${printDartExpression(expression)};',
    AssertStatementNode(:final condition, :final message) =>
      message == null
          ? '${pad}assert(${printDartExpression(condition)});'
          : '${pad}assert(${printDartExpression(condition)}, '
                '${printDartExpression(message)});',
    LabeledStatementNode(:final label, :final statement) =>
      '$pad$label: ${printDartStatement(statement, indent: indent).trimLeft()}',
  };
}

String _printBranchStatement(StatementNode stmt, {required int indent}) =>
    stmt is BlockStatementNode
    ? _printBlock(stmt.statements, indent: indent)
    : printDartStatement(stmt, indent: indent).trimLeft();

String _printBlock(List<StatementNode> statements, {int indent = 0}) {
  if (statements.isEmpty) return '{}';
  if (statements.length == 1) {
    final single = printDartStatement(statements.first).trim();
    if (!single.contains('\n') && single.length <= 72) {
      return '{ $single }';
    }
  }
  final pad = ' ' * indent;
  final out = StringBuffer('{\n');
  for (final stmt in statements) {
    out.writeln(printDartStatement(stmt, indent: indent + 2));
  }
  out.write('$pad}');
  return out.toString();
}

String _printVarDeclInline(VariableDeclarationStatementNode stmt) {
  final parts = <String>[];
  if (stmt.isLate) parts.add('late');
  if (stmt.isConst) {
    parts.add('const');
  } else if (stmt.isFinal) {
    parts.add('final');
  } else if (stmt.isVar && stmt.type == null) {
    parts.add('var');
  }
  if (stmt.type != null) {
    parts.add(printDartType(stmt.type!));
  }
  parts.add(stmt.variables.map(_printVariableDeclarator).join(', '));
  return parts.join(' ');
}

/// Prints a Dart 3 [PatternNode].
String printDartPattern(PatternNode pattern) => switch (pattern) {
  ConstantPatternNode(:final expression) => printDartExpression(expression),
  VariablePatternNode(:final name, :final type, :final isFinal, :final isVar) =>
    () {
      final parts = <String>[
        if (isFinal) 'final',
        if (isVar && type == null) 'var',
        if (type != null) printDartType(type),
        name,
      ];
      return parts.join(' ');
    }(),
  WildcardPatternNode(:final type) =>
    type == null ? '_' : '${printDartType(type)} _',
  RelationalPatternNode(:final operator, :final operand) =>
    '$operator ${printDartExpression(operand)}',
  LogicalPatternNode(:final left, :final operator, :final right) =>
    '${printDartPattern(left)} $operator ${printDartPattern(right)}',
  CastPatternNode(:final pattern, :final type) =>
    '${printDartPattern(pattern)} as ${printDartType(type)}',
  NullCheckPatternNode(:final pattern) => '${printDartPattern(pattern)}?',
  NullAssertPatternNode(:final pattern) => '${printDartPattern(pattern)}!',
  ParenthesizedPatternNode(:final pattern) => '(${printDartPattern(pattern)})',
  ListPatternNode(:final typeArguments, :final elements) =>
    '${typeArguments.isEmpty ? '' : '<${typeArguments.map(printDartType).join(', ')}>'}'
        '[${elements.map(printDartPattern).join(', ')}]',
  RestPatternNode(:final subPattern) =>
    subPattern == null ? '...' : '...${printDartPattern(subPattern)}',
  MapPatternNode(:final typeArguments, :final entries) =>
    '${typeArguments.isEmpty ? '' : '<${typeArguments.map(printDartType).join(', ')}>'}'
        '{${entries.map((e) => '${printDartExpression(e.key)}: ${printDartPattern(e.value)}').join(', ')}}',
  RecordPatternNode(:final fields) => () {
    final trailingComma = fields.length == 1 && fields.first.name == null
        ? ','
        : '';
    return '(${fields.map(_printPatternField).join(', ')}$trailingComma)';
  }(),
  ObjectPatternNode(:final type, :final fields) =>
    '${printDartType(type)}(${fields.map(_printPatternField).join(', ')})',
};

/// Prints an [ExpressionNode] as Dart expression source code.
String printDartExpression(ExpressionNode expr) => switch (expr) {
  IntegerLiteralNode(:final value) => '$value',
  DoubleLiteralNode(:final value) => '$value',
  BooleanLiteralNode(:final value) => value ? 'true' : 'false',
  NullLiteralNode() => 'null',
  SymbolLiteralNode(:final value) => '#$value',
  StringLiteralNode() => _printStringLiteral(expr),
  InterpolatedStringNode(:final parts) => _printInterpolatedString(parts),
  IdentifierNode(:final name) => name,
  ThisExpressionNode() => 'this',
  SuperExpressionNode() => 'super',
  ParenthesizedExpressionNode(:final expression) =>
    '(${printDartExpression(expression)})',
  UnaryExpressionNode(:final operator, :final operand, :final isPrefix) => () {
    final inner = _printUnaryOperand(operand);
    return isPrefix ? '$operator$inner' : '$inner$operator';
  }(),
  BinaryExpressionNode(:final left, :final operator, :final right) =>
    '${printDartExpression(left)} $operator ${printDartExpression(right)}',
  IfNullExpressionNode(:final left, :final right) =>
    '${printDartExpression(left)} ?? ${printDartExpression(right)}',
  ConditionalExpressionNode(
    :final condition,
    :final thenExpression,
    :final elseExpression,
  ) =>
    '${printDartExpression(condition)} ? '
        '${printDartExpression(thenExpression)} : '
        '${printDartExpression(elseExpression)}',
  CascadeExpressionNode(
    :final target,
    :final cascadeSections,
    :final isNullAware,
  ) =>
    () {
      final op = isNullAware ? '?..' : '..';
      final sections = cascadeSections
          .map((s) => '$op${_printCascadeSection(s)}')
          .join('');
      return '${printDartExpression(target)}$sections';
    }(),
  InvocationExpressionNode(
    :final target,
    :final typeArguments,
    :final arguments,
    :final isConst,
    :final hasTargetTypeArguments,
  ) =>
    () {
      final prefix = isConst ? 'const ' : '';
      final typeArgs = typeArguments.isEmpty
          ? ''
          : '<${typeArguments.map(printDartType).join(', ')}>';
      final args = arguments.map(_printArgument).join(', ');
      if (hasTargetTypeArguments && target is PropertyAccessNode) {
        final op = target.isNullAware ? '?.' : '.';
        return '$prefix${printDartExpression(target.target)}$typeArgs'
            '$op${target.propertyName}($args)';
      }
      return '$prefix${printDartExpression(target)}$typeArgs($args)';
    }(),
  PropertyAccessNode(:final target, :final propertyName, :final isNullAware) =>
    '${printDartExpression(target)}${isNullAware ? '?.' : '.'}$propertyName',
  IndexExpressionNode(:final target, :final index, :final isNullAware) =>
    '${printDartExpression(target)}${isNullAware ? '?[' : '['}'
        '${printDartExpression(index)}]',
  ThrowExpressionNode(:final expression) =>
    'throw ${printDartExpression(expression)}',
  AwaitExpressionNode(:final expression) =>
    'await ${printDartExpression(expression)}',
  TypeTestExpressionNode(:final expression, :final type, :final isNegated) =>
    '${printDartExpression(expression)} ${isNegated ? 'is!' : 'is'} '
        '${printDartType(type)}',
  TypeCastExpressionNode(:final expression, :final type) =>
    '${printDartExpression(expression)} as ${printDartType(type)}',
  SwitchExpressionNode(:final expression, :final cases) =>
    'switch (${printDartExpression(expression)}) '
        '{ ${cases.map(_printSwitchExpressionCase).join(', ')} }',
  CollectionLiteralNode(
    :final typeArguments,
    :final elements,
    :final isConst,
    :final isBraced,
  ) =>
    () {
      final useBraces =
          isBraced ||
          typeArguments.length == 2 ||
          elements.any(_containsMapEntry);
      final prefix = isConst ? 'const ' : '';
      final typeArgs = typeArguments.isEmpty
          ? ''
          : '<${typeArguments.map(printDartType).join(', ')}>';
      final body = elements.map(_printCollectionElement).join(', ');
      return useBraces ? '$prefix$typeArgs{$body}' : '$prefix$typeArgs[$body]';
    }(),
  RecordLiteralNode(:final fields, :final isConst) => () {
    final prefix = isConst ? 'const ' : '';
    final trailingComma = fields.length == 1 && fields.first.name == null
        ? ','
        : '';
    return '$prefix(${fields.map(_printRecordLiteralField).join(', ')}$trailingComma)';
  }(),
  FunctionExpressionNode(
    :final typeParameters,
    :final parameters,
    :final body,
  ) =>
    '${_printTypeParameters(typeParameters)}'
        '(${_printParameters(parameters)}) ${_printFunctionBody(body, isLambda: true)}',
};

String _printUnaryOperand(ExpressionNode operand) => switch (operand) {
  BinaryExpressionNode() ||
  ConditionalExpressionNode() ||
  IfNullExpressionNode() ||
  CascadeExpressionNode() ||
  TypeTestExpressionNode() ||
  TypeCastExpressionNode() => '(${printDartExpression(operand)})',
  _ => printDartExpression(operand),
};

String _printCascadeSection(ExpressionNode section) => switch (section) {
  PropertyAccessNode(target: ThisExpressionNode(), :final propertyName) =>
    propertyName,
  IndexExpressionNode(target: ThisExpressionNode(), :final index) =>
    '[${printDartExpression(index)}]',
  InvocationExpressionNode(
    target: PropertyAccessNode(
      target: ThisExpressionNode(),
      :final propertyName,
    ),
    :final typeArguments,
    :final arguments,
  ) =>
    '$propertyName'
        '${typeArguments.isEmpty ? '' : '<${typeArguments.map(printDartType).join(', ')}>'}'
        '(${arguments.map(_printArgument).join(', ')})',
  BinaryExpressionNode(:final left, :final operator, :final right) =>
    '${_printCascadeSection(left)} $operator ${printDartExpression(right)}',
  _ => printDartExpression(section),
};

bool _containsMapEntry(CollectionElementNode elem) => switch (elem) {
  MapEntryElementNode() => true,
  IfElementNode(:final thenElement, :final elseElement) =>
    _containsMapEntry(thenElement) ||
        (elseElement != null && _containsMapEntry(elseElement)),
  ForElementNode(:final body) => _containsMapEntry(body),
  ForInElementNode(:final body) => _containsMapEntry(body),
  ExpressionElementNode() || SpreadElementNode() => false,
};

String _printStringLiteral(StringLiteralNode node) {
  final value = node.value;
  if (node.isRaw) {
    final hasNewline = value.contains('\n') || value.contains('\r');
    if (hasNewline) {
      if (!value.contains("'''")) return "r'''$value'''";
      return 'r"""$value"""';
    }
    if (!value.contains("'")) return "r'$value'";
    if (!value.contains('"')) return 'r"$value"';
    if (!value.contains("'''")) return "r'''$value'''";
    return 'r"""$value"""';
  }
  final hasNewline = value.contains('\n') || value.contains('\r');
  if (hasNewline) {
    if (!value.contains("'''")) return "'''$value'''";
    return '"""$value"""';
  }
  final hasUnescapedSingle = _hasUnescapedChar(value, 0x27);
  final hasUnescapedDouble = _hasUnescapedChar(value, 0x22);
  if (!hasUnescapedSingle) return "'$value'";
  if (!hasUnescapedDouble) return '"$value"';
  return "'${_escapeUnescapedQuote(value, 0x27)}'";
}

String _printInterpolatedString(List<DartNode> parts) {
  var hasNewline = false;
  var hasUnescapedSingle = false;
  var hasUnescapedDouble = false;
  for (final part in parts) {
    if (part is StringLiteralNode) {
      if (part.value.contains('\n') || part.value.contains('\r')) {
        hasNewline = true;
      }
      if (_hasUnescapedChar(part.value, 0x27)) hasUnescapedSingle = true;
      if (_hasUnescapedChar(part.value, 0x22)) hasUnescapedDouble = true;
    }
  }
  final quote = hasNewline
      ? "'''"
      : (hasUnescapedSingle && !hasUnescapedDouble ? '"' : "'");
  final out = StringBuffer(quote);
  for (var i = 0; i < parts.length; i++) {
    final part = parts[i];
    if (part is StringLiteralNode) {
      if (quote == "'") {
        out.write(_escapeUnescapedQuote(part.value, 0x27));
      } else if (quote == '"') {
        out.write(_escapeUnescapedQuote(part.value, 0x22));
      } else {
        out.write(part.value);
      }
    } else if (part is IdentifierNode) {
      final next = i + 1 < parts.length ? parts[i + 1] : null;
      final nextStartsIdent =
          next is StringLiteralNode &&
          next.value.isNotEmpty &&
          _isDartIdentPart(next.value.codeUnitAt(0));
      if (nextStartsIdent) {
        out.write('\${${part.name}}');
      } else {
        out.write('\$${part.name}');
      }
    } else if (part is ExpressionNode) {
      out.write('\${${printDartExpression(part)}}');
    }
  }
  out.write(quote);
  return out.toString();
}

bool _isDartIdentPart(int c) =>
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A) ||
    (c >= 0x30 && c <= 0x39) ||
    c == 0x5F ||
    c == 0x24;

bool _hasUnescapedChar(String value, int target) {
  var escaped = false;
  for (var i = 0; i < value.length; i++) {
    final c = value.codeUnitAt(i);
    if (escaped) {
      escaped = false;
    } else if (c == 0x5C) {
      escaped = true;
    } else if (c == target) {
      return true;
    }
  }
  return false;
}

String _escapeUnescapedQuote(String value, int target) {
  final out = StringBuffer();
  var escaped = false;
  for (var i = 0; i < value.length; i++) {
    final c = value.codeUnitAt(i);
    if (escaped) {
      out.writeCharCode(c);
      escaped = false;
    } else if (c == 0x5C) {
      out.writeCharCode(c);
      escaped = true;
    } else if (c == target) {
      out.write(r'\');
      out.writeCharCode(c);
    } else {
      out.writeCharCode(c);
    }
  }
  return out.toString();
}

String _escapeSingleQuote(String value) =>
    value.replaceAll(r'\', r'\\').replaceAll("'", r"\'");

String _printAnnotation(AnnotationNode node) => node.arguments.isEmpty
    ? '@${node.name}'
    : '@${node.name}(${node.arguments.map(_printArgument).join(', ')})';

String _printArgument(ArgumentNode arg) => arg.name == null
    ? printDartExpression(arg.value)
    : '${arg.name}: ${printDartExpression(arg.value)}';

String _printCombinator(CombinatorNode comb) => switch (comb) {
  ShowCombinatorNode(:final identifiers) => 'show ${identifiers.join(', ')}',
  HideCombinatorNode(:final identifiers) => 'hide ${identifiers.join(', ')}',
};

String _printConfigurationUri(ConfigurationUriNode config) =>
    config.value == null
    ? "if (${config.name}) '${_escapeSingleQuote(config.uri)}'"
    : "if (${config.name} == '${_escapeSingleQuote(config.value!)}') "
          "'${_escapeSingleQuote(config.uri)}'";

String _printEnumConstant(EnumConstantNode c) {
  final out = StringBuffer(c.name);
  if (c.typeArguments.isNotEmpty) {
    out.write('<${c.typeArguments.map(printDartType).join(', ')}>');
  }
  if (c.arguments.isNotEmpty) {
    out.write('(${c.arguments.map(_printArgument).join(', ')})');
  }
  return out.toString();
}

String _printConstructorInitializer(ConstructorInitializerNode init) =>
    switch (init) {
      SuperConstructorInitializerNode(
        :final constructorName,
        :final arguments,
      ) =>
        'super${constructorName == null ? '' : '.$constructorName'}'
            '(${arguments.map(_printArgument).join(', ')})',
      RedirectingConstructorInitializerNode(
        :final constructorName,
        :final arguments,
      ) =>
        'this${constructorName == null ? '' : '.$constructorName'}'
            '(${arguments.map(_printArgument).join(', ')})',
      FieldInitializerNode(:final fieldName, :final value, :final hasThis) =>
        '${hasThis ? 'this.' : ''}$fieldName = ${printDartExpression(value)}',
      AssertInitializerNode(:final assertStatement) =>
        assertStatement.message == null
            ? 'assert(${printDartExpression(assertStatement.condition)})'
            : 'assert(${printDartExpression(assertStatement.condition)}, '
                  '${printDartExpression(assertStatement.message!)})',
    };

String _printVariableDeclarator(VariableDeclaratorNode v) =>
    v.initializer == null
    ? v.name
    : '${v.name} = ${printDartExpression(v.initializer!)}';

String _printRecordTypeField(RecordTypeFieldNode field) => field.name == null
    ? printDartType(field.type)
    : '${printDartType(field.type)} ${field.name}';

String _printRecordLiteralField(RecordLiteralFieldNode field) =>
    field.name == null
    ? printDartExpression(field.value)
    : '${field.name}: ${printDartExpression(field.value)}';

String _printPatternField(PatternFieldNode field) => field.name == null
    ? printDartPattern(field.pattern)
    : '${field.name}: ${printDartPattern(field.pattern)}';

String _printSwitchExpressionCase(SwitchExpressionCaseNode c) {
  final guard = c.whenGuard == null
      ? ''
      : ' when ${printDartExpression(c.whenGuard!)}';
  return '${printDartPattern(c.pattern)}$guard => ${printDartExpression(c.body)}';
}

String _printSwitchPatternCase(SwitchPatternCaseNode c, {int indent = 0}) {
  final pad = ' ' * indent;
  final out = StringBuffer();
  for (final label in c.labels) {
    out.writeln('$pad$label:');
  }
  if (c.isDefault) {
    out.writeln('${pad}default:');
  } else {
    for (var i = 0; i < c.patterns.length; i++) {
      final isLast = i == c.patterns.length - 1;
      final guard = isLast && c.whenGuard != null
          ? ' when ${printDartExpression(c.whenGuard!)}'
          : '';
      out.writeln('${pad}case ${printDartPattern(c.patterns[i])}$guard:');
    }
  }
  for (final stmt in c.statements) {
    out.writeln(printDartStatement(stmt, indent: indent + 2));
  }
  return out.toString().trimRight();
}

String _printCatchClause(CatchClauseNode clause, {int indent = 0}) {
  final out = StringBuffer();
  if (clause.exceptionType != null) {
    out.write('on ${printDartType(clause.exceptionType!)}');
    if (clause.exceptionParameter != null) out.write(' ');
  }
  if (clause.exceptionParameter != null) {
    if (clause.stackTraceParameter != null) {
      out.write(
        'catch (${clause.exceptionParameter}, ${clause.stackTraceParameter})',
      );
    } else {
      out.write('catch (${clause.exceptionParameter})');
    }
  }
  out.write(' ${_printBlock(clause.body.statements, indent: indent)}');
  return out.toString();
}

String _printCollectionElement(CollectionElementNode elem) => switch (elem) {
  ExpressionElementNode(:final expression, :final isNullAware) =>
    '${isNullAware ? '?' : ''}${printDartExpression(expression)}',
  MapEntryElementNode(
    :final key,
    :final value,
    :final isKeyNullAware,
    :final isValueNullAware,
  ) =>
    '${isKeyNullAware ? '?' : ''}${printDartExpression(key)}: '
        '${isValueNullAware ? '?' : ''}${printDartExpression(value)}',
  SpreadElementNode(:final expression, :final isNullAware) =>
    '${isNullAware ? '...?' : '...'}${printDartExpression(expression)}',
  IfElementNode(
    :final condition,
    :final casePattern,
    :final whenGuard,
    :final thenElement,
    :final elseElement,
  ) =>
    () {
      final cond = StringBuffer(printDartExpression(condition));
      if (casePattern != null) {
        cond.write(' case ${printDartPattern(casePattern)}');
        if (whenGuard != null) {
          cond.write(' when ${printDartExpression(whenGuard)}');
        }
      }
      final tail = elseElement == null
          ? ''
          : ' else ${_printCollectionElement(elseElement)}';
      return 'if ($cond) ${_printCollectionElement(thenElement)}$tail';
    }(),
  ForElementNode(
    :final initialization,
    :final condition,
    :final updates,
    :final body,
  ) =>
    () {
      final initStr = switch (initialization) {
        null => '',
        final VariableDeclarationStatementNode v => _printVarDeclInline(v),
        final ExpressionStatementNode e => printDartExpression(e.expression),
        final other => printDartStatement(
          other,
        ).trim().replaceAll(RegExp(r';$'), ''),
      };
      final condStr = condition == null ? '' : printDartExpression(condition);
      final updStr = updates.map(printDartExpression).join(', ');
      return 'for ($initStr; $condStr; $updStr) ${_printCollectionElement(body)}';
    }(),
  ForInElementNode(
    :final variable,
    :final pattern,
    :final iterable,
    :final body,
    :final isAsync,
  ) =>
    () {
      final prefix = isAsync ? 'await for' : 'for';
      final lhs = variable != null
          ? _printVarDeclInline(variable)
          : pattern != null
          ? 'final ${printDartPattern(pattern)}'
          : 'final _';
      return '$prefix ($lhs in ${printDartExpression(iterable)}) '
          '${_printCollectionElement(body)}';
    }(),
};

String _printParameters(List<ParameterNode> parameters) {
  final requiredPos = <ParameterNode>[];
  final optionalPos = <ParameterNode>[];
  final named = <ParameterNode>[];
  for (final p in parameters) {
    if (p.isNamed) {
      named.add(p);
    } else if (p.isOptionalPositional || p.defaultValue != null) {
      optionalPos.add(p);
    } else {
      requiredPos.add(p);
    }
  }
  final parts = <String>[
    for (final p in requiredPos) _printParameter(p),
    if (optionalPos.isNotEmpty)
      '[${optionalPos.map(_printParameter).join(', ')}]',
    if (named.isNotEmpty) '{${named.map(_printParameter).join(', ')}}',
  ];
  return parts.join(', ');
}

String _printParameter(ParameterNode param) {
  final parts = <String>[
    for (final m in param.metadata) _printAnnotation(m),
    if (param.isRequired) 'required',
    if (param.isFinal) 'final',
    if (param.isVar && param.type == null) 'var',
  ];
  switch (param) {
    case SimpleParameterNode(
      :final name,
      :final type,
      :final defaultValue,
      :final isThis,
      :final isSuper,
    ):
      if (type != null) parts.add(printDartType(type));
      final prefix = isThis
          ? 'this.'
          : isSuper
          ? 'super.'
          : '';
      parts.add('$prefix$name');
      if (defaultValue != null) {
        parts.add('= ${printDartExpression(defaultValue)}');
      }
    case FunctionTypedParameterNode(
      :final name,
      :final type,
      :final parameters,
      :final defaultValue,
    ):
      if (type != null) parts.add(printDartType(type));
      parts.add('$name(${_printParameters(parameters)})');
      if (defaultValue != null) {
        parts.add('= ${printDartExpression(defaultValue)}');
      }
  }
  return parts.join(' ');
}

String _printFunctionBody(
  FunctionBodyNode body, {
  int indent = 0,
  bool isLambda = false,
}) {
  final asyncPrefix = switch ((body.isAsync, body.isGenerator)) {
    (true, true) => 'async* ',
    (true, false) => 'async ',
    (false, true) => 'sync* ',
    (false, false) => '',
  };
  return switch (body) {
    EmptyFunctionBodyNode() => ';',
    ExpressionFunctionBodyNode(:final expression) =>
      '$asyncPrefix=> ${printDartExpression(expression)}${isLambda ? '' : ';'}',
    BlockFunctionBodyNode(:final block) =>
      '$asyncPrefix${_printBlock(block.statements, indent: indent)}',
  };
}
