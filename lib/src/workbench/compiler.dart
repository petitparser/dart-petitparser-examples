import 'package:collection/collection.dart';
import 'package:meta/meta.dart';
import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';

import 'diagnostics.dart';
import 'model.dart';

part 'playground.dart';

const _pickListEq = ListEquality<int>();

/// Transparent [DelegateParser] that carries a host-language [ActionExpr]
/// through compilation, `optimize()` (untouched by `RemoveDelegate`), and
/// decompilation without altering live Playground parsing.
@internal
final class ActionMarkerParser extends DelegateParser<Object?, Object?> {
  /// Creates an [ActionMarkerParser].
  new(super.delegate, this.kind, this.code, {this.arity, this.message});

  /// Action kind.
  final ActionKind kind;

  /// Target-language code or type expression.
  final String code;

  /// Optional explicit arity for `.map`.
  final int? arity;

  /// Optional failure message for `.where`.
  final String? message;

  @override
  Result<Object?> parseOn(Context context) => delegate.parseOn(context);

  @override
  int fastParseOn(String buffer, int position) =>
      delegate.fastParseOn(buffer, position);

  @override
  ActionMarkerParser copy() =>
      ActionMarkerParser(delegate, kind, code, arity: arity, message: message);

  @override
  bool hasEqualProperties(ActionMarkerParser other) =>
      super.hasEqualProperties(other) &&
      kind == other.kind &&
      code == other.code &&
      arity == other.arity &&
      message == other.message;

  @override
  String toString() => '${super.toString()}[.${kind.name}]';
}

/// Transparent [DelegateParser] that carries an inline [CommentExpr] through
/// compilation, optimization, and decompilation.
@internal
final class CommentMarkerParser extends DelegateParser<Object?, Object?> {
  /// Creates a [CommentMarkerParser].
  new(super.delegate, this.comment);

  /// Preserved comment text.
  final String comment;

  @override
  Result<Object?> parseOn(Context context) => delegate.parseOn(context);

  @override
  int fastParseOn(String buffer, int position) =>
      delegate.fastParseOn(buffer, position);

  @override
  CommentMarkerParser copy() => CommentMarkerParser(delegate, comment);

  @override
  bool hasEqualProperties(CommentMarkerParser other) =>
      super.hasEqualProperties(other) && comment == other.comment;

  @override
  String toString() => '${super.toString()}[/* $comment */]';
}

/// Safe live-executable [DelegateParser] implementing `.pick(index)` in the
/// Workbench Playground while preserving [index] across optimization.
@internal
final class WorkbenchPickParser extends DelegateParser<Object?, Object?> {
  /// Creates a [WorkbenchPickParser].
  new(super.delegate, this.index);

  /// Element index (supports negative indices from the end).
  final int index;

  @override
  Result<Object?> parseOn(Context context) {
    final result = delegate.parseOn(context);
    if (result is Failure) return result;
    final value = result.value;
    if (value is List) {
      final resolved = index < 0 ? value.length + index : index;
      if (resolved >= 0 && resolved < value.length) {
        return result.success(value[resolved]);
      }
      return result.failure(
        'pick index $index out of range (length ${value.length})',
      );
    }
    return result.failure('pick expects a List value');
  }

  @override
  int fastParseOn(String buffer, int position) {
    final result = parseOn(Context(buffer, position));
    return result is Failure ? -1 : result.position;
  }

  @override
  WorkbenchPickParser copy() => WorkbenchPickParser(delegate, index);

  @override
  bool hasEqualProperties(WorkbenchPickParser other) =>
      super.hasEqualProperties(other) && index == other.index;

  @override
  String toString() => '${super.toString()}[.pick($index)]';
}

/// Safe live-executable [DelegateParser] implementing `.permute(indexes)` in
/// the Workbench Playground while preserving [indexes] across optimization.
@internal
final class WorkbenchPermuteParser extends DelegateParser<Object?, Object?> {
  /// Creates a [WorkbenchPermuteParser].
  new(super.delegate, List<int> indexes)
    : indexes = List<int>.of(indexes, growable: false);

  /// Element indices (supports negative indices from the end).
  final List<int> indexes;

  @override
  Result<Object?> parseOn(Context context) {
    final result = delegate.parseOn(context);
    if (result is Failure) return result;
    final value = result.value;
    if (value is List) {
      final out = <Object?>[];
      for (final idx in indexes) {
        final resolved = idx < 0 ? value.length + idx : idx;
        if (resolved < 0 || resolved >= value.length) {
          return result.failure(
            'permute index $idx out of range (length ${value.length})',
          );
        }
        out.add(value[resolved]);
      }
      return result.success(out);
    }
    return result.failure('permute expects a List value');
  }

  @override
  int fastParseOn(String buffer, int position) {
    final result = parseOn(Context(buffer, position));
    return result is Failure ? -1 : result.position;
  }

  @override
  WorkbenchPermuteParser copy() => WorkbenchPermuteParser(delegate, indexes);

  @override
  bool hasEqualProperties(WorkbenchPermuteParser other) =>
      super.hasEqualProperties(other) &&
      _pickListEq.equals(indexes, other.indexes);

  @override
  String toString() => '${super.toString()}[.permute(${indexes.join(', ')})]';
}

