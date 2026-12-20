import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

/// Severity of a diagnostic message produced during grammar import or compilation.
enum DiagnosticSeverity {
  /// Informational notice.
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

const _stringMapEq = MapEquality<String, String>();
const _intListEq = ListEquality<int>();
const _exprListEq = ListEquality<GrammarExpr>();
const _paramListEq = ListEquality<GrammarParameter>();
const _targetCodeListEq = ListEquality<TargetCode>();

/// A language-aware code, type, or name value supporting positional defaults
/// and per-language overrides (`dart`, `java`, `kotlin`).
///
/// A positional argument in a PEG annotation populates [defaultValue], which
/// binds to the grammar's `@lang(...)` when specified (or applies to every
/// target language when `@lang` is omitted). Named arguments populate
/// [byLanguage] and always take precedence for their target language.
@immutable
final class TargetCode {
  /// Creates a [TargetCode] with an optional [defaultValue] and per-language
  /// overrides in [byLanguage].
  const new({this.defaultValue, this.byLanguage = const {}});

  /// Creates a [TargetCode] containing only a positional [value].
  const new single(String value) : defaultValue = value, byLanguage = const {};

  /// Positional value bound to the grammar's default language (`@lang`).
  final String? defaultValue;

  /// Language-specific overrides keyed by lowercase language id (`dart`,
  /// `java`, `kotlin`).
  final Map<String, String> byLanguage;

  /// Whether this value contains neither a default nor any language entries.
  bool get isEmpty => defaultValue == null && byLanguage.isEmpty;

  /// Whether this value contains at least one entry.
  bool get isNotEmpty => !isEmpty;

  /// The primary/first available value regardless of target language.
  String? get primaryValue => defaultValue ?? byLanguage.values.firstOrNull;

  /// Resolves the code/type string for [language], respecting [defaultLanguage].
  ///
  /// Returns `null` when [defaultValue] is bound to a different
  /// [defaultLanguage] and no entry exists for [language].
  String? resolve(String language, {String? defaultLanguage}) {
    final normalized = language.toLowerCase();
    final explicit = byLanguage[normalized];
    if (explicit != null) return explicit;
    if (defaultValue != null &&
        (defaultLanguage == null ||
            defaultLanguage.toLowerCase() == normalized)) {
      return defaultValue;
    }
    return null;
  }

  /// Resolves a grammar/class name for [language], falling back to
  /// [defaultValue] or any available entry so class names carry across targets.
  String? resolveName(String language, {String? defaultLanguage}) {
    final normalized = language.toLowerCase();
    return byLanguage[normalized] ??
        defaultValue ??
        (defaultLanguage != null
            ? byLanguage[defaultLanguage.toLowerCase()]
            : null) ??
        byLanguage.values.firstOrNull;
  }

  /// Serializes this value to a JSON string (if single positional) or map.
  Object toJson() {
    if (byLanguage.isEmpty && defaultValue != null) {
      return defaultValue!;
    }
    return {
      if (defaultValue != null) 'default': defaultValue,
      for (final entry in byLanguage.entries) entry.key: entry.value,
    };
  }

  /// Deserializes a [TargetCode] from a JSON string or map.
  factory fromJson(Object? json) {
    if (json is String) {
      return TargetCode.single(json);
    }
    if (json is Map<String, Object?>) {
      final def = json['default'] as String?;
      final langs = <String, String>{};
      for (final entry in json.entries) {
        if (entry.key == 'default') continue;
        if (entry.value is String) {
          langs[entry.key] = entry.value! as String;
        }
      }
      return TargetCode(defaultValue: def, byLanguage: langs);
    }
    throw FormatException('Expected string or map for TargetCode, got $json.');
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TargetCode &&
          defaultValue == other.defaultValue &&
          _stringMapEq.equals(byLanguage, other.byLanguage);

  @override
  int get hashCode => Object.hash(defaultValue, _stringMapEq.hash(byLanguage));

  @override
  String toString() {
    final parts = <String>[
      if (defaultValue != null) "'$defaultValue'",
      for (final e in byLanguage.entries) "${e.key}: '${e.value}'",
    ];
    return parts.join(', ');
  }
}

/// A formal parameter of a parameterized [GrammarRule].
@immutable
final class GrammarParameter {
  /// Creates a [GrammarParameter].
  const new(this.name, {this.type});

  /// Parameter identifier.
  final String name;

  /// Optional parsed value type (`@type(...)`) for `Parser<T>`.
  final TargetCode? type;

