import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

/// Severity of a diagnostic message produced during grammar import or compilation.
enum DiagnosticSeverity {
  /// Informational notice (for example, stripped semantic actions).
  info,

  /// Non-fatal issue where a placeholder or fallback was substituted.
  warning,

  /// Fatal error preventing faithful compilation of a rule or expression.
  error,
}

/// A diagnostic emitted while importing, parsing, or compiling a grammar.
@immutable
final class ImportDiagnostic {
  /// Creates an [ImportDiagnostic].
  const new(this.severity, this.message, {this.ruleName});

  /// Severity level.
  final DiagnosticSeverity severity;

  /// Human-readable description of the diagnostic.
  final String message;

  /// Optional name of the grammar rule associated with this diagnostic.
  final String? ruleName;

  /// Serializes this diagnostic to a JSON-compatible map.
  Map<String, Object?> toJson() => {
    'severity': severity.name,
    'message': message,
    if (ruleName != null) 'ruleName': ruleName,
  };

  /// Deserializes an [ImportDiagnostic] from a JSON map.
  factory fromJson(Map<String, Object?> json) => ImportDiagnostic(
    DiagnosticSeverity.values.byName(json['severity'] as String),
    json['message'] as String,
    ruleName: json['ruleName'] as String?,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ImportDiagnostic &&
          severity == other.severity &&
          message == other.message &&
          ruleName == other.ruleName;

  @override
  int get hashCode => Object.hash(severity, message, ruleName);

  @override
  String toString() => ruleName == null
      ? '[${severity.name}] $message'
      : '[${severity.name}] $ruleName: $message';
}

/// Buffer- and syntax-independent intermediate representation of a grammar.
///
/// Serves as the hub between PEG/EBNF text, Dart `GrammarDefinition` ASTs,
/// live `Parser` graphs, SVG railroad diagrams, dependency graphs, and code
/// exporters.
@immutable
final class GrammarModel {
  /// Creates a [GrammarModel].
  const new({
    this.name = 'Grammar',
    required this.rules,
    this.startRule,
    this.diagnostics = const [],
  });

  /// Logical name of the grammar (used as the exported Dart class name base).
  final String name;

  /// Ordered list of production rules in the grammar.
  final List<GrammarRule> rules;

  /// Explicit start rule name, if specified.
  final String? startRule;

  /// Diagnostics collected during import or transformation.
  final List<ImportDiagnostic> diagnostics;

  /// Returns the rule named [ruleName], or `null` if not declared.
  GrammarRule? ruleByName(String ruleName) {
    for (final rule in rules) {
      if (rule.name == ruleName) return rule;
    }
    return null;
  }

  /// Returns the effective start rule name: [startRule], `'start'` if present,
  /// or the first declared rule's name.
  String? get effectiveStartRule {
    final explicit = startRule;
    if (explicit != null && ruleByName(explicit) != null) return explicit;
    if (ruleByName('start') != null) return 'start';
    return rules.firstOrNull?.name;
  }

  /// Returns a copy of this model with updated fields.
  GrammarModel copyWith({
    String? name,
    List<GrammarRule>? rules,
    String? startRule,
    List<ImportDiagnostic>? diagnostics,
  }) => GrammarModel(
    name: name ?? this.name,
    rules: rules ?? this.rules,
    startRule: startRule ?? this.startRule,
    diagnostics: diagnostics ?? this.diagnostics,
  );

  /// Serializes this model to a JSON-compatible map.
  Map<String, Object?> toJson() => {
    'version': 1,
    'name': name,
    if (startRule != null) 'startRule': startRule,
    'rules': [for (final rule in rules) rule.toJson()],
    if (diagnostics.isNotEmpty)
      'diagnostics': [for (final d in diagnostics) d.toJson()],
  };