/// Transparent [DelegateParser] that carries an [OptionalExpr.defaultValue]
/// through compilation, optimization, and decompilation without altering live
/// Playground parsing.
@internal
final class WorkbenchOptionalDefaultParser
    extends DelegateParser<Object?, Object?> {
  /// Creates a [WorkbenchOptionalDefaultParser].
  new(super.delegate, this.defaultValue);

  /// Host-language default value expression.
  final String defaultValue;

  @override
  Result<Object?> parseOn(Context context) => delegate.parseOn(context);

  @override
  int fastParseOn(String buffer, int position) =>
      delegate.fastParseOn(buffer, position);

  @override
  WorkbenchOptionalDefaultParser copy() =>
      WorkbenchOptionalDefaultParser(delegate, defaultValue);

  @override
  bool hasEqualProperties(WorkbenchOptionalDefaultParser other) =>
      super.hasEqualProperties(other) && defaultValue == other.defaultValue;

  @override
  String toString() => '${super.toString()}[.optionalWith($defaultValue)]';
}

/// Compiled, statically analyzed representation of a [GrammarModel].
final class CompiledGrammar {
  /// Creates a [CompiledGrammar].
  new({
    required this.model,
    required this.startRule,
    required this.parser,
    required this.rules,
    required this.analyzer,
    required this.lintIssues,
    required this.diagnostics,
  });

  /// Source grammar model.
  final GrammarModel model;

  /// Name of the effective start rule.
  final String startRule;

  /// Root compiled parser.
  final Parser<Object?> parser;

  /// Map of declared non-parameterized rule names to their labeled parsers.
  final Map<String, LabeledParser<Object?>> rules;

  /// Static grammar analyzer built over [parser].
  final Analyzer analyzer;

  /// Error and warning lint issues computed eagerly during compilation.
  ///
  /// For [LinterType.info] hints (which include expensive `Duplicate parser`
  /// analysis), use [infoLintIssues] or [allLintIssues].
  final List<LinterIssue> lintIssues;

  /// Combined import and compilation diagnostics.
  final List<GrammarDiagnostic> diagnostics;

  List<LinterIssue>? _infoLintIssuesCache;
  List<LinterIssue>? _allLintIssuesCache;
  final Map<String, RuleAnalysis?> _ruleAnalysisCache = {};
  Map<Parser, String>? _ownerByParserCache;
  Map<String, ({int errors, int warnings})>? _ruleLintCountsCache;
  Map<String, int>? _ruleLintCountsAllCache;
  final Map<String, bool> _ruleNullableCache = {};
  final Map<(String?, bool), _InstrumentedTarget> _playgroundCache = {};
  final Expando<Map<bool, _InstrumentedTarget>> _customPlaygroundCache =
      Expando<Map<bool, _InstrumentedTarget>>();

  /// Lazily computed [LinterType.info] hints across the root parser graph.
  List<LinterIssue> get infoLintIssues =>
      _infoLintIssuesCache ??= _runInfoLinter(analyzer);

  /// All lint issues across [LinterType.error], [LinterType.warning], and
  /// [LinterType.info] (computes [infoLintIssues] on first access).
  List<LinterIssue> get allLintIssues => _allLintIssuesCache ??=
      List<LinterIssue>.unmodifiable([...lintIssues, ...infoLintIssues]);

  /// Whether [infoLintIssues] has already been computed.
  bool get hasComputedInfoLints => _infoLintIssuesCache != null;

  /// Whether executing [parser] is free of fatal lint errors.
  bool get isSafeToRun =>
      !lintIssues.any((issue) => issue.type == LinterType.error);

  /// Returns any already-computed [RuleAnalysis] for [ruleName] without
  /// triggering FIRST/FOLLOW computation.
  RuleAnalysis? cachedRuleAnalysis(String ruleName) =>
      _ruleAnalysisCache[ruleName];

  /// Returns static analysis details for [ruleName], or `null` if unavailable.
  ///
  /// Results are memoized per [CompiledGrammar] instance so repeated lookups
  /// during interactive editing remain fast on large grammars.
  RuleAnalysis? analyzeRule(String ruleName) {
    if (_ruleAnalysisCache.containsKey(ruleName)) {
      return _ruleAnalysisCache[ruleName];
    }
    final target = rules[ruleName];
    if (target == null) return _ruleAnalysisCache[ruleName] = null;
    final inRootGraph = analyzer.parsers.contains(target);
    final ruleAnalyzer = inRootGraph ? analyzer : Analyzer(target);
    final ruleIssues = inRootGraph ? lintIssues : _runLinter(ruleAnalyzer);
    final nullable = ruleAnalyzer.isNullable(target);
    final firstEntries = _collectTerminalSetEntries(
      ruleAnalyzer.firstSet(target),
      owningRuleOf,
    );
    final followEntries = _collectTerminalSetEntries(
      ruleAnalyzer.followSet(target),
      owningRuleOf,
    );
    final first = [for (final entry in firstEntries) entry.label];
    final follow = [for (final entry in followEntries) entry.label];
    final cycle = ruleAnalyzer
        .cycleSet(target)
        .map((p) => p is LabeledParser ? p.label : describeParser(p))
        .toList();
    final scopedIssues = <LinterIssue>[];
    final reachable = ruleAnalyzer.allChildren(target);
    for (final issue in ruleIssues) {
      if (issue.parser == target || reachable.contains(issue.parser)) {
        scopedIssues.add(issue);
      }
    }
    return _ruleAnalysisCache[ruleName] = RuleAnalysis(
      ruleName: ruleName,
      isNullable: nullable,
      firstSet: first,
      followSet: follow,
      firstEntries: firstEntries,
      followEntries: followEntries,
      cycleSet: cycle,
      lintIssues: scopedIssues,
    );
  }