  /// Serializes this parameter to a JSON string (if untyped) or map.
  Object toJson() => type == null
      ? name
      : <String, Object?>{'name': name, 'type': type!.toJson()};

  /// Deserializes a [GrammarParameter] from a JSON string or map.
  factory fromJson(Object? json) {
    if (json is String) return GrammarParameter(json);
    if (json is Map<String, Object?>) {
      return GrammarParameter(
        json['name'] as String,
        type: json.containsKey('type') && json['type'] != null
            ? TargetCode.fromJson(json['type'])
            : null,
      );
    }
    throw FormatException(
      'Expected string or map for GrammarParameter, got $json.',
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GrammarParameter && name == other.name && type == other.type;

  @override
  int get hashCode => Object.hash(name, type);

  @override
  String toString() => type == null ? name : '@type($type) $name';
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
    this.definitionName,
    this.defaultLanguage,
    this.headers = const [],
    this.members = const [],
    this.docComment,
    required this.rules,
    this.startRule,
    this.diagnostics = const [],
  });

  /// Logical display/fallback name of the grammar.
  final String name;

  /// Explicit generated definition/class name (`@name(...)`), optionally
  /// customized per target language.
  final TargetCode? definitionName;

  /// Default target language (`@lang(...)`) bound to positional code/type
  /// arguments (for example, `'dart'`, `'java'`, or `'kotlin'`).
  final String? defaultLanguage;

  /// File-level header code blocks (`@header(...)`) such as imports, package
  /// declarations, and top-level helper declarations.
  final List<TargetCode> headers;

  /// Class-body member declarations (`@member(...)`) emitted inside the
  /// generated `GrammarDefinition`.
  final List<TargetCode> members;

  /// Optional file/grammar-level documentation comment.
  final String? docComment;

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

  /// Resolves the target class name for [language].
  ///
  /// Uses [overrideClassName] if provided, otherwise [definitionName] verbatim,
  /// otherwise `'${name}Definition'`.
  String resolveClassName(String language, {String? overrideClassName}) {
    if (overrideClassName != null) return overrideClassName;
    final explicit = definitionName?.resolveName(
      language,
      defaultLanguage: defaultLanguage,
    );
    if (explicit != null && explicit.isNotEmpty) return explicit;
    return '${name}Definition';
  }

  /// Resolves the `GrammarDefinition<T>` result type for [language] from the
  /// effective start rule's `@type(...)`, falling back to [fallbackType].
  String resolveStartType(String language, String fallbackType) {
    final start = effectiveStartRule;
    if (start == null) return fallbackType;
    return ruleByName(start)?.type
            ?.resolve(language, defaultLanguage: defaultLanguage) ??
        fallbackType;
  }

  /// Returns a copy of this model with updated fields.
  GrammarModel copyWith({
    String? name,
    TargetCode? definitionName,
    String? defaultLanguage,
    List<TargetCode>? headers,
    List<TargetCode>? members,
    String? docComment,
    List<GrammarRule>? rules,
    String? startRule,
    List<ImportDiagnostic>? diagnostics,
  }) => GrammarModel(
    name: name ?? this.name,
    definitionName: definitionName ?? this.definitionName,
    defaultLanguage: defaultLanguage ?? this.defaultLanguage,
    headers: headers ?? this.headers,
    members: members ?? this.members,
    docComment: docComment ?? this.docComment,
    rules: rules ?? this.rules,
    startRule: startRule ?? this.startRule,
    diagnostics: diagnostics ?? this.diagnostics,
  );

  /// Serializes this model to a JSON-compatible map.
  Map<String, Object?> toJson() => {
    'version': 2,
    'name': name,
    if (definitionName != null) 'definitionName': definitionName!.toJson(),
    if (defaultLanguage != null) 'defaultLanguage': defaultLanguage,
    if (headers.isNotEmpty) 'headers': [for (final h in headers) h.toJson()],
    if (members.isNotEmpty) 'members': [for (final m in members) m.toJson()],
    if (docComment != null) 'docComment': docComment,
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
    final rawHeaders = json['headers'];
    final rawMembers = json['members'];
    final rawDiags = json['diagnostics'];
    return GrammarModel(
      name: (json['name'] as String?) ?? 'Grammar',
      definitionName: json['definitionName'] != null
          ? TargetCode.fromJson(json['definitionName'])
          : null,
      defaultLanguage: json['defaultLanguage'] as String?,
      headers: rawHeaders is List
          ? [for (final h in rawHeaders) TargetCode.fromJson(h)]
          : const [],
      members: rawMembers is List
          ? [for (final m in rawMembers) TargetCode.fromJson(m)]
          : const [],
      docComment: json['docComment'] as String?,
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
            definitionName == other.definitionName &&
            defaultLanguage == other.defaultLanguage &&
            _targetCodeListEq.equals(headers, other.headers) &&
            _targetCodeListEq.equals(members, other.members) &&
            docComment == other.docComment &&
            startRule == other.startRule &&
            listEq.equals(rules, other.rules) &&
            listEq.equals(diagnostics, other.diagnostics);
  }

  @override
  int get hashCode => Object.hash(
    name,
    definitionName,
    defaultLanguage,
    _targetCodeListEq.hash(headers),
    _targetCodeListEq.hash(members),
    docComment,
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
    this.type,
    this.generic,
  });