  /// Deserializes a [GrammarModel] from a JSON map.
  factory fromJson(Map<String, Object?> json) {
    final rawRules = json['rules'];
    if (rawRules is! List) {
      throw const FormatException('Expected "rules" array in grammar JSON.');
    }
    final rawDiags = json['diagnostics'];
    return GrammarModel(
      name: (json['name'] as String?) ?? 'Grammar',
      startRule: json['startRule'] as String?,
      rules: [
        for (final item in rawRules)
          GrammarRule.fromJson(item as Map<String, Object?>),
      ],
      diagnostics: rawDiags is List
          ? [
              for (final item in rawDiags)
                ImportDiagnostic.fromJson(item as Map<String, Object?>),
            ]
          : const [],
    );
  }

  @override
  bool operator ==(Object other) {
    const listEq = ListEquality<Object?>();
    return identical(this, other) ||
        other is GrammarModel &&
            name == other.name &&
            startRule == other.startRule &&
            listEq.equals(rules, other.rules) &&
            listEq.equals(diagnostics, other.diagnostics);
  }

  @override
  int get hashCode => Object.hash(
    name,
    startRule,
    const ListEquality<GrammarRule>().hash(rules),
    const ListEquality<ImportDiagnostic>().hash(diagnostics),
  );

  @override
  String toString() => 'GrammarModel($name, ${rules.length} rules)';
}

/// A named production rule inside a [GrammarModel].
@immutable
final class GrammarRule {
  /// Creates a [GrammarRule].
  const new({
    required this.name,
    this.parameters = const [],
    required this.expression,
    this.docComment,
  });

  /// Identifier of this production rule.
  final String name;

  /// Optional formal parameter names for parameterized productions.
  final List<String> parameters;

  /// Body expression of this rule.
  final GrammarExpr expression;

  /// Optional documentation comment associated with this rule.
  final String? docComment;

  /// Serializes this rule to a JSON-compatible map.
  Map<String, Object?> toJson() => {
    'name': name,
    if (parameters.isNotEmpty) 'parameters': parameters,
    'expression': expression.toJson(),
    if (docComment != null) 'docComment': docComment,
  };

  /// Deserializes a [GrammarRule] from a JSON map.
  factory fromJson(Map<String, Object?> json) => GrammarRule(
    name: json['name'] as String,
    parameters: json['parameters'] is List
        ? [for (final p in json['parameters'] as List) p as String]
        : const [],
    expression: GrammarExpr.fromJson(
      json['expression'] as Map<String, Object?>,
    ),
    docComment: json['docComment'] as String?,
  );

  @override
  bool operator ==(Object other) {
    const listEq = ListEquality<String>();
    return identical(this, other) ||
        other is GrammarRule &&
            name == other.name &&
            listEq.equals(parameters, other.parameters) &&
            expression == other.expression &&
            docComment == other.docComment;
  }

  @override
  int get hashCode => Object.hash(
    name,
    const ListEquality<String>().hash(parameters),
    expression,
    docComment,
  );

  @override
  String toString() => parameters.isEmpty
      ? '$name <- $expression'
      : '$name(${parameters.join(', ')}) <- $expression';
}

/// Built-in terminal and control parsers shared across PEG and Dart grammars.
enum BuiltinChar {
  /// Any single code unit (`any()`).
  any,

  /// ASCII digit `0-9` (`digit()`).
  digit,

  /// ASCII letter `A-Z` or `a-z` (`letter()`).
  letter,

  /// ASCII word character `A-Z`, `a-z`, `0-9`, or `_` (`word()`).
  word,

  /// Unicode whitespace (`whitespace()`).
  whitespace,

  /// ASCII uppercase letter `A-Z` (`uppercase()`).
  uppercase,

  /// ASCII lowercase letter `a-z` (`lowercase()`).
  lowercase,

  /// Platform-independent newline (`newline()`).
  newline,

  /// End of input (`endOfInput()`).
  eof,

  /// Empty match (`epsilon()`).
  epsilon,
}

/// Repetition strategy for [RepeatExpr].
enum RepeatMode {
  /// Greedy without backtracking (`star`, `plus`, `repeat`, `times`).
  possessive,

  /// Greedy with backtracking to match [RepeatExpr.limit].
  greedy,

  /// Lazy with backtracking to match [RepeatExpr.limit].
  lazy,
}

/// Wrapper modifier applied to a [GrammarExpr].
enum GrammarModifier {
  /// Trim surrounding whitespace or custom delimiters (`.trim()`).
  trim,