  /// Returns whether [ruleName] is nullable, handling both reachable and
  /// standalone/unreachable rules accurately without computing FIRST/FOLLOW.
  bool isRuleNullable(String ruleName) =>
      _ruleNullableCache.putIfAbsent(ruleName, () {
        final target = rules[ruleName];
        if (target == null) return false;
        if (analyzer.parsers.contains(target)) {
          return analyzer.isNullable(target);
        }
        return Analyzer(target).isNullable(target);
      });

  /// Returns the nearest enclosing production rule name owning [target], or
  /// `null` if [target] does not belong to any declared rule.
  ///
  /// Walks each labeled production independently and stops at nested rule
  /// boundaries so issues inside a callee are attributed to that callee rather
  /// than to `start` or an arbitrary caller.
  String? owningRuleOf(Parser target) {
    var ownerByParser = _ownerByParserCache;
    if (ownerByParser == null) {
      ownerByParser = Map<Parser, String>.identity();
      for (final entry in rules.entries) {
        final ruleName = entry.key;
        final root = entry.value;
        ownerByParser[root] = ruleName;
        final visited = Set<Parser>.identity()..add(root);
        void walk(Parser node) {
          for (final child in node.children) {
            if (!visited.add(child)) continue;
            if (child is LabeledParser && rules.containsKey(child.label)) {
              // Stop at nested production rule boundaries.
              continue;
            }
            ownerByParser!.putIfAbsent(child, () => ruleName);
            walk(child);
          }
        }

        walk(root);
      }

      // Cover any nodes reachable from the root parser not yet indexed.
      final fallbackRule = startRule.isEmpty ? null : startRule;
      if (fallbackRule != null) {
        final visited = Set<Parser>.identity();
        void walkFallback(Parser node, String? currentRule) {
          if (!visited.add(node)) return;
          final rule = node is LabeledParser && rules.containsKey(node.label)
              ? node.label
              : currentRule;
          if (rule != null) {
            ownerByParser!.putIfAbsent(node, () => rule);
          }
          for (final child in node.children) {
            walkFallback(child, rule);
          }
        }

        walkFallback(parser, fallbackRule);
      }
      _ownerByParserCache = ownerByParser;
    }
    return ownerByParser[target];
  }

  /// Returns cached `(errors, warnings)` counts directly owned by [ruleName].
  ({int errors, int warnings}) ruleLintCounts(String ruleName) {
    var counts = _ruleLintCountsCache;
    if (counts == null) {
      final errors = <String, int>{};
      final warnings = <String, int>{};
      for (final issue in lintIssues) {
        if (issue.type == LinterType.info) continue;
        final owner = owningRuleOf(issue.parser);
        if (owner == null) continue;
        if (issue.type == LinterType.error) {
          errors[owner] = (errors[owner] ?? 0) + 1;
        } else {
          warnings[owner] = (warnings[owner] ?? 0) + 1;
        }
      }
      counts = <String, ({int errors, int warnings})>{
        for (final key in {...errors.keys, ...warnings.keys})
          key: (errors: errors[key] ?? 0, warnings: warnings[key] ?? 0),
      };
      _ruleLintCountsCache = counts;
    }
    return counts[ruleName] ?? (errors: 0, warnings: 0);
  }

  /// Returns the number of root-graph lint issues directly owned by [ruleName].
  ///
  /// By default (`includeInfo: false`), counts only [LinterType.error] and
  /// [LinterType.warning] issues; pass `includeInfo: true` to include
  /// [LinterType.info] hints as well (computing [infoLintIssues] lazily).
  int ruleLintCount(String ruleName, {bool includeInfo = false}) {
    if (includeInfo) {
      var counts = _ruleLintCountsAllCache;
      if (counts == null) {
        counts = <String, int>{};
        for (final issue in allLintIssues) {
          final owner = owningRuleOf(issue.parser);
          if (owner != null) {
            counts[owner] = (counts[owner] ?? 0) + 1;
          }
        }
        _ruleLintCountsAllCache = counts;
      }
      return counts[ruleName] ?? 0;
    }
    final pair = ruleLintCounts(ruleName);
    return pair.errors + pair.warnings;
  }

  _InstrumentedTarget _getOrBuildInstrumented(
    String? ruleName,
    bool labeledOnly,
  ) => _playgroundCache.putIfAbsent((ruleName, labeledOnly), () {
    final target = ruleName == null ? parser : (rules[ruleName] ?? parser);
    final ruleNames = rules.keys.toSet();
    final holder = _InstrumentedTarget(target);
    holder.instrumented = _buildFusedInstrumentedParser(
      target,
      holder: holder,
      ruleNames: ruleNames,
      labeledOnly: labeledOnly,
    );
    return holder;
  });

  _InstrumentedTarget _getOrBuildCustomInstrumented(
    Parser<Object?> customParser,
    bool labeledOnly,
  ) {
    final byLabeled = _customPlaygroundCache[customParser] ??=
        <bool, _InstrumentedTarget>{};
    return byLabeled.putIfAbsent(labeledOnly, () {
      final ruleNames = rules.keys.toSet();
      final holder = _InstrumentedTarget(customParser);
      holder.instrumented = _buildFusedInstrumentedParser(
        customParser,
        holder: holder,
        ruleNames: ruleNames,
        labeledOnly: labeledOnly,
      );
      return holder;
    });
  }
}

final List<LinterRule> _eagerLinterRules = List<LinterRule>.unmodifiable(
  allLinterRules.where((r) => r.type != LinterType.info),
);