  /// Identifier of this production rule.
  final String name;

  /// Optional formal parameters for parameterized productions.
  final List<GrammarParameter> parameters;

  /// Body expression of this rule.
  final GrammarExpr expression;

  /// Optional documentation comment associated with this rule.
  final String? docComment;

  /// Optional return value type (`@type(...)`) for `Parser<T>`.
  final TargetCode? type;

  /// Optional generic type parameter declaration (`@generic(...)`, for
  /// example, `'T'` or `'T extends num'`).
  final TargetCode? generic;

  /// Names of all formal [parameters].
  List<String> get parameterNames => [for (final p in parameters) p.name];

  /// Returns a copy of this rule with updated fields.
  GrammarRule copyWith({
    String? name,
    List<GrammarParameter>? parameters,
    GrammarExpr? expression,
    String? docComment,
    TargetCode? type,
    TargetCode? generic,
  }) => GrammarRule(
    name: name ?? this.name,
    parameters: parameters ?? this.parameters,
    expression: expression ?? this.expression,
    docComment: docComment ?? this.docComment,
    type: type ?? this.type,
    generic: generic ?? this.generic,
  );

  /// Serializes this rule to a JSON-compatible map.
  Map<String, Object?> toJson() => {
    'name': name,
    if (parameters.isNotEmpty)
      'parameters': [for (final p in parameters) p.toJson()],
    'expression': expression.toJson(),
    if (docComment != null) 'docComment': docComment,
    if (type != null) 'type': type!.toJson(),
    if (generic != null) 'generic': generic!.toJson(),
  };

  /// Deserializes a [GrammarRule] from a JSON map.
  factory fromJson(Map<String, Object?> json) => GrammarRule(
    name: json['name'] as String,
    parameters: json['parameters'] is List
        ? [
            for (final p in json['parameters'] as List)
              GrammarParameter.fromJson(p),
          ]
        : const [],
    expression: GrammarExpr.fromJson(
      json['expression'] as Map<String, Object?>,
    ),
    docComment: json['docComment'] as String?,
    type: json['type'] != null ? TargetCode.fromJson(json['type']) : null,
    generic: json['generic'] != null
        ? TargetCode.fromJson(json['generic'])
        : null,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GrammarRule &&
          name == other.name &&
          _paramListEq.equals(parameters, other.parameters) &&
          expression == other.expression &&
          docComment == other.docComment &&
          type == other.type &&
          generic == other.generic;

  @override
  int get hashCode => Object.hash(
    name,
    _paramListEq.hash(parameters),
    expression,
    docComment,
    type,
    generic,
  );

  @override
  String toString() => parameters.isEmpty
      ? '$name <- $expression'
      : '$name(${parameters.join(', ')}) <- $expression';
}

/// Built-in terminal and control parsers shared across PEG and target grammars.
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

  /// Current buffer offset (`position()`).
  position,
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

/// Host-language semantic action kind for [ActionExpr].
enum ActionKind {
  /// Value transformation (`.map(...)` or `.map2(...)`..`.map9(...)`).
  map,

  /// Semantic predicate filter (`.where(..., message: ...)`).
  where,

  /// Result type cast (`.cast<T>()`).
  cast,

  /// List element type cast (`.castList<T>()`).
  castList,

  /// Constant replacement value (`.constant(value)`).
  constant,