  /// Flatten matched input into a `String` (`.flatten()`).
  flatten,

  /// Wrap match in a `Token` (`.token()`).
  token,

  /// Require end of input after matching (`.end()`).
  end,

  /// Skip leading/trailing sub-parsers (`.skip(before:, after:)`).
  skip,

  /// Attach a debug label (`.labeled()`).
  label,
}

const _exprListEq = ListEquality<GrammarExpr>();

/// Base class for all grammar expression AST nodes in [GrammarModel].
@immutable
sealed class GrammarExpr {
  const new();

  /// Direct child expressions referenced by this node.
  Iterable<GrammarExpr> get childExpressions;

  /// Serializes this expression node to a JSON-compatible map.
  Map<String, Object?> toJson();

  /// Deserializes a [GrammarExpr] from a JSON map.
  factory fromJson(Map<String, Object?> json) {
    final type = json['type'];
    return switch (type) {
      'ref' => RefExpr(
        json['name'] as String,
        arguments: json['arguments'] is List
            ? [
                for (final arg in json['arguments'] as List)
                  GrammarExpr.fromJson(arg as Map<String, Object?>),
              ]
            : const [],
      ),
      'string' => StringLiteralExpr(
        json['value'] as String,
        ignoreCase: (json['ignoreCase'] as bool?) ?? false,
      ),
      'charClass' => CharClassExpr(json['pattern'] as String),
      'builtin' => BuiltinCharExpr(
        BuiltinChar.values.byName(json['kind'] as String),
      ),
      'failure' => FailureExpr(json['message'] as String),
      'sequence' => SequenceExpr([
        for (final c in json['children'] as List)
          GrammarExpr.fromJson(c as Map<String, Object?>),
      ]),
      'choice' => ChoiceExpr([
        for (final c in json['children'] as List)
          GrammarExpr.fromJson(c as Map<String, Object?>),
      ]),
      'repeat' => RepeatExpr(
        GrammarExpr.fromJson(json['child'] as Map<String, Object?>),
        json['min'] as int,
        json['max'] as int?,
        mode: json['mode'] is String
            ? RepeatMode.values.byName(json['mode'] as String)
            : RepeatMode.possessive,
        limit: json['limit'] is Map<String, Object?>
            ? GrammarExpr.fromJson(json['limit'] as Map<String, Object?>)
            : null,
      ),
      'separated' => SeparatedExpr(
        GrammarExpr.fromJson(json['element'] as Map<String, Object?>),
        GrammarExpr.fromJson(json['separator'] as Map<String, Object?>),
        min: (json['min'] as int?) ?? 0,
        max: json['max'] as int?,
        includeSeparators: (json['includeSeparators'] as bool?) ?? true,
        optionalSeparatorAtEnd:
            (json['optionalSeparatorAtEnd'] as bool?) ?? false,
      ),
      'optional' => OptionalExpr(
        GrammarExpr.fromJson(json['child'] as Map<String, Object?>),
      ),
      'lookahead' => LookaheadExpr(
        GrammarExpr.fromJson(json['child'] as Map<String, Object?>),
        positive: json['positive'] as bool,
      ),
      'modifier' => ModifierExpr(
        GrammarExpr.fromJson(json['child'] as Map<String, Object?>),
        GrammarModifier.values.byName(json['kind'] as String),
        before: json['before'] is Map<String, Object?>
            ? GrammarExpr.fromJson(json['before'] as Map<String, Object?>)
            : null,
        after: json['after'] is Map<String, Object?>
            ? GrammarExpr.fromJson(json['after'] as Map<String, Object?>)
            : null,
        label: json['label'] as String?,
        message: json['message'] as String?,
      ),
      'action' => ActionExpr(
        GrammarExpr.fromJson(json['child'] as Map<String, Object?>),
        json['summary'] as String,
        code: json['code'] as String?,
      ),
      _ => throw FormatException('Unknown grammar expression type "$type".'),
    };
  }
}

/// A reference to another rule (or formal parameter) by [name].
final class RefExpr extends GrammarExpr {
  /// Creates a [RefExpr].
  const new(this.name, {this.arguments = const []});