final List<LinterRule> _infoLinterRules = List<LinterRule>.unmodifiable(
  allLinterRules.where((r) => r.type == LinterType.info),
);

/// Runs linter rules directly over an existing [Analyzer] without building a
/// duplicate [Analyzer]. By default excludes expensive [LinterType.info] rules.
List<LinterIssue> _runLinter(Analyzer analyzer, {bool includeInfo = false}) {
  final issues = <LinterIssue>[];
  final rules = includeInfo ? allLinterRules : _eagerLinterRules;
  for (final node in analyzer.parsers) {
    for (final rule in rules) {
      rule.run(analyzer, node, issues.add);
    }
  }
  return issues;
}

List<LinterIssue> _runInfoLinter(Analyzer analyzer) {
  final issues = <LinterIssue>[];
  for (final node in analyzer.parsers) {
    for (final rule in _infoLinterRules) {
      rule.run(analyzer, node, issues.add);
    }
  }
  return issues;
}

/// A terminal entry in a production's FIRST or FOLLOW set linked back to its
/// owning production rule(s).
@immutable
final class TerminalSetEntry {
  /// Creates a [TerminalSetEntry].
  const new({required this.label, this.rules = const []});

  /// Formatted terminal description (e.g. `'+'`, `digit`, `eof`).
  final String label;

  /// Owning production rule names in encounter order.
  final List<String> rules;
}

/// Static FIRST/FOLLOW/cycle analysis summary for a single production rule.
@immutable
final class RuleAnalysis {
  /// Creates a [RuleAnalysis].
  const new({
    required this.ruleName,
    required this.isNullable,
    required this.firstSet,
    required this.followSet,
    this.firstEntries = const [],
    this.followEntries = const [],
    required this.cycleSet,
    required this.lintIssues,
  });

  /// Production name.
  final String ruleName;

  /// Whether the rule can succeed without consuming input.
  final bool isNullable;

  /// Formatted terminal labels in the FIRST set (excluding `ε`).
  final List<String> firstSet;

  /// Formatted terminal labels in the FOLLOW set (excluding `ε`).
  final List<String> followSet;

  /// Terminal entries in the FIRST set with owning production rule names.
  final List<TerminalSetEntry> firstEntries;

  /// Terminal entries in the FOLLOW set with owning production rule names.
  final List<TerminalSetEntry> followEntries;

  /// Labels/descriptions of parsers in the left-recursion cycle set.
  final List<String> cycleSet;

  /// Lint issues attributable to this rule or its reachable children.
  final List<LinterIssue> lintIssues;
}

const _maxMacroDepth = 32;

/// Compiles [model] into a live, labeled, linted [CompiledGrammar].
CompiledGrammar compileGrammar(GrammarModel model, {String? startRule}) {
  final diagnostics = <GrammarDiagnostic>[...model.diagnostics];
  final effectiveStart = startRule ?? model.effectiveStartRule;
  if (effectiveStart == null || model.rules.isEmpty) {
    final emptyParser = failure<Object?>(message: 'empty grammar');
    final analyzer = Analyzer(emptyParser);
    return CompiledGrammar(
      model: model,
      startRule: effectiveStart ?? '',
      parser: emptyParser,
      rules: const {},
      analyzer: analyzer,
      lintIssues: _runLinter(analyzer),
      diagnostics: [
        ...diagnostics,
        const GrammarDiagnostic(
          DiagnosticSeverity.error,
          'Grammar defines no rules.',
        ),
      ],
    );
  }

  final ruleMap = <String, GrammarRule>{};
  for (final rule in model.rules) {
    if (ruleMap.containsKey(rule.name)) {
      diagnostics.add(
        GrammarDiagnostic(
          DiagnosticSeverity.warning,
          'Duplicate rule definition "${rule.name}"; using the first.',
          ruleName: rule.name,
        ),
      );
      continue;
    }
    ruleMap[rule.name] = rule;
  }

  final placeholders = <String, SettableParser<Object?>>{
    for (final entry in ruleMap.entries)
      if (entry.value.parameters.isEmpty) entry.key: undefined<Object?>(),
  };

  final compiler = _ExprCompiler(
    ruleMap: ruleMap,
    placeholders: placeholders,
    diagnostics: diagnostics,
  );

  final ruleWrappers = <String, LabeledParser<Object?>>{};
  for (final entry in placeholders.entries) {
    final rule = ruleMap[entry.key];
    if (rule == null) continue;
    final body = compiler.compile(
      rule.expression,
      currentRule: rule.name,
      env: const {},
      depth: 0,
    );
    final wrapped = body.labeled(rule.name);
    ruleWrappers[entry.key] = wrapped;
    entry.value.set(wrapped);
  }

  final rootPlaceholder = placeholders[effectiveStart];
  final rawRoot =
      rootPlaceholder ??
      failure<Object?>(message: 'Undefined start rule "$effectiveStart"');
  final resolved = resolve<Object?>(rawRoot);

  // Track already-resolved parser nodes so reachable rules don't trigger O(R×N)
  // redundant full-graph `resolve()` traversals.
  final resolvedSet = Set<Parser>.identity()..addAll(allParser(resolved));

  // Use the exact wrapper created per rule so user `.label('x')` inside
  // another rule can never hijack `labeledRules['x']`.
  final labeledRules = <String, LabeledParser<Object?>>{};
  for (final entry in ruleWrappers.entries) {
    final wrapper = entry.value;
    if (resolvedSet.contains(wrapper)) {
      labeledRules[entry.key] = wrapper;
    } else {
      final resolvedWrapper = resolve<Object?>(wrapper);
      resolvedSet.addAll(allParser(resolvedWrapper));
      labeledRules[entry.key] = resolvedWrapper is LabeledParser<Object?>
          ? resolvedWrapper
          : wrapper;
    }
  }

  final analyzer = Analyzer(resolved);
  final issues = _runLinter(analyzer);
  return CompiledGrammar(
    model: model,
    startRule: effectiveStart,
    parser: resolved,
    rules: labeledRules,
    analyzer: analyzer,
    lintIssues: issues,
    diagnostics: diagnostics,
  );
}

