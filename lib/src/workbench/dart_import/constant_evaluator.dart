part of 'expr_importer.dart';

extension _DartExprImporterConsts on DartExprImporter {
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
    // Evaluate `parser.accept(string)` or `RegExp(...).hasMatch(string)`
    // using the actual declared parser or RegExp expression.
    if (cond is InvocationExpressionNode &&
        cond.target is PropertyAccessNode &&
        cond.arguments.length == 1) {
      final prop = cond.target as PropertyAccessNode;
      final argVal = _evalStringSilent(
        cond.arguments.first.value,
        stringParams,
      );
      if (argVal != null) {
        if (prop.propertyName == 'accept') {
          final parser = _evalPredicateParser(prop.target);
          if (parser != null) {
            return parser.accept(argVal);
          }
        } else if (prop.propertyName == 'hasMatch') {
          final regExp = _evalRegExp(prop.target);
          if (regExp != null) {
            return regExp.hasMatch(argVal);
          }
        }
      }
    }
    return null;
  }

  Parser<Object?>? _evalPredicateParser(ExpressionNode target) {
    if (target is IdentifierNode) {
      final name = target.name;
      if (_compiledPredicateCache.containsKey(name)) {
        return _compiledPredicateCache[name];
      }
      final init = fieldInitializers[name];
      if (init == null) {
        _compiledPredicateCache[name] = null;
        return null;
      }
      final compiled = _compileExpressionToParser(init);
      _compiledPredicateCache[name] = compiled;
      return compiled;
    }
    return _compileExpressionToParser(target);
  }

  Parser<Object?>? _compileExpressionToParser(ExpressionNode exprNode) {
    final scratch = DartExprImporter(
      stringConsts: stringConsts,
      intConsts: intConsts,
      boolConsts: boolConsts,
      stringListConsts: stringListConsts,
      fieldInitializers: fieldInitializers,
      petitparserPrefixes: petitparserPrefixes,
      ruleFunctions: const {},
      knownRuleNames: const {},
      memberDocs: const {},
      diagnostics: <GrammarDiagnostic>[],
    );
    final grammarExpr = scratch.convertExpr(exprNode, ruleName: '_predicate');
    if (scratch.diagnostics.isNotEmpty) return null;
    final compiled = compileGrammar(
      GrammarModel(
        name: '_predicate',
        rules: [GrammarRule(name: 'start', expression: grammarExpr)],
      ),
    );
    return compiled.isSafeToRun ? compiled.parser : null;
  }

  RegExp? _evalRegExp(ExpressionNode target) {
    if (target is IdentifierNode) {
      final name = target.name;
      if (_compiledRegExpCache.containsKey(name)) {
        return _compiledRegExpCache[name];
      }
      final init = fieldInitializers[name];
      final regExp = init == null ? null : _evalRegExp(init);
      _compiledRegExpCache[name] = regExp;
      return regExp;
    }
    if (target is InvocationExpressionNode &&
        target.target is IdentifierNode &&
        (target.target as IdentifierNode).name == 'RegExp' &&
        target.arguments.isNotEmpty) {
      final pat = _evalStringSilent(target.arguments.first.value, const {});
      if (pat == null) return null;
      bool namedBool(String key, bool fallback) {
        for (final arg in target.arguments) {
          if (arg.name == key && arg.value is BooleanLiteralNode) {
            return (arg.value as BooleanLiteralNode).value;
          }
        }
        return fallback;
      }

      try {
        return RegExp(
          pat,
          caseSensitive: namedBool('caseSensitive', true),
          multiLine: namedBool('multiLine', false),
          dotAll: namedBool('dotAll', false),
          unicode: namedBool('unicode', false),
        );
      } on FormatException {
        return null;
      }
    }
    return null;
  }

  bool _namedBool(List<ArgumentNode> arguments, String key) {
    for (final arg in arguments) {
      if (arg.name == key && arg.value is BooleanLiteralNode) {
        return (arg.value as BooleanLiteralNode).value;
      }
    }
    return false;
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
          _applySortSection(copy, section.arguments);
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
          out.add(decodeDartString(elem.expression as StringLiteralNode));
        } else {
          return null;
        }
      }
      return out;
    }
    return null;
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
        return decodeDartString(node);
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
      GrammarDiagnostic(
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
      GrammarDiagnostic(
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
