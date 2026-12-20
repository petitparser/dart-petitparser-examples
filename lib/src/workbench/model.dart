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
  const new(this.child, this.summary);

  /// Underlying parser expression.
  final GrammarExpr child;

  /// Short description of the stripped action (for example, `'map3'`).
  final String summary;

  @override
  Iterable<GrammarExpr> get childExpressions => [child];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ActionExpr && child == other.child && summary == other.summary;

  @override
  int get hashCode => Object.hash(ActionExpr, child, summary);

  @override
  String toString() => '$child /* $summary */';
}