final class _ExprCompiler {
  new({
    required this.ruleMap,
    required this.placeholders,
    required this.diagnostics,
  });

  final Map<String, GrammarRule> ruleMap;
  final Map<String, SettableParser<Object?>> placeholders;
  final List<GrammarDiagnostic> diagnostics;
  final Set<String> _reportedUndefined = {};

  static bool _isSeparatedExpr(GrammarExpr expr) => switch (expr) {
    SeparatedExpr() => true,
    ModifierExpr(:final child, :final kind)
        when kind == GrammarModifier.trim ||
            kind == GrammarModifier.end ||
            kind == GrammarModifier.skip ||
            kind == GrammarModifier.label =>
      _isSeparatedExpr(child),
    CommentExpr(:final child) => _isSeparatedExpr(child),
    _ => false,
  };

  Parser<Object?> compile(
    GrammarExpr expr, {
    required String currentRule,
    required Map<String, Parser<Object?>> env,
    required int depth,
  }) {
    if (depth > _maxMacroDepth) {
      diagnostics.add(
        GrammarDiagnostic(
          DiagnosticSeverity.error,
          'Maximum parameterized rule expansion depth exceeded.',
          ruleName: currentRule,
        ),
      );
      return failure<Object?>(message: 'macro expansion limit exceeded');
    }

    switch (expr) {
      case RefExpr(:final name, :final arguments):
        if (arguments.isEmpty) {
          final bound = env[name];
          if (bound != null) return bound;
          final target = placeholders[name];
          if (target != null) return target;
        }
        final rule = ruleMap[name];
        if (rule == null) {
          if (_reportedUndefined.add('$currentRule:$name')) {
            diagnostics.add(
              GrammarDiagnostic(
                DiagnosticSeverity.error,
                'Undefined rule "$name".',
                ruleName: currentRule,
              ),
            );
          }
          return failure<Object?>(message: 'Undefined rule "$name"');
        }
        if (rule.parameters.isEmpty) {
          return placeholders[name] ??
              failure<Object?>(message: 'Undefined rule "$name"');
        }
        if (arguments.length != rule.parameters.length) {
          diagnostics.add(
            GrammarDiagnostic(
              DiagnosticSeverity.error,
              'Rule "$name" expects ${rule.parameters.length} argument(s), '
              'got ${arguments.length}.',
              ruleName: currentRule,
            ),
          );
          return failure<Object?>(message: 'Argument count mismatch for $name');
        }
        final nextEnv = <String, Parser<Object?>>{};
        for (var i = 0; i < rule.parameters.length; i++) {
          nextEnv[rule.parameters[i].name] = compile(
            arguments[i],
            currentRule: currentRule,
            env: env,
            depth: depth + 1,
          );
        }
        return compile(
          rule.expression,
          currentRule: rule.name,
          env: nextEnv,
          depth: depth + 1,
        );

      case StringLiteralExpr(:final value, :final ignoreCase):
        if (value.isEmpty) return epsilonWith<String>('');
        if (value.length == 1) {
          return char(value, ignoreCase: ignoreCase);
        }
        return string(value, ignoreCase: ignoreCase);

      case CharClassExpr(:final pattern):
        try {
          return patternParser(pattern);
        } on FormatException catch (error) {
          diagnostics.add(
            GrammarDiagnostic(
              DiagnosticSeverity.error,
              'Invalid character class [$pattern]: ${error.message}',
              ruleName: currentRule,
            ),
          );
          return failure<Object?>(
            message: 'invalid character class [$pattern]',
          );
        }

      case BuiltinCharExpr(:final kind):
        return switch (kind) {
          BuiltinChar.any => any(),
          BuiltinChar.digit => digit(),
          BuiltinChar.letter => letter(),
          BuiltinChar.word => word(),
          BuiltinChar.whitespace => whitespace(),
          BuiltinChar.uppercase => uppercase(),
          BuiltinChar.lowercase => lowercase(),
          BuiltinChar.newline => newline(),
          BuiltinChar.eof => endOfInput(),
          BuiltinChar.epsilon => epsilon(),
          BuiltinChar.position => position(),
        };

      case FailureExpr(:final message):
        return failure<Object?>(message: message);

      case SequenceExpr(:final children):
        if (children.isEmpty) return epsilon();
        if (children.length == 1) {
          return compile(
            children.first,
            currentRule: currentRule,
            env: env,
            depth: depth + 1,
          );
        }
        return [
          for (final child in children)
            compile(
              child,
              currentRule: currentRule,
              env: env,
              depth: depth + 1,
            ),
        ].toSequenceParser();

      case ChoiceExpr(:final children, :final failureJoiner):
        if (children.isEmpty) return failure<Object?>(message: 'empty choice');
        if (children.length == 1) {
          return compile(
            children.first,
            currentRule: currentRule,
            env: env,
            depth: depth + 1,
          );
        }
        final compiled = [
          for (final child in children)
            compile(
              child,
              currentRule: currentRule,
              env: env,
              depth: depth + 1,
            ),
        ];
        final joiner = switch (failureJoiner) {
          ChoiceFailureJoiner.selectLast => selectLast,
          ChoiceFailureJoiner.selectFirst => selectFirst,
          ChoiceFailureJoiner.selectFarthest => selectFarthest,
          ChoiceFailureJoiner.selectFarthestJoined => selectFarthestJoined,
        };
        if (compiled.every((p) => p is Parser<String>)) {
          return compiled.cast<Parser<String>>().toChoiceParser(
            failureJoiner: joiner,
          );
        }
        return compiled.toChoiceParser(failureJoiner: joiner);

      case RepeatExpr(
        :final child,
        :final min,
        :final max,
        :final mode,
        :final limit,
        :final asString,
        :final message,
      ):
        if (max != null && min > max) {
          diagnostics.add(
            GrammarDiagnostic(
              DiagnosticSeverity.error,
              'Invalid repeat bounds {$min,$max} (min > max).',
              ruleName: currentRule,
            ),
          );
          return failure<Object?>(message: 'invalid repeat bounds {$min,$max}');
        }
        final inner = compile(
          child,
          currentRule: currentRule,
          env: env,
          depth: depth + 1,
        );
        final effectiveMax = max ?? unbounded;
        if (asString) {
          if (inner is Parser<String>) {
            return inner.repeatString(min, effectiveMax, message: message);
          }
          return inner.repeat(min, effectiveMax).flatten(message: message);
        }
        if (mode == RepeatMode.possessive) {
          // Preserve `<String>` so PetitParser's `CharacterRepeater` optimizer
          // fires on `FlattenParser(PossessiveRepeatingParser<String>(...))`.
          if (inner is Parser<String>) {
            return inner.repeat(min, effectiveMax);
          }
          return inner.repeat(min, effectiveMax);
        }
        final limitParser = limit == null
            ? endOfInput()
            : compile(
                limit,
                currentRule: currentRule,
                env: env,
                depth: depth + 1,
              );
        if (inner is Parser<String>) {
          return mode == RepeatMode.greedy
              ? inner.repeatGreedy(limitParser, min, effectiveMax)
              : inner.repeatLazy(limitParser, min, effectiveMax);
        }
        return mode == RepeatMode.greedy
            ? inner.repeatGreedy(limitParser, min, effectiveMax)
            : inner.repeatLazy(limitParser, min, effectiveMax);

      case SeparatedExpr(
        :final element,
        :final separator,
        :final min,
        :final max,
        :final optionalSeparatorAtEnd,
      ):
        if (max != null && min > max) {
          diagnostics.add(
            GrammarDiagnostic(
              DiagnosticSeverity.error,
              'Invalid separated repeat bounds {$min,$max} (min > max).',
              ruleName: currentRule,
            ),
          );
          return failure<Object?>(
            message: 'invalid separated repeat bounds {$min,$max}',
          );
        }
        final elemParser = compile(
          element,
          currentRule: currentRule,
          env: env,
          depth: depth + 1,
        );
        final sepParser = compile(
          separator,
          currentRule: currentRule,
          env: env,
          depth: depth + 1,
        );
        if (optionalSeparatorAtEnd && min == 0) {
          if (max == 0) return epsilon();
          final nonEmpty = elemParser.repeatSeparated(
            sepParser,
            1,
            max ?? unbounded,
          );
          return nonEmpty.skip(after: sepParser.optional()).optional();
        }
        final repeated = elemParser.repeatSeparated(
          sepParser,
          min,
          max ?? unbounded,
        );
        return optionalSeparatorAtEnd
            ? repeated.skip(after: sepParser.optional())
            : repeated;

      case OptionalExpr(:final child, :final defaultValue):
        final opt = compile(
          child,
          currentRule: currentRule,
          env: env,
          depth: depth + 1,
        ).optional();
        return defaultValue != null && defaultValue.trim().isNotEmpty
            ? WorkbenchOptionalDefaultParser(opt, defaultValue)
            : opt;

      case LookaheadExpr(:final child, :final positive):
        final inner = compile(
          child,
          currentRule: currentRule,
          env: env,
          depth: depth + 1,
        );
        return positive ? inner.and() : inner.not();

      case ModifierExpr(
        :final child,
        :final kind,
        :final before,
        :final after,
        :final label,
        :final message,
      ):
        final inner = compile(
          child,
          currentRule: currentRule,
          env: env,
          depth: depth + 1,
        );
        return switch (kind) {
          GrammarModifier.trim => inner.trim(
            before == null
                ? null
                : compile(
                    before,
                    currentRule: currentRule,
                    env: env,
                    depth: depth + 1,
                  ),
            after == null
                ? null
                : compile(
                    after,
                    currentRule: currentRule,
                    env: env,
                    depth: depth + 1,
                  ),
          ),
          GrammarModifier.flatten => inner.flatten(message: message),
          GrammarModifier.token => inner.token(),
          GrammarModifier.end =>
            message == null ? inner.end() : inner.end(message: message),
          GrammarModifier.skip => inner.skip(
            before: before == null
                ? null
                : compile(
                    before,
                    currentRule: currentRule,
                    env: env,
                    depth: depth + 1,
                  ),
            after: after == null
                ? null
                : compile(
                    after,
                    currentRule: currentRule,
                    env: env,
                    depth: depth + 1,
                  ),
          ),
          GrammarModifier.label => inner.labeled(label ?? currentRule),
        };

      case PickExpr(:final child, :final index):
        if (_isSeparatedExpr(child)) {
          diagnostics.add(
            GrammarDiagnostic(
              DiagnosticSeverity.warning,
              '.pick($index) expects a List-producing parser, not a separated list (SeparatedList).',
              ruleName: currentRule,
            ),
          );
        }
        return WorkbenchPickParser(
          compile(child, currentRule: currentRule, env: env, depth: depth + 1),
          index,
        );

      case PermuteExpr(:final child, :final indexes):
        if (_isSeparatedExpr(child)) {
          diagnostics.add(
            GrammarDiagnostic(
              DiagnosticSeverity.warning,
              '.permute(...) expects a List-producing parser, not a separated list (SeparatedList).',
              ruleName: currentRule,
            ),
          );
        }
        return WorkbenchPermuteParser(
          compile(child, currentRule: currentRule, env: env, depth: depth + 1),
          indexes,
        );

      case CommentExpr(:final child, :final comment):
        return CommentMarkerParser(
          compile(child, currentRule: currentRule, env: env, depth: depth + 1),
          comment,
        );

      case ActionExpr(
        :final child,
        :final kind,
        :final code,
        :final arity,
        :final message,
      ):
        return ActionMarkerParser(
          compile(child, currentRule: currentRule, env: env, depth: depth + 1),
          kind,
          code,
          arity: arity,
          message: message,
        );
    }
  }
}

