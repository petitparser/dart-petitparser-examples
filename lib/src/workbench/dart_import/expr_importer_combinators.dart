part of 'expr_importer.dart';

extension _DartExprImporterCombinators on DartExprImporter {
  GrammarExpr _convertSwitchExpr(
    ExpressionNode switched,
    List<SwitchExpressionCaseNode> cases, {
    required String ruleName,
    required Map<String, GrammarExpr> locals,
    required Set<String> params,
    required Map<String, String> stringParams,
    required Map<String, ExprBuilderState> builders,
    required Map<ExprBuilderState, String> builderVarNames,
    required Map<ExprBuilderState, String>? emittedBuilderTopNames,
    required List<GrammarRule>? extraRules,
    required int inlineDepth,
  }) {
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
        if (isParserType(type)) {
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
        builderVarNames: builderVarNames,
        emittedBuilderTopNames: emittedBuilderTopNames,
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
        builderVarNames: builderVarNames,
        emittedBuilderTopNames: emittedBuilderTopNames,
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
        builderVarNames: builderVarNames,
        emittedBuilderTopNames: emittedBuilderTopNames,
        extraRules: extraRules,
        inlineDepth: inlineDepth,
      );
    }

    diagnostics.add(
      GrammarDiagnostic(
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
    required Map<String, ExprBuilderState> builders,
    required Map<ExprBuilderState, String> builderVarNames,
    required Map<ExprBuilderState, String>? emittedBuilderTopNames,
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
      builderVarNames: builderVarNames,
      emittedBuilderTopNames: emittedBuilderTopNames,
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
      case 'ref6':
      case 'ref7':
      case 'ref8':
      case 'ref9':
        if (posArgs.isEmpty) {
          return const RefExpr('unknown');
        }
        final targetName = _extractRuleRefName(posArgs.first.value);
        if (targetName == null) {
          diagnostics.add(
            GrammarDiagnostic(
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
          builderVarNames: builderVarNames,
          emittedBuilderTopNames: emittedBuilderTopNames,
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
        final ignoreCase = _namedBool(arguments, 'ignoreCase');
        final str = _evalString(
          posArgs.first.value,
          ruleName: ruleName,
          stringParams: stringParams,
        );
        if (str != null) {
          return StringLiteralExpr(str, ignoreCase: ignoreCase);
        }
        return const BuiltinCharExpr(BuiltinChar.any);

      case 'string':
        if (posArgs.isEmpty) return const StringLiteralExpr('');
        final argNode = posArgs.first.value;
        final ignoreCase = _namedBool(arguments, 'ignoreCase');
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
        if (posArgs.isEmpty) return const BuiltinCharExpr(BuiltinChar.any);
        final pat = _evalString(
          posArgs.first.value,
          ruleName: ruleName,
          stringParams: stringParams,
        );
        if (pat != null) {
          if (pat.isEmpty) return const FailureExpr('empty pattern');
          final ignoreCase = _namedBool(arguments, 'ignoreCase');
          final effectivePat = ignoreCase ? expandPatternIgnoreCase(pat) : pat;
          return CharClassExpr(escapePatternForPeg(effectivePat));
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
          return buildAnyOfExpr(
            chars,
            ignoreCase: _namedBool(arguments, 'ignoreCase'),
            unicode: _namedBool(arguments, 'unicode'),
          );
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
          return buildNoneOfExpr(
            chars,
            ignoreCase: _namedBool(arguments, 'ignoreCase'),
            unicode: _namedBool(arguments, 'unicode'),
          );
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
            return buildRangeExpr(
              start,
              stop,
              ignoreCase: _namedBool(arguments, 'ignoreCase'),
              unicode: _namedBool(arguments, 'unicode'),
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
          printDartExpression(valNode),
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
        if (ruleFunctions.containsKey(name) || knownRuleNames.contains(name)) {
          return _buildRuleInvocation(
            name,
            arguments,
            ruleName: ruleName,
            locals: locals,
            params: params,
            stringParams: stringParams,
            builders: builders,
            builderVarNames: builderVarNames,
            emittedBuilderTopNames: emittedBuilderTopNames,
            extraRules: extraRules,
            inlineDepth: inlineDepth,
          );
        }
        diagnostics.add(
          GrammarDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported function "$name(...)"; substituted any().',
            ruleName: ruleName,
          ),
        );
        return const BuiltinCharExpr(BuiltinChar.any);
    }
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
    required Map<String, ExprBuilderState> builders,
    required Map<ExprBuilderState, String> builderVarNames,
    required Map<ExprBuilderState, String>? emittedBuilderTopNames,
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
      builderVarNames: builderVarNames,
      emittedBuilderTopNames: emittedBuilderTopNames,
      extraRules: extraRules,
      inlineDepth: inlineDepth,
    );

    if (method == 'toParser') {
      final ignoreCase = _namedBool(arguments, 'ignoreCase');
      final str = _evalStringSilent(receiver, stringParams);
      if (str != null) {
        return StringLiteralExpr(str, ignoreCase: ignoreCase);
      }
      return sub(receiver);
    }

    ChoiceFailureJoiner parseFailureJoiner(ExpressionNode? node) {
      final name = switch (node) {
        IdentifierNode(:final name) => name,
        PropertyAccessNode(:final propertyName) => propertyName,
        _ => null,
      };
      return switch (name) {
        'selectFirst' => ChoiceFailureJoiner.selectFirst,
        'selectFarthest' => ChoiceFailureJoiner.selectFarthest,
        'selectFarthestJoined' => ChoiceFailureJoiner.selectFarthestJoined,
        _ => ChoiceFailureJoiner.selectLast,
      };
    }

    if (method == 'toChoiceParser') {
      final joiner = parseFailureJoiner(namedArg('failureJoiner')?.value);
      if (receiver is CollectionLiteralNode) {
        return ChoiceExpr(
          _convertCollection(
            receiver,
            ruleName,
            locals,
            params,
            stringParams,
            builders,
            builderVarNames,
            emittedBuilderTopNames,
            extraRules,
            inlineDepth,
          ),
          failureJoiner: joiner,
        );
      }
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
          ], failureJoiner: joiner);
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
            builderVarNames,
            emittedBuilderTopNames,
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
        return RepeatExpr(
          base,
          0,
          null,
          asString: true,
          message: msgNode == null
              ? null
              : _evalStringSilent(msgNode, stringParams),
        );
      case 'plus':
        return RepeatExpr(base, 1, null);
      case 'plusString':
        final msgNode = namedArg('message')?.value;
        return RepeatExpr(
          base,
          1,
          null,
          asString: true,
          message: msgNode == null
              ? null
              : _evalStringSilent(msgNode, stringParams),
        );
      case 'optional':
        return OptionalExpr(base);
      case 'optionalWith':
        final defaultNode = posArgs.firstOrNull?.value;
        if (defaultNode == null) return OptionalExpr(base);
        return OptionalExpr(
          base,
          defaultValue: printDartExpression(defaultNode),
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
        return RepeatExpr(
          base,
          count,
          count,
          asString: true,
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
        return RepeatExpr(
          base,
          min,
          max,
          asString: true,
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
        final sep = posArgs.isEmpty
            ? const StringLiteralExpr(',')
            : sub(posArgs.first.value);
        return SeparatedExpr(base, sep, min: 0);
      case 'plusSeparated':
        final sep = posArgs.isEmpty
            ? const StringLiteralExpr(',')
            : sub(posArgs.first.value);
        return SeparatedExpr(base, sep, min: 1);
      case 'timesSeparated':
        final sep = posArgs.isEmpty
            ? const StringLiteralExpr(',')
            : sub(posArgs.first.value);
        final count = posArgs.length < 2
            ? 1
            : (_evalInt(posArgs[1].value, ruleName: ruleName) ?? 1);
        return SeparatedExpr(base, sep, min: count, max: count);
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
        final msgNode = namedArg('message')?.value;
        final msg = msgNode == null
            ? null
            : _evalStringSilent(msgNode, stringParams);
        return ModifierExpr(base, GrammarModifier.flatten, message: msg);
      case 'token':
        return ModifierExpr(base, GrammarModifier.token);
      case 'end':
        final msgNode = namedArg('message')?.value;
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
        if (base is StringLiteralExpr &&
            base.value.length == 1 &&
            !base.ignoreCase) {
          return CharClassExpr('^${escapeCharClassString(base.value)}');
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
        final joinerNode = namedArg('failureJoiner')?.value;
        final joiner = joinerNode != null
            ? parseFailureJoiner(joinerNode)
            : (base is ChoiceExpr
                  ? base.failureJoiner
                  : ChoiceFailureJoiner.selectLast);
        return ChoiceExpr([
          if (base is ChoiceExpr) ...base.children else base,
          next,
        ], failureJoiner: joiner);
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
          printDartExpression(predNode),
          message: msg,
        );
      case 'map':
        final fnNode = posArgs.firstOrNull?.value;
        if (fnNode == null) return base;
        return ActionExpr(base, ActionKind.map, printDartExpression(fnNode));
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
          printed,
          arity: inferredFromLambda ? null : expectedArity,
        );
      case 'cast':
        final castType = typeArguments.isNotEmpty
            ? printDartType(typeArguments.first)
            : 'Object?';
        return ActionExpr(base, ActionKind.cast, castType);
      case 'castList':
        final elemType = typeArguments.isNotEmpty
            ? printDartType(typeArguments.first)
            : 'Object?';
        return ActionExpr(base, ActionKind.castList, elemType);
      case 'constant':
        final valNode = posArgs.firstOrNull?.value;
        if (valNode == null) return base;
        return ActionExpr(
          base,
          ActionKind.constant,
          printDartExpression(valNode),
        );
      case 'callCC':
        final handlerNode = posArgs.firstOrNull?.value;
        if (handlerNode == null) return base;
        return ActionExpr(
          base,
          ActionKind.callCC,
          printDartExpression(handlerNode),
        );
      default:
        diagnostics.add(
          GrammarDiagnostic(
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
    Map<String, ExprBuilderState> builders,
    Map<ExprBuilderState, String> builderVarNames,
    Map<ExprBuilderState, String>? emittedBuilderTopNames,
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
            builderVarNames: builderVarNames,
            emittedBuilderTopNames: emittedBuilderTopNames,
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
                builderVarNames: builderVarNames,
                emittedBuilderTopNames: emittedBuilderTopNames,
                extraRules: extraRules,
                inlineDepth: inlineDepth,
              ),
            );
          }
          continue;
        }
        diagnostics.add(
          GrammarDiagnostic(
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
              builderVarNames: builderVarNames,
              emittedBuilderTopNames: emittedBuilderTopNames,
              extraRules: extraRules,
              inlineDepth: inlineDepth,
            ),
          );
        }
      } else {
        diagnostics.add(
          GrammarDiagnostic(
            DiagnosticSeverity.warning,
            'Unsupported collection element "$element".',
            ruleName: ruleName,
          ),
        );
      }
    }
    return result;
  }
}
