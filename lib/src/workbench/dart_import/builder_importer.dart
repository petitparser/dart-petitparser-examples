part of 'expr_importer.dart';

extension _DartExprImporterBuilders on DartExprImporter {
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

  ExprBuilderState? _extractGroupOwner(
    ExpressionNode node,
    Map<String, ExprBuilderState> builders,
  ) {
    if (node is InvocationExpressionNode && node.target is PropertyAccessNode) {
      final prop = node.target as PropertyAccessNode;
      if (prop.propertyName == 'group' && prop.target is IdentifierNode) {
        return builders[(prop.target as IdentifierNode).name];
      }
    }
    return null;
  }

  void _tryApplyBuilderStatement(
    ExpressionNode expr, {
    required Map<String, ExprBuilderState> builders,
    required Map<ExprBuilderState, String> builderVarNames,
    required Map<ExprBuilderState, String> emittedBuilderTopNames,
    required Map<String, (ExprBuilderState, ExprGroupState)> groupVars,
    required String ruleName,
    required Map<String, GrammarExpr> locals,
    required Set<String> params,
    required Map<String, String> stringParams,
    required List<GrammarRule> extraRules,
  }) {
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
              builderVarNames: builderVarNames,
              emittedBuilderTopNames: emittedBuilderTopNames,
              extraRules: extraRules,
            );
          }
          return;
        }
        final groupEntry = groupVars[targetName];
        if (groupEntry != null) {
          final (ownerBuilder, group) = groupEntry;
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
              builderVarNames: builderVarNames,
              emittedBuilderTopNames: emittedBuilderTopNames,
              extraRules: extraRules,
            );
          }
          return;
        }
      }

      final builder = _extractGroupOwner(rootTarget, builders);
      if (builder != null) {
        final group = ExprGroupState();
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
            builderVarNames: builderVarNames,
            emittedBuilderTopNames: emittedBuilderTopNames,
            extraRules: extraRules,
          );
        }
        builder.groups.add(group);
        return;
      }
    }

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
            builderVarNames: builderVarNames,
            emittedBuilderTopNames: emittedBuilderTopNames,
            extraRules: extraRules,
          );
          return;
        }
        final groupEntry = groupVars[targetName];
        if (groupEntry != null) {
          final (ownerBuilder, group) = groupEntry;
          _applyBuilderSection(
            expr,
            builder: ownerBuilder,
            group: group,
            ruleName: ruleName,
            locals: locals,
            params: params,
            stringParams: stringParams,
            builders: builders,
            builderVarNames: builderVarNames,
            emittedBuilderTopNames: emittedBuilderTopNames,
            extraRules: extraRules,
          );
          return;
        }
      }
      final ownerBuilder = _extractGroupOwner(prop.target, builders);
      if (ownerBuilder != null) {
        final group = ExprGroupState();
        _applyBuilderSection(
          expr,
          builder: ownerBuilder,
          group: group,
          ruleName: ruleName,
          locals: locals,
          params: params,
          stringParams: stringParams,
          builders: builders,
          builderVarNames: builderVarNames,
          emittedBuilderTopNames: emittedBuilderTopNames,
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
    required ExprBuilderState builder,
    required ExprGroupState? group,
    required String ruleName,
    required Map<String, GrammarExpr> locals,
    required Set<String> params,
    required Map<String, String> stringParams,
    required Map<String, ExprBuilderState> builders,
    required Map<ExprBuilderState, String> builderVarNames,
    required Map<ExprBuilderState, String> emittedBuilderTopNames,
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
      builderVarNames: builderVarNames,
      emittedBuilderTopNames: emittedBuilderTopNames,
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

  ExprGroupState _ensureGroup(ExprBuilderState builder) {
    final g = ExprGroupState();
    builder.groups.add(g);
    return g;
  }

  void _applySortSection(List<String> list, List<ArgumentNode> arguments) {
    if (arguments.isEmpty) {
      list.sort();
      return;
    }
    final comparator = arguments.first.value;
    if (comparator is! FunctionExpressionNode ||
        comparator.parameters.length != 2 ||
        comparator.body is! ExpressionFunctionBodyNode) {
      return;
    }
    final paramA = comparator.parameters[0].name;
    final paramB = comparator.parameters[1].name;
    final expr = (comparator.body as ExpressionFunctionBodyNode).expression;

    // Recognize `x.compareTo(y)` and `x.length.compareTo(y.length)`.
    if (expr is InvocationExpressionNode &&
        expr.target is PropertyAccessNode &&
        expr.arguments.length == 1) {
      final prop = expr.target as PropertyAccessNode;
      if (prop.propertyName == 'compareTo') {
        final lhs = prop.target;
        final rhs = expr.arguments.first.value;
        if (lhs is PropertyAccessNode &&
            lhs.propertyName == 'length' &&
            lhs.target is IdentifierNode &&
            rhs is PropertyAccessNode &&
            rhs.propertyName == 'length' &&
            rhs.target is IdentifierNode) {
          final lhsName = (lhs.target as IdentifierNode).name;
          final rhsName = (rhs.target as IdentifierNode).name;
          if (lhsName == paramB && rhsName == paramA) {
            list.sort((a, b) => b.length.compareTo(a.length));
          } else if (lhsName == paramA && rhsName == paramB) {
            list.sort((a, b) => a.length.compareTo(b.length));
          }
          return;
        }
        if (lhs is IdentifierNode && rhs is IdentifierNode) {
          if (lhs.name == paramA && rhs.name == paramB) {
            list.sort((a, b) => a.compareTo(b));
          } else if (lhs.name == paramB && rhs.name == paramA) {
            list.sort((a, b) => b.compareTo(a));
          }
          return;
        }
      }
    }

    // Recognize `b.length - a.length` and `a.length - b.length`.
    if (expr is BinaryExpressionNode &&
        expr.operator == '-' &&
        expr.left is PropertyAccessNode &&
        expr.right is PropertyAccessNode) {
      final lhs = expr.left as PropertyAccessNode;
      final rhs = expr.right as PropertyAccessNode;
      if (lhs.propertyName == 'length' &&
          rhs.propertyName == 'length' &&
          lhs.target is IdentifierNode &&
          rhs.target is IdentifierNode) {
        final lhsName = (lhs.target as IdentifierNode).name;
        final rhsName = (rhs.target as IdentifierNode).name;
        if (lhsName == paramB && rhsName == paramA) {
          list.sort((a, b) => b.length.compareTo(a.length));
        } else if (lhsName == paramA && rhsName == paramB) {
          list.sort((a, b) => a.length.compareTo(b.length));
        }
      }
    }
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
}