/// Normalizes a PEG character-class body [classBody] (which may contain
/// backslash escapes such as `\n`, `\r`, `\t`, `\xNN`, `\uNNNN`, `\u{...}`,
/// `\-`, `\^`, `\]`, `\\`) into the raw string argument expected by
/// PetitParser's `pattern(...)`, or returns `null` if the class represents a
/// single literal `'^'` character (which must be matched with `char('^')`
/// because `pattern` interprets a leading `'^'` as negation).
///
/// Throws a [FormatException] if [classBody] is empty, an empty negation
/// (`[^]`), or contains an inverted character range (`start > end`).
String? normalizeCharClassPattern(String classBody) {
  if (classBody.isEmpty) {
    throw const FormatException('Empty character class');
  }
  var index = 0;
  final isNegated = classBody.startsWith('^');
  if (isNegated) {
    index = 1;
    if (index >= classBody.length) {
      throw const FormatException('Empty negated character class');
    }
  }

  int readUnit() {
    final ch = classBody.codeUnitAt(index++);
    if (ch == 0x5C && index < classBody.length) {
      final esc = classBody.codeUnitAt(index++);
      if (esc == 0x75 &&
          index < classBody.length &&
          classBody.codeUnitAt(index) == 0x7B /* { */ ) {
        final close = classBody.indexOf('}', index + 1);
        if (close > index + 1) {
          final hex = classBody.substring(index + 1, close);
          index = close + 1;
          final codePoint = int.parse(hex, radix: 16);
          if (codePoint > 0xFFFF) {
            throw FormatException(
              'Code point U+${codePoint.toRadixString(16).toUpperCase()} '
              'exceeds BMP (0xFFFF) in character class',
            );
          }
          return codePoint;
        }
      }
      return switch (esc) {
        0x6E => 0x0A, // \n
        0x72 => 0x0D, // \r
        0x74 => 0x09, // \t
        0x66 => 0x0C, // \f
        0x62 => 0x08, // \b
        0x76 => 0x0B, // \v
        0x30 => 0x00, // \0
        0x78 when index + 2 <= classBody.length => int.parse(
          classBody.substring(index, index += 2),
          radix: 16,
        ),
        0x75 when index + 4 <= classBody.length => int.parse(
          classBody.substring(index, index += 4),
          radix: 16,
        ),
        _ => esc,
      };
    }
    return ch;
  }

  final singles = StringBuffer();
  final ranges = <(int, int)>[];
  while (index < classBody.length) {
    final start = readUnit();
    if (index + 1 < classBody.length && classBody.codeUnitAt(index) == 0x2D) {
      index++; // skip '-'
      final stop = readUnit();
      if (start > stop) {
        throw FormatException(
          'Invalid range "${String.fromCharCode(start)}-'
          '${String.fromCharCode(stop)}" (start > end)',
        );
      }
      ranges.add((start, stop));
    } else {
      singles.writeCharCode(start);
    }
  }

  // Re-encode safely for PetitParser's pattern():
  // - literal '-' goes at the end (or start when paired only with '^'),
  // - ranges starting at '-' (0x2D) split off '-' into `hasDash` so a preceding
  //   character never forms `prev--stop` (parsed as invalid `prev..-`),
  // - literal '^' never goes at index 0 unless negating, and
  // - no backslash escapes remain.
  final normalized = StringBuffer();
  if (isNegated) normalized.write('^');
  var hasDash = false;
  var hasCaret = false;
  for (final code in singles.toString().codeUnits) {
    if (code == 0x2D) {
      hasDash = true;
    } else if (code == 0x5E && normalized.isEmpty) {
      hasCaret = true;
    } else {
      normalized.writeCharCode(code);
    }
  }
  for (final (rawStart, stop) in ranges) {
    var start = rawStart;
    if (start == 0x2D) {
      hasDash = true;
      if (stop == 0x2D) continue;
      start = 0x2E;
      if (start == stop) {
        normalized.writeCharCode(start);
        continue;
      }
    }
    if (!isNegated && normalized.isEmpty && start == 0x5E) {
      if (stop == 0x5E) {
        hasCaret = true;
      } else if (stop == 0x5F) {
        normalized.writeCharCode(0x5F);
        hasCaret = true;
      } else {
        normalized
          ..writeCharCode(0x5F)
          ..write('-')
          ..writeCharCode(stop);
        hasCaret = true;
      }
    } else {
      normalized
        ..writeCharCode(start)
        ..write('-')
        ..writeCharCode(stop);
    }
  }
  if (!isNegated && normalized.isEmpty && hasCaret) {
    if (hasDash) {
      // Leading '-' is literal in PetitParser pattern(), keeping '^' off idx 0.
      return '-^';
    }
    // Single literal '^' cannot be represented by pattern('^').
    return null;
  }
  if (hasCaret) normalized.write('^');
  if (hasDash) normalized.write('-');
  return normalized.toString();
}