  /// Referenced rule or parameter name.
  final String name;

  /// Optional arguments when invoking a parameterized rule.
  final List<GrammarExpr> arguments;

  @override
  Iterable<GrammarExpr> get childExpressions => arguments;

  @override
  Map<String, Object?> toJson() => {
    'type': 'ref',
    'name': name,
    if (arguments.isNotEmpty)
      'arguments': [for (final a in arguments) a.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RefExpr &&
          name == other.name &&
          _exprListEq.equals(arguments, other.arguments);

  @override
  int get hashCode => Object.hash(name, _exprListEq.hash(arguments));

  @override
  String toString() =>
      arguments.isEmpty ? name : '$name(${arguments.join(', ')})';
}

/// A literal string (or single character) match.
final class StringLiteralExpr extends GrammarExpr {
  /// Creates a [StringLiteralExpr].
  const new(this.value, {this.ignoreCase = false});

  /// Literal text to match.
  final String value;

  /// Whether matching is ASCII case-insensitive.
  final bool ignoreCase;

  @override
  Iterable<GrammarExpr> get childExpressions => const [];

  @override
  Map<String, Object?> toJson() => {
    'type': 'string',
    'value': value,
    if (ignoreCase) 'ignoreCase': true,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StringLiteralExpr &&
          value == other.value &&
          ignoreCase == other.ignoreCase;

  @override
  int get hashCode => Object.hash(value, ignoreCase);

  @override
  String toString() => ignoreCase ? "'$value'i" : "'$value'";
}

/// A PetitParser character class pattern (without surrounding `[` and `]`).
final class CharClassExpr extends GrammarExpr {
  /// Creates a [CharClassExpr].
  const new(this.pattern);

  /// Character class body passed to `pattern(...)`.
  final String pattern;

  @override
  Iterable<GrammarExpr> get childExpressions => const [];

  @override
  Map<String, Object?> toJson() => {'type': 'charClass', 'pattern': pattern};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CharClassExpr && pattern == other.pattern;

  @override
  int get hashCode => pattern.hashCode;

  @override
  String toString() => '[$pattern]';
}

/// A built-in character, boundary, or epsilon terminal.
final class BuiltinCharExpr extends GrammarExpr {
  /// Creates a [BuiltinCharExpr].
  const new(this.kind);

  /// Built-in terminal kind.
  final BuiltinChar kind;

  @override
  Iterable<GrammarExpr> get childExpressions => const [];

  @override
  Map<String, Object?> toJson() => {'type': 'builtin', 'kind': kind.name};

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is BuiltinCharExpr && kind == other.kind;

  @override
  int get hashCode => kind.hashCode;

  @override
  String toString() => kind.name;
}

/// An explicit failure parser (`failure(message: ...)`).
final class FailureExpr extends GrammarExpr {
  /// Creates a [FailureExpr].
  const new(this.message);

  /// Failure message.
  final String message;

  @override
  Iterable<GrammarExpr> get childExpressions => const [];

  @override
  Map<String, Object?> toJson() => {'type': 'failure', 'message': message};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FailureExpr && message == other.message;

  @override
  int get hashCode => message.hashCode;

  @override
  String toString() => "failure('$message')";
}

/// A sequential composition of two or more expressions.
final class SequenceExpr extends GrammarExpr {
  /// Creates a [SequenceExpr].
  const new(this.children);

  /// Ordered sequence elements.
  final List<GrammarExpr> children;

  @override
  Iterable<GrammarExpr> get childExpressions => children;

  @override
  Map<String, Object?> toJson() => {
    'type': 'sequence',
    'children': [for (final c in children) c.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SequenceExpr && _exprListEq.equals(children, other.children);

  @override
  int get hashCode => Object.hash(SequenceExpr, _exprListEq.hash(children));

  @override
  String toString() => children.join(' ');
}

/// An ordered PEG choice (`a / b / ...`).
final class ChoiceExpr extends GrammarExpr {
  /// Creates a [ChoiceExpr].
  const new(this.children);

  /// Ordered choice alternatives.
  final List<GrammarExpr> children;

  @override
  Iterable<GrammarExpr> get childExpressions => children;

  @override
  Map<String, Object?> toJson() => {
    'type': 'choice',
    'children': [for (final c in children) c.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChoiceExpr && _exprListEq.equals(children, other.children);

  @override
  int get hashCode => Object.hash(ChoiceExpr, _exprListEq.hash(children));

  @override
  String toString() => children.join(' / ');
}

/// A repeated expression with minimum, optional maximum, and mode.
final class RepeatExpr extends GrammarExpr {
  /// Creates a [RepeatExpr].
  const new(
    this.child,
    this.min,
    this.max, {
    this.mode = RepeatMode.possessive,
    this.limit,
  });

  /// Repeated sub-expression.
  final GrammarExpr child;

  /// Minimum repetition count (`>= 0`).
  final int min;

  /// Maximum repetition count, or `null` for unbounded.
  final int? max;

  /// Backtracking mode.
  final RepeatMode mode;

  /// Optional limit parser for greedy/lazy repeaters.
  final GrammarExpr? limit;

  @override
  Iterable<GrammarExpr> get childExpressions => [child, ?limit];

  @override
  Map<String, Object?> toJson() => {
    'type': 'repeat',
    'child': child.toJson(),
    'min': min,
    if (max != null) 'max': max,
    if (mode != RepeatMode.possessive) 'mode': mode.name,
    if (limit != null) 'limit': limit!.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RepeatExpr &&
          child == other.child &&
          min == other.min &&
          max == other.max &&
          mode == other.mode &&
          limit == other.limit;

  @override
  int get hashCode => Object.hash(child, min, max, mode, limit);

  @override
  String toString() {
    final maxStr = max?.toString() ?? '';
    return '$child{$min,$maxStr}';
  }
}

/// A separated list repetition (`element % separator`).
final class SeparatedExpr extends GrammarExpr {
  /// Creates a [SeparatedExpr].
  const new(
    this.element,
    this.separator, {
    this.min = 0,
    this.max,
    this.includeSeparators = true,
    this.optionalSeparatorAtEnd = false,
  });

  /// Element parser.
  final GrammarExpr element;

  /// Separator parser.
  final GrammarExpr separator;

  /// Minimum element count.
  final int min;

  /// Maximum element count, or `null` for unbounded.
  final int? max;

  /// Whether separators are preserved in the result (for Dart export).
  final bool includeSeparators;

  /// Whether a trailing separator is allowed.
  final bool optionalSeparatorAtEnd;

  @override
  Iterable<GrammarExpr> get childExpressions => [element, separator];

  @override
  Map<String, Object?> toJson() => {
    'type': 'separated',
    'element': element.toJson(),
    'separator': separator.toJson(),
    if (min != 0) 'min': min,
    if (max != null) 'max': max,
    if (!includeSeparators) 'includeSeparators': false,
    if (optionalSeparatorAtEnd) 'optionalSeparatorAtEnd': true,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SeparatedExpr &&
          element == other.element &&
          separator == other.separator &&
          min == other.min &&
          max == other.max &&
          includeSeparators == other.includeSeparators &&
          optionalSeparatorAtEnd == other.optionalSeparatorAtEnd;

  @override
  int get hashCode => Object.hash(
    element,
    separator,
    min,
    max,
    includeSeparators,
    optionalSeparatorAtEnd,
  );

  @override
  String toString() => '$element % $separator';
}

/// An optional expression (`expr?`).
final class OptionalExpr extends GrammarExpr {
  /// Creates an [OptionalExpr].
  const new(this.child);

  /// Optional sub-expression.
  final GrammarExpr child;

  @override
  Iterable<GrammarExpr> get childExpressions => [child];

  @override
  Map<String, Object?> toJson() => {
    'type': 'optional',
    'child': child.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is OptionalExpr && child == other.child;

  @override
  int get hashCode => Object.hash(OptionalExpr, child);

  @override
  String toString() => '$child?';
}

/// A zero-width positive (`&expr`) or negative (`!expr`) lookahead predicate.
final class LookaheadExpr extends GrammarExpr {
  /// Creates a [LookaheadExpr].
  const new(this.child, {required this.positive});

  /// Lookahead sub-expression.
  final GrammarExpr child;

  /// `true` for `&expr`, `false` for `!expr`.
  final bool positive;

  @override
  Iterable<GrammarExpr> get childExpressions => [child];

  @override
  Map<String, Object?> toJson() => {
    'type': 'lookahead',
    'child': child.toJson(),
    'positive': positive,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LookaheadExpr &&
          child == other.child &&
          positive == other.positive;

  @override
  int get hashCode => Object.hash(LookaheadExpr, child, positive);

  @override
  String toString() => positive ? '&$child' : '!$child';
}

/// A modifier wrapping [child] (such as `@trim`, `@flatten`, `@token`, `@end`).
final class ModifierExpr extends GrammarExpr {
  /// Creates a [ModifierExpr].
  const new(
    this.child,
    this.kind, {
    this.before,
    this.after,
    this.label,
    this.message,
  });

  /// Inner expression.
  final GrammarExpr child;

  /// Modifier kind.
  final GrammarModifier kind;

  /// Optional prefix parser for [GrammarModifier.skip] or [GrammarModifier.trim].
  final GrammarExpr? before;

  /// Optional suffix parser for [GrammarModifier.skip] or [GrammarModifier.trim].
  final GrammarExpr? after;

  /// Label name for [GrammarModifier.label].
  final String? label;

  /// Optional failure message for [GrammarModifier.flatten], [GrammarModifier.end], etc.
  final String? message;

  @override
  Iterable<GrammarExpr> get childExpressions => [child, ?before, ?after];

  @override
  Map<String, Object?> toJson() => {
    'type': 'modifier',
    'child': child.toJson(),
    'kind': kind.name,
    if (before != null) 'before': before!.toJson(),
    if (after != null) 'after': after!.toJson(),
    if (label != null) 'label': label,
    if (message != null) 'message': message,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ModifierExpr &&
          child == other.child &&
          kind == other.kind &&
          before == other.before &&
          after == other.after &&
          label == other.label &&
          message == other.message;

  @override
  int get hashCode => Object.hash(child, kind, before, after, label, message);

  @override
  String toString() => '$child@${kind.name}';
}

/// An annotation preserving a stripped semantic action (such as `.map(...)`).
///
/// The compiler ignores [summary] and compiles [child] directly so imported
/// Dart grammars remain executable in the browser.
final class ActionExpr extends GrammarExpr {
  /// Creates an [ActionExpr].
  const new(this.child, this.summary, {this.code});

  /// Underlying parser expression.
  final GrammarExpr child;

  /// Short description of the stripped action (for example, `'map3'`).
  final String summary;

  /// Optional preserved source snippet of the stripped semantic action.
  final String? code;

  @override
  Iterable<GrammarExpr> get childExpressions => [child];

  @override
  Map<String, Object?> toJson() => {
    'type': 'action',
    'child': child.toJson(),
    'summary': summary,
    if (code != null) 'code': code,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ActionExpr &&
          child == other.child &&
          summary == other.summary &&
          code == other.code;

  @override
  int get hashCode => Object.hash(ActionExpr, child, summary, code);

  @override
  String toString() =>
      code == null ? '$child /* $summary */' : '$child /* $summary: $code */';
}

/// Encodes [model] as a JSON IR string.
String encodeGrammarJson(GrammarModel model, {bool pretty = true}) => pretty
    ? const JsonEncoder.withIndent('  ').convert(model.toJson())
    : jsonEncode(model.toJson());

/// Decodes a JSON IR string produced by [encodeGrammarJson] into a
/// [GrammarModel].
///
/// Throws a [FormatException] if [source] is not valid grammar JSON.
GrammarModel decodeGrammarJson(String source) {
  final decoded = jsonDecode(source);
  if (decoded is! Map<String, Object?>) {
    throw const FormatException('Expected a JSON object at top level.');
  }
  return GrammarModel.fromJson(decoded);
}