  /// Continuation-passing wrapper (`.callCC(handler)`).
  callCC,
}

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
      'pick' => PickExpr(
        GrammarExpr.fromJson(json['child'] as Map<String, Object?>),
        json['index'] as int,
      ),
      'permute' => PermuteExpr(
        GrammarExpr.fromJson(json['child'] as Map<String, Object?>),
        [for (final i in json['indexes'] as List) i as int],
      ),
      'comment' => CommentExpr(
        GrammarExpr.fromJson(json['child'] as Map<String, Object?>),
        json['comment'] as String,
      ),
      'action' => ActionExpr(
        GrammarExpr.fromJson(json['child'] as Map<String, Object?>),
        ActionKind.values.byName(json['kind'] as String),
        TargetCode.fromJson(json['code']),
        arity: json['arity'] as int?,
        message: json['message'] as String?,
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

/// A built-in character, boundary, position, or epsilon terminal.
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

/// A portable structural combinator picking element [index] from a list result
/// (`@pick(index)`). Supports negative indices from the end.
final class PickExpr extends GrammarExpr {
  /// Creates a [PickExpr].
  const new(this.child, this.index);

  /// Underlying list-producing expression.
  final GrammarExpr child;

  /// Zero-based (or negative) element index to pick.
  final int index;

  @override
  Iterable<GrammarExpr> get childExpressions => [child];

  @override
  Map<String, Object?> toJson() => {
    'type': 'pick',
    'child': child.toJson(),
    'index': index,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PickExpr && child == other.child && index == other.index;

  @override
  int get hashCode => Object.hash(PickExpr, child, index);

  @override
  String toString() => '$child@pick($index)';
}

/// A portable structural combinator permuting elements at [indexes] from a
/// list result (`@permute(i1, i2, ...)`). Supports negative indices.
final class PermuteExpr extends GrammarExpr {
  /// Creates a [PermuteExpr].
  const new(this.child, this.indexes);

  /// Underlying list-producing expression.
  final GrammarExpr child;

  /// Element indices to select and reorder.
  final List<int> indexes;

  @override
  Iterable<GrammarExpr> get childExpressions => [child];

  @override
  Map<String, Object?> toJson() => {
    'type': 'permute',
    'child': child.toJson(),
    'indexes': indexes,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PermuteExpr &&
          child == other.child &&
          _intListEq.equals(indexes, other.indexes);

  @override
  int get hashCode => Object.hash(PermuteExpr, child, _intListEq.hash(indexes));

  @override
  String toString() => '$child@permute(${indexes.join(', ')})';
}

/// An inline/expression comment attached to [child].
final class CommentExpr extends GrammarExpr {
  /// Creates a [CommentExpr].
  const new(this.child, this.comment);

  /// Annotated expression.
  final GrammarExpr child;

  /// Comment text (without surrounding `//` or `/* ... */` delimiters).
  final String comment;

  @override
  Iterable<GrammarExpr> get childExpressions => [child];

  @override
  Map<String, Object?> toJson() => {
    'type': 'comment',
    'child': child.toJson(),
    'comment': comment,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CommentExpr && child == other.child && comment == other.comment;

  @override
  int get hashCode => Object.hash(CommentExpr, child, comment);

  @override
  String toString() => '/* $comment */ $child';
}

/// A host-language semantic action attached to [child] (`@map`, `@where`,
/// `@cast`, `@castList`, `@constant`, `@callCC`).
///
/// The browser compiler wraps [child] in a transparent delegate marker so the
/// grammar remains live-executable in the Playground while preserving actions
/// losslessly across optimization, decompilation, and code export.
final class ActionExpr extends GrammarExpr {
  /// Creates an [ActionExpr].
  const new(this.child, this.kind, this.code, {this.arity, this.message});

  /// Underlying parser expression.
  final GrammarExpr child;

  /// Action kind.
  final ActionKind kind;

  /// Target-language code or type expression.
  final TargetCode code;

  /// Optional explicit arity for multi-argument `@map` (for example, `arity: 2`
  /// for tear-offs emitting `.map2(...)` in Dart).
  final int? arity;

  /// Optional failure message for `@where(..., message: '...')`.
  final String? message;

  @override
  Iterable<GrammarExpr> get childExpressions => [child];

  @override
  Map<String, Object?> toJson() => {
    'type': 'action',
    'child': child.toJson(),
    'kind': kind.name,
    'code': code.toJson(),
    if (arity != null) 'arity': arity,
    if (message != null) 'message': message,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ActionExpr &&
          child == other.child &&
          kind == other.kind &&
          code == other.code &&
          arity == other.arity &&
          message == other.message;

  @override
  int get hashCode =>
      Object.hash(ActionExpr, child, kind, code, arity, message);

  @override
  String toString() => '$child@${kind.name}($code)';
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