/// Compiles a PEG character-class body [classBody] into a PetitParser character
/// parser.
Parser<String> patternParser(String classBody) {
  final normalized = normalizeCharClassPattern(classBody);
  if (normalized == null) return char('^');
  return pattern(normalized);
}

/// Formats a parser into a concise, readable terminal or node description
/// without falling back to `runtimeType` (safe under dart2js minification).
String describeParser(Parser parser) {
  if (parser is LabeledParser) return parser.label;
  if (parser is StringParser) {
    final lit = parser.literal
        .replaceAll('\n', r'\n')
        .replaceAll('\r', r'\r')
        .replaceAll('\t', r'\t');
    return parser is StringIgnoreCaseParser ? "'$lit'i" : "'$lit'";
  }
  if (parser is EndOfInputParser) return 'eof';
  if (parser is EpsilonParser) return 'ε';
  if (parser is NewlineParser) return 'newline';
  if (parser is PositionParser) return 'position';
  if (parser is WorkbenchOptionalDefaultParser) return '.optionalWith';
  if (parser is WorkbenchPickParser) return '.pick(${parser.index})';
  if (parser is WorkbenchPermuteParser) {
    return '.permute(${parser.indexes.join(', ')})';
  }
  if (parser is ActionMarkerParser) return '.${parser.kind.name}';
  if (parser is CommentMarkerParser) return '/* ${parser.comment} */';
  if (parser is FailureParser) return "failure('${parser.message}')";
  if (parser is SingleCharacterParser) {
    final msg = parser.message;
    if (msg.endsWith(' expected')) {
      return msg.substring(0, msg.length - ' expected'.length);
    }
    return msg;
  }
  if (parser is RepeatingCharacterParser) {
    final max = parser.max == unbounded ? '*' : '${parser.max}';
    return 'chars(${parser.min}..$max)';
  }
  if (parser is ChoiceParser) return 'choice(${parser.children.length})';
  if (parser is OptionalParser) return 'optional';
  if (parser is FlattenParser) return '.flatten';
  if (parser is TrimmingParser) return '.trim';
  if (parser is TokenParser) return '.token';
  if (parser is SkipParser) {
    return parser.before is EpsilonParser && parser.after is EndOfInputParser
        ? '.end'
        : '.skip';
  }
  if (parser is AndParser) return '&';
  if (parser is NotParser) return '!';
  if (parser is SeparatedRepeatingParser) {
    final max = parser.max == unbounded ? '*' : '${parser.max}';
    return 'separated(${parser.min}..$max)';
  }
  if (parser is LazyRepeatingParser) {
    final max = parser.max == unbounded ? '*' : '${parser.max}';
    return 'lazy(${parser.min}..$max)';
  }
  if (parser is GreedyRepeatingParser) {
    final max = parser.max == unbounded ? '*' : '${parser.max}';
    return 'greedy(${parser.min}..$max)';
  }
  if (parser is PossessiveRepeatingParser) {
    final max = parser.max == unbounded ? '*' : '${parser.max}';
    return 'repeat(${parser.min}..$max)';
  }
  if (parser is MapParser) return '.map';
  if (parser is WhereParser) return '.where';
  if (parser is CastParser) return '.cast';
  if (parser is CastListParser) return '.castList';
  if (parser is ConstantParser) return '.constant';
  if (parser is PickParser) return '.pick(${parser.index})';
  if (parser is PermuteParser) {
    return '.permute(${parser.indexes.join(', ')})';
  }
  if (parser is SettableParser) return 'ref';
  if (parser is DelegateParser) return 'delegate';
  if (parser is SequentialParser) {
    return 'sequence(${parser.children.length})';
  }
  if (parser == Analyzer.sentinel) return 'ε';
  return 'parser';
}

List<TerminalSetEntry> _collectTerminalSetEntries(
  Iterable<Parser> parsers,
  String? Function(Parser) ownerOf,
) {
  final order = <String>[];
  final rulesByLabel = <String, List<String>>{};
  for (final parser in parsers) {
    if (parser == Analyzer.sentinel) continue;
    final label = describeParser(parser);
    final rules = rulesByLabel.putIfAbsent(label, () {
      order.add(label);
      return <String>[];
    });
    final owner = ownerOf(parser);
    if (owner != null && !rules.contains(owner)) {
      rules.add(owner);
    }
  }
  return [
    for (final label in order)
      TerminalSetEntry(
        label: label,
        rules: List<String>.unmodifiable(rulesByLabel[label]!),
      ),
  ];
}
