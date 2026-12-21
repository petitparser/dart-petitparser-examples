part of 'expr_importer.dart';

extension _DartExprImporterKeywords on DartExprImporter {
  /// Collects keyword strings added dynamically inside helper methods such as
  /// Pascal's `token(String string) { if (_isKeyword.accept(string)) { _keywords.add(string); ... } }`.
  void _collectDynamicKeywordSetsImpl(List<FunctionDeclarationNode> functions) {
    final helperToSet =
        <
          String,
          ({
            String setName,
            bool ignoreCase,
            ExpressionNode condition,
            String? paramName,
          })
        >{};
    for (final fn in functions) {
      if (fn.body case BlockFunctionBodyNode(:final block)) {
        for (final stmt in block.statements) {
          if (stmt is IfStatementNode) {
            final setName = _findSetAddName(stmt.thenBranch);
            if (setName != null) {
              final isCaseInsensitive = _astHasIgnoreCaseTrue(stmt.thenBranch);
              helperToSet[fn.name] = (
                setName: setName,
                ignoreCase: isCaseInsensitive,
                condition: stmt.condition,
                paramName: fn.parameters.firstOrNull?.name,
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
            _refFunctionNames.contains((node.target as IdentifierNode).name) &&
            node.arguments.length >= 2) {
          final targetName = _extractRuleRefName(node.arguments[0].value);
          final info = helperToSet[targetName];
          final arg = node.arguments[1].value;
          if (info != null && arg is StringLiteralNode) {
            final word = decodeDartString(arg);
            final paramName = info.paramName;
            final condResult = paramName == null
                ? null
                : _evalBoolCondition(info.condition, {paramName: word});
            if (condResult == true) {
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

  /// Walks the AST of [node] to check for a named argument `ignoreCase: true`.
  bool _astHasIgnoreCaseTrue(DartNode? node) {
    if (node == null) return false;
    switch (node) {
      case BlockStatementNode(:final statements):
        return statements.any(_astHasIgnoreCaseTrue);
      case ExpressionStatementNode(:final expression):
        return _astHasIgnoreCaseTrue(expression);
      case ReturnStatementNode(:final expression):
        return _astHasIgnoreCaseTrue(expression);
      case IfStatementNode(
        :final condition,
        :final thenBranch,
        :final elseBranch,
      ):
        return _astHasIgnoreCaseTrue(condition) ||
            _astHasIgnoreCaseTrue(thenBranch) ||
            _astHasIgnoreCaseTrue(elseBranch);
      case VariableDeclarationStatementNode(:final variables):
        return variables.any((v) => _astHasIgnoreCaseTrue(v.initializer));
      case InvocationExpressionNode(:final target, :final arguments):
        for (final arg in arguments) {
          if (arg.name == 'ignoreCase' &&
              arg.value is BooleanLiteralNode &&
              (arg.value as BooleanLiteralNode).value) {
            return true;
          }
          if (_astHasIgnoreCaseTrue(arg.value)) return true;
        }
        return _astHasIgnoreCaseTrue(target);
      case PropertyAccessNode(:final target):
        return _astHasIgnoreCaseTrue(target);
      case ParenthesizedExpressionNode(:final expression):
        return _astHasIgnoreCaseTrue(expression);
      case BinaryExpressionNode(:final left, :final right):
        return _astHasIgnoreCaseTrue(left) || _astHasIgnoreCaseTrue(right);
      case CascadeExpressionNode(:final target, :final cascadeSections):
        return _astHasIgnoreCaseTrue(target) ||
            cascadeSections.any(_astHasIgnoreCaseTrue);
      case ConditionalExpressionNode(
        :final condition,
        :final thenExpression,
        :final elseExpression,
      ):
        return _astHasIgnoreCaseTrue(condition) ||
            _astHasIgnoreCaseTrue(thenExpression) ||
            _astHasIgnoreCaseTrue(elseExpression);
      case CollectionLiteralNode(:final elements):
        return elements.any((e) {
          if (e is ExpressionElementNode) {
            return _astHasIgnoreCaseTrue(e.expression);
          }
          return false;
        });
      default:
        return false;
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

  /// Whether [fn] inspects a `String` parameter structurally (indexing,
  /// `ignoreCase`, or branching) and should be specialized at call sites.
  bool _needsStringSpecializationImpl(FunctionDeclarationNode fn) {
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
            _charFactoryNames.contains(target.name)) {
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
      case UnaryExpressionNode(:final operand):
        return _exprNeedsStringSpecialization(operand, stringParams);
      case ConditionalExpressionNode(
        :final condition,
        :final thenExpression,
        :final elseExpression,
      ):
        return _exprNeedsStringSpecialization(condition, stringParams) ||
            _exprNeedsStringSpecialization(thenExpression, stringParams) ||
            _exprNeedsStringSpecialization(elseExpression, stringParams);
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
        if (isParserType(type)) {
          hasParserCase = true;
        } else if (type is NamedTypeNode && type.name == 'String') {
          hasStringCase = true;
        }
      }
    }
    return hasStringCase && hasParserCase;
  }

  GrammarExpr? _trySpecializeHelper(
    FunctionDeclarationNode fn,
    List<ArgumentNode> arguments, {
    required String callerRule,
    required Map<String, GrammarExpr> callerLocals,
    required Set<String> callerParams,
    required Map<String, String> callerStringParams,
    required Map<String, ExprBuilderState> builders,
    required Map<ExprBuilderState, String> builderVarNames,
    required Map<ExprBuilderState, String>? emittedBuilderTopNames,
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
          builderVarNames: builderVarNames,
          emittedBuilderTopNames: emittedBuilderTopNames,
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
        builderVarNames: builderVarNames,
        emittedBuilderTopNames: emittedBuilderTopNames,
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
}
