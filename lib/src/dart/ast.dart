import 'package:meta/meta.dart';

/// Base class for all Dart AST nodes.
@immutable
sealed class DartNode {
  /// Const constructor for subclasses.
  const new();
}

/// An annotation / metadata (`@deprecated`, `@override`, `@Route('/path')`).
final class AnnotationNode extends DartNode {
  /// Creates an [AnnotationNode].
  const new({required this.name, this.arguments = const []});

  /// The name.
  final String name;

  /// The arguments.
  final List<ArgumentNode> arguments;

  @override
  String toString() =>
      'AnnotationNode(@$name${arguments.isNotEmpty ? '($arguments)' : ''})';
}

// ---------------------------------------------------------------------------
// Declarations & Directives
// ---------------------------------------------------------------------------

/// Base class for all top-level and class-level declarations.
sealed class DeclarationNode extends DartNode {
  /// Const constructor for subclasses.
  const new();
}

/// A complete Dart compilation unit (source file).
final class CompilationUnitNode extends DartNode {
  /// Creates a [CompilationUnitNode].
  const new({
    this.hashbang,
    this.directives = const [],
    this.declarations = const [],
  });

  /// The hashbang.
  final String? hashbang;

  /// The directives.
  final List<DirectiveNode> directives;

  /// The declarations.
  final List<DeclarationNode> declarations;

  @override
  String toString() =>
      'CompilationUnitNode(directives: ${directives.length}, declarations: ${declarations.length})';
}

/// Base class for library directives.
sealed class DirectiveNode extends DartNode {
  /// Const constructor for subclasses.
  const new();
}

/// A library directive (`library;` or `library foo.bar;`).
final class LibraryDirectiveNode extends DirectiveNode {
  /// Creates a [LibraryDirectiveNode].
  const new([this.name]);

  /// The name.
  final String? name;

  @override
  String toString() => 'LibraryDirectiveNode($name)';
}

/// A part-of directive (`part of foo;` or `part of 'foo.dart';`).
final class PartOfDirectiveNode extends DirectiveNode {
  /// Creates a [PartOfDirectiveNode].
  const new(this.library, {this.isUri = false});

  /// The library name or URI string.
  final String library;

  /// Whether [library] was written as a quoted URI string.
  final bool isUri;

  @override
  String toString() => 'PartOfDirectiveNode($library)';
}

/// A part directive (`part 'foo.dart';`).
final class PartDirectiveNode extends DirectiveNode {
  /// Creates a [PartDirectiveNode].
  const new(this.uri);

  /// The URI.
  final String uri;

  @override
  String toString() => 'PartDirectiveNode($uri)';
}

/// A conditional configuration in a configurable URI (`if (dart.library.io) 'foo.dart'`).
final class ConfigurationUriNode extends DartNode {
  /// Creates a [ConfigurationUriNode].
  const new({required this.name, this.value, required this.uri});

  /// The name.
  final String name;

  /// The value.
  final String? value;

  /// The URI.
  final String uri;

  @override
  String toString() =>
      'ConfigurationUriNode(if ($name${value != null ? ' == "$value"' : ''}) $uri)';
}

/// An import directive (`import 'foo.dart' deferred as f show a, b;`).
final class ImportDirectiveNode extends DirectiveNode {
  /// Creates an [ImportDirectiveNode].
  const new({
    required this.uri,
    this.configurations = const [],
    this.isDeferred = false,
    this.asName,
    this.combinators = const [],
  });

  /// The URI.
  final String uri;

  /// The configurations.
  final List<ConfigurationUriNode> configurations;

  /// Whether this node is deferred.
  final bool isDeferred;

  /// The as name.
  final String? asName;

  /// The combinators.
  final List<CombinatorNode> combinators;

  @override
  String toString() => 'ImportDirectiveNode($uri, as: $asName)';
}

/// An export directive (`export 'foo.dart' show a, b;`).
final class ExportDirectiveNode extends DirectiveNode {
  /// Creates an [ExportDirectiveNode].
  const new({
    required this.uri,
    this.configurations = const [],
    this.combinators = const [],
  });

  /// The URI.
  final String uri;

  /// The configurations.
  final List<ConfigurationUriNode> configurations;

  /// The combinators.
  final List<CombinatorNode> combinators;

  @override
  String toString() => 'ExportDirectiveNode($uri)';
}

/// Base class for import/export combinators (`show` and `hide`).
sealed class CombinatorNode extends DartNode {
  /// Const constructor for subclasses.
  const new(this.identifiers);

  /// The identifiers.
  final List<String> identifiers;
}

/// A show combinator (`show a, b`).
final class ShowCombinatorNode extends CombinatorNode {
  /// Creates a [ShowCombinatorNode].
  const new(super.identifiers);

  @override
  String toString() => 'ShowCombinatorNode($identifiers)';
}

/// A hide combinator (`hide a, b`).
final class HideCombinatorNode extends CombinatorNode {
  /// Creates a [HideCombinatorNode].
  const new(super.identifiers);

  @override
  String toString() => 'HideCombinatorNode($identifiers)';
}

/// A class declaration.
final class ClassDeclarationNode extends DeclarationNode {
  /// Creates a [ClassDeclarationNode].
  const new({
    required this.name,
    this.modifiers = const [],
    this.typeParameters = const [],
    this.superclass,
    this.mixins = const [],
    this.interfaces = const [],
    this.members = const [],
  });

  /// The name.
  final String name;

  /// The modifiers.
  final List<String> modifiers;

  /// The type parameters.
  final List<TypeParameterNode> typeParameters;

  /// The superclass.
  final TypeNode? superclass;

  /// The mixins.
  final List<TypeNode> mixins;

  /// The interfaces.
  final List<TypeNode> interfaces;

  /// The members.
  final List<DeclarationNode> members;

  @override
  String toString() => 'ClassDeclarationNode($name, modifiers: $modifiers)';
}

/// A mixin declaration.
final class MixinDeclarationNode extends DeclarationNode {
  /// Creates a [MixinDeclarationNode].
  const new({
    required this.name,
    this.isBase = false,
    this.typeParameters = const [],
    this.onTypes = const [],
    this.interfaces = const [],
    this.members = const [],
  });

  /// The name.
  final String name;

  /// Whether this node is base.
  final bool isBase;

  /// The type parameters.
  final List<TypeParameterNode> typeParameters;

  /// The on types.
  final List<TypeNode> onTypes;

  /// The interfaces.
  final List<TypeNode> interfaces;

  /// The members.
  final List<DeclarationNode> members;

  @override
  String toString() => 'MixinDeclarationNode($name)';
}

/// An extension declaration (`extension Foo<T> on Bar { ... }`).
final class ExtensionDeclarationNode extends DeclarationNode {
  /// Creates an [ExtensionDeclarationNode].
  const new({
    this.name,
    this.typeParameters = const [],
    required this.onType,
    this.members = const [],
  });

  /// The name.
  final String? name;

  /// The type parameters.
  final List<TypeParameterNode> typeParameters;

  /// The on type.
  final TypeNode onType;

  /// The members.
  final List<DeclarationNode> members;

  @override
  String toString() => 'ExtensionDeclarationNode($name, on: $onType)';
}

/// An extension type declaration (`extension type Foo(int i) { ... }`).
final class ExtensionTypeDeclarationNode extends DeclarationNode {
  /// Creates an [ExtensionTypeDeclarationNode].
  const new({
    required this.name,
    this.constructorName,
    this.isConst = false,
    this.typeParameters = const [],
    required this.representationType,
    required this.representationName,
    this.interfaces = const [],
    this.members = const [],
  });

  /// The name.
  final String name;

  /// The constructor name.
  final String? constructorName;

  /// Whether this node is const.
  final bool isConst;

  /// The type parameters.
  final List<TypeParameterNode> typeParameters;

  /// The representation type.
  final TypeNode representationType;

  /// The representation name.
  final String representationName;

  /// The interfaces.
  final List<TypeNode> interfaces;

  /// The members.
  final List<DeclarationNode> members;

  @override
  String toString() =>
      'ExtensionTypeDeclarationNode($name${constructorName != null ? '.$constructorName' : ''}, rep: $representationType $representationName)';
}

/// An enum declaration (`enum Foo { a, b; void bar() {} }`).
final class EnumDeclarationNode extends DeclarationNode {
  /// Creates an [EnumDeclarationNode].
  const new({
    required this.name,
    this.typeParameters = const [],
    this.mixins = const [],
    this.interfaces = const [],
    this.constants = const [],
    this.members = const [],
  });

  /// The name.
  final String name;

  /// The type parameters.
  final List<TypeParameterNode> typeParameters;

  /// The mixins.
  final List<TypeNode> mixins;

  /// The interfaces.
  final List<TypeNode> interfaces;

  /// The constants.
  final List<EnumConstantNode> constants;

  /// The members.
  final List<DeclarationNode> members;

  @override
  String toString() => 'EnumDeclarationNode($name, constants: $constants)';
}

/// An enum constant entry.
final class EnumConstantNode extends DartNode {
  /// Creates an [EnumConstantNode].
  const new({
    required this.name,
    this.arguments = const [],
    this.typeArguments = const [],
  });

  /// The name.
  final String name;

  /// The arguments.
  final List<ArgumentNode> arguments;

  /// The type arguments.
  final List<TypeNode> typeArguments;

  @override
  String toString() => 'EnumConstantNode($name)';
}

/// A function or method declaration.
final class FunctionDeclarationNode extends DeclarationNode {
  /// Creates a [FunctionDeclarationNode].
  const new({
    required this.name,
    this.returnType,
    this.typeParameters = const [],
    this.parameters = const [],
    this.body,
    this.isStatic = false,
    this.isAbstract = false,
    this.isExternal = false,
    this.isGetter = false,
    this.isSetter = false,
    this.isOperator = false,
  });

  /// The name.
  final String name;

  /// The return type.
  final TypeNode? returnType;

  /// The type parameters.
  final List<TypeParameterNode> typeParameters;

  /// The parameters.
  final List<ParameterNode> parameters;

  /// The body.
  final FunctionBodyNode? body;

  /// Whether this node is static.
  final bool isStatic;

  /// Whether this node is abstract.
  final bool isAbstract;

  /// Whether this node is external.
  final bool isExternal;

  /// Whether this node is getter.
  final bool isGetter;

  /// Whether this node is setter.
  final bool isSetter;

  /// Whether this node is operator.
  final bool isOperator;

  @override
  String toString() => 'FunctionDeclarationNode($name)';
}

/// A constructor declaration.
final class ConstructorDeclarationNode extends DeclarationNode {
  /// Creates a [ConstructorDeclarationNode].
  const new({
    required this.name,
    this.constructorName,
    this.parameters = const [],
    this.initializers = const [],
    this.body,
    this.isConst = false,
    this.isFactory = false,
    this.isExternal = false,
    this.redirectedConstructor,
  });

  /// The name.
  final String name;

  /// The constructor name.
  final String? constructorName;

  /// The parameters.
  final List<ParameterNode> parameters;

  /// The initializers.
  final List<ConstructorInitializerNode> initializers;

  /// The body.
  final FunctionBodyNode? body;

  /// Whether this node is const.
  final bool isConst;

  /// Whether this node is factory.
  final bool isFactory;

  /// Whether this node is external.
  final bool isExternal;

  /// The redirected constructor.
  final String? redirectedConstructor;

  @override
  String toString() =>
      'ConstructorDeclarationNode($name${constructorName != null ? '.$constructorName' : ''})';
}

/// Base class for constructor initializer list entries.
sealed class ConstructorInitializerNode extends DartNode {
  /// Const constructor for subclasses.
  const new();
}

/// A super constructor call in an initializer list (`super(...)` or `super.named(...)`).
final class SuperConstructorInitializerNode extends ConstructorInitializerNode {
  /// Creates a [SuperConstructorInitializerNode].
  const new({this.constructorName, this.arguments = const []});

  /// The constructor name.
  final String? constructorName;

  /// The arguments.
  final List<ArgumentNode> arguments;

  @override
  String toString() => 'SuperConstructorInitializerNode($constructorName)';
}

/// A redirecting constructor call in an initializer list (`this(...)` or `this.named(...)`).
final class RedirectingConstructorInitializerNode
    extends ConstructorInitializerNode {
  /// Creates a [RedirectingConstructorInitializerNode].
  const new({this.constructorName, this.arguments = const []});

  /// The constructor name.
  final String? constructorName;

  /// The arguments.
  final List<ArgumentNode> arguments;

  @override
  String toString() =>
      'RedirectingConstructorInitializerNode($constructorName)';
}

/// A field initializer in an initializer list (`field = expr` or `this.field = expr`).
final class FieldInitializerNode extends ConstructorInitializerNode {
  /// Creates a [FieldInitializerNode].
  const new({
    required this.fieldName,
    required this.value,
    this.hasThis = false,
  });

  /// The field name.
  final String fieldName;

  /// The value.
  final ExpressionNode value;

  /// Whether this node has this.
  final bool hasThis;

  @override
  String toString() => 'FieldInitializerNode($fieldName = $value)';
}

/// An assert statement in an initializer list (`assert(...)`).
final class AssertInitializerNode extends ConstructorInitializerNode {
  /// Creates an [AssertInitializerNode].
  const new(this.assertStatement);

  /// The assert statement.
  final AssertStatementNode assertStatement;

  @override
  String toString() => 'AssertInitializerNode($assertStatement)';
}

/// A field or top-level variable declaration.
final class FieldDeclarationNode extends DeclarationNode {
  /// Creates a [FieldDeclarationNode].
  const new({
    required this.variables,
    this.type,
    this.isStatic = false,
    this.isFinal = false,
    this.isConst = false,
    this.isLate = false,
    this.isCovariant = false,
  });

  /// The variables.
  final List<VariableDeclaratorNode> variables;

  /// The type.
  final TypeNode? type;

  /// Whether this node is static.
  final bool isStatic;

  /// Whether this node is final.
  final bool isFinal;

  /// Whether this node is const.
  final bool isConst;

  /// Whether this node is late.
  final bool isLate;

  /// Whether this node is covariant.
  final bool isCovariant;

  @override
  String toString() => 'FieldDeclarationNode($variables)';
}

/// An individual variable declarator with an optional initializer (`name = value`).
final class VariableDeclaratorNode extends DartNode {
  /// Creates a [VariableDeclaratorNode].
  const new({required this.name, this.initializer});

  /// The name.
  final String name;

  /// The initializer.
  final ExpressionNode? initializer;

  @override
  String toString() =>
      'VariableDeclaratorNode($name${initializer != null ? ' = $initializer' : ''})';
}

/// A type alias declaration (`typedef Name<T> = Type;`).
final class TypeAliasDeclarationNode extends DeclarationNode {
  /// Creates a [TypeAliasDeclarationNode].
  const new({
    required this.name,
    this.typeParameters = const [],
    required this.type,
  });

  /// The name.
  final String name;

  /// The type parameters.
  final List<TypeParameterNode> typeParameters;

  /// The type.
  final TypeNode type;

  @override
  String toString() => 'TypeAliasDeclarationNode($name = $type)';
}

// ---------------------------------------------------------------------------
// Parameters & Function Bodies
// ---------------------------------------------------------------------------

/// Base class for parameters.
sealed class ParameterNode extends DartNode {
  /// Const constructor for subclasses.
  const new({
    required this.name,
    this.type,
    this.defaultValue,
    this.metadata = const [],
    this.isNamed = false,
    this.isOptionalPositional = false,
    this.isRequired = false,
    this.isFinal = false,
    this.isVar = false,
    this.isThis = false,
    this.isSuper = false,
  });

  /// The name.
  final String name;

  /// The type.
  final TypeNode? type;

  /// The default value.
  final ExpressionNode? defaultValue;

  /// The metadata.
  final List<AnnotationNode> metadata;

  /// Whether this node is named.
  final bool isNamed;

  /// Whether this node is an optional positional parameter (`[...]`).
  final bool isOptionalPositional;

  /// Whether this node is required.
  final bool isRequired;

  /// Whether this node is final.
  final bool isFinal;

  /// Whether this node is var.
  final bool isVar;

  /// Whether this node is this.
  final bool isThis;

  /// Whether this node is super.
  final bool isSuper;

  @override
  String toString() => 'ParameterNode($name, type: $type)';
}

/// A simple parameter.
final class SimpleParameterNode extends ParameterNode {
  /// Creates a [SimpleParameterNode].
  const new({
    required super.name,
    super.type,
    super.defaultValue,
    super.metadata,
    super.isNamed,
    super.isOptionalPositional,
    super.isRequired,
    super.isFinal,
    super.isVar,
    super.isThis,
    super.isSuper,
  });
}

/// A function-typed formal parameter (`void callback(int x)`).
final class FunctionTypedParameterNode extends ParameterNode {
  /// Creates a [FunctionTypedParameterNode].
  const new({
    required super.name,
    super.type,
    this.parameters = const [],
    super.defaultValue,
    super.metadata,
    super.isNamed,
    super.isOptionalPositional,
    super.isRequired,
  });

  /// The parameters.
  final List<ParameterNode> parameters;

  @override
  String toString() => 'FunctionTypedParameterNode($name)';
}

/// Base class for function bodies.
sealed class FunctionBodyNode extends DartNode {
  /// Const constructor for subclasses.
  const new({this.isAsync = false, this.isGenerator = false});

  /// Whether this node is async.
  final bool isAsync;

  /// Whether this node is generator.
  final bool isGenerator;
}

/// A block function body (`{ ... }`).
final class BlockFunctionBodyNode extends FunctionBodyNode {
  /// Creates a [BlockFunctionBodyNode].
  const new(this.block, {super.isAsync, super.isGenerator});

  /// The block.
  final BlockStatementNode block;

  @override
  String toString() => 'BlockFunctionBodyNode()';
}

/// An expression (arrow) function body (`=> expr;`).
final class ExpressionFunctionBodyNode extends FunctionBodyNode {
  /// Creates an [ExpressionFunctionBodyNode].
  const new(this.expression, {super.isAsync, super.isGenerator});

  /// The expression.
  final ExpressionNode expression;

  @override
  String toString() => 'ExpressionFunctionBodyNode($expression)';
}

/// An empty / native / abstract function body (`;`).
final class EmptyFunctionBodyNode extends FunctionBodyNode {
  /// Creates an [EmptyFunctionBodyNode].
  const new();

  @override
  String toString() => 'EmptyFunctionBodyNode()';
}

// ---------------------------------------------------------------------------
// Types
// ---------------------------------------------------------------------------

/// Base class for type annotations.
sealed class TypeNode extends DartNode {
  /// Const constructor for subclasses.
  const new({this.isNullable = false});

  /// Whether this node is nullable.
  final bool isNullable;
}

/// A named type (`int`, `List<String>`, `prefix.Class?`).
final class NamedTypeNode extends TypeNode {
  /// Creates a [NamedTypeNode].
  const new({
    required this.name,
    this.typeArguments = const [],
    super.isNullable,
  });

  /// The name.
  final String name;

  /// The type arguments.
  final List<TypeNode> typeArguments;

  @override
  String toString() =>
      'NamedTypeNode($name${typeArguments.isNotEmpty ? '<$typeArguments>' : ''}${isNullable ? '?' : ''})';
}

/// A record type (`(int, String)`, `({int a, String b})`).
final class RecordTypeNode extends TypeNode {
  /// Creates a [RecordTypeNode].
  const new({
    this.positionalFields = const [],
    this.namedFields = const [],
    super.isNullable,
  });

  /// The positional fields.
  final List<RecordTypeFieldNode> positionalFields;

  /// The named fields.
  final List<RecordTypeFieldNode> namedFields;

  @override
  String toString() =>
      'RecordTypeNode(pos: $positionalFields, named: $namedFields)';
}

/// A field inside a record type.
final class RecordTypeFieldNode extends DartNode {
  /// Creates a [RecordTypeFieldNode].
  const new({required this.type, this.name});

  /// The type.
  final TypeNode type;

  /// The name.
  final String? name;

  @override
  String toString() =>
      'RecordTypeFieldNode($type${name != null ? ' $name' : ''})';
}

/// A function type (`int Function(String)`).
final class FunctionTypeNode extends TypeNode {
  /// Creates a [FunctionTypeNode].
  const new({
    this.returnType,
    this.typeParameters = const [],
    this.parameters = const [],
    super.isNullable,
  });

  /// The return type.
  final TypeNode? returnType;

  /// The type parameters.
  final List<TypeParameterNode> typeParameters;

  /// The parameters.
  final List<ParameterNode> parameters;

  @override
  String toString() => 'FunctionTypeNode($returnType Function($parameters))';
}

/// A generic type parameter declaration (`T extends Object`).
final class TypeParameterNode extends DartNode {
  /// Creates a [TypeParameterNode].
  const new({required this.name, this.bound});

  /// The name.
  final String name;

  /// The bound.
  final TypeNode? bound;

  @override
  String toString() =>
      'TypeParameterNode($name${bound != null ? ' extends $bound' : ''})';
}

// ---------------------------------------------------------------------------
// Statements
// ---------------------------------------------------------------------------

/// Base class for statements.
sealed class StatementNode extends DartNode {
  /// Const constructor for subclasses.
  const new();
}

/// An empty statement (`;`).
final class EmptyStatementNode extends StatementNode {
  /// Creates an [EmptyStatementNode].
  const new();

  @override
  String toString() => 'EmptyStatementNode()';
}

/// A block statement (`{ ... }`).
final class BlockStatementNode extends StatementNode {
  /// Creates a [BlockStatementNode].
  const new(this.statements);

  /// The statements.
  final List<StatementNode> statements;

  @override
  String toString() => 'BlockStatementNode(${statements.length} statements)';
}

/// An expression statement (`expr;`).
final class ExpressionStatementNode extends StatementNode {
  /// Creates an [ExpressionStatementNode].
  const new(this.expression);

  /// The expression.
  final ExpressionNode expression;

  @override
  String toString() => 'ExpressionStatementNode($expression)';
}

/// A function declaration statement (`void foo() {}`).
final class FunctionDeclarationStatementNode extends StatementNode {
  /// Creates a [FunctionDeclarationStatementNode].
  const new(this.declaration);

  /// The declaration.
  final FunctionDeclarationNode declaration;

  @override
  String toString() => 'FunctionDeclarationStatementNode($declaration)';
}

/// A variable declaration statement (`var x = 1;`, `int a, b;`).
final class VariableDeclarationStatementNode extends StatementNode {
  /// Creates a [VariableDeclarationStatementNode].
  const new({
    required this.variables,
    this.type,
    this.isFinal = false,
    this.isConst = false,
    this.isLate = false,
    this.isVar = false,
  });

  /// The variables.
  final List<VariableDeclaratorNode> variables;

  /// The type.
  final TypeNode? type;

  /// Whether this node is final.
  final bool isFinal;

  /// Whether this node is const.
  final bool isConst;

  /// Whether this node is late.
  final bool isLate;

  /// Whether this node is var.
  final bool isVar;

  @override
  String toString() =>
      'VariableDeclarationStatementNode($variables, type: $type)';
}

/// A pattern variable declaration statement (`var (a, b) = pair;`).
final class PatternVariableDeclarationStatementNode extends StatementNode {
  /// Creates a [PatternVariableDeclarationStatementNode].
  const new({
    required this.keyword,
    required this.pattern,
    required this.expression,
  });

  /// The keyword.
  final String keyword;

  /// The pattern.
  final PatternNode pattern;

  /// The expression.
  final ExpressionNode expression;

  @override
  String toString() =>
      'PatternVariableDeclarationStatementNode($keyword $pattern = $expression)';
}

/// An if statement, with optional pattern matching (`if (x case int y) ...`).
final class IfStatementNode extends StatementNode {
  /// Creates an [IfStatementNode].
  const new({
    required this.condition,
    this.casePattern,
    this.whenGuard,
    required this.thenBranch,
    this.elseBranch,
  });

  /// The condition.
  final ExpressionNode condition;

  /// The case pattern.
  final PatternNode? casePattern;

  /// The when guard.
  final ExpressionNode? whenGuard;

  /// The then branch.
  final StatementNode thenBranch;

  /// The else branch.
  final StatementNode? elseBranch;

  @override
  String toString() => 'IfStatementNode(cond: $condition)';
}

/// A switch statement.
final class SwitchStatementNode extends StatementNode {
  /// Creates a [SwitchStatementNode].
  const new({required this.expression, this.cases = const []});

  /// The expression.
  final ExpressionNode expression;

  /// The cases.
  final List<SwitchPatternCaseNode> cases;

  @override
  String toString() =>
      'SwitchStatementNode($expression, ${cases.length} cases)';
}

/// A case group in a switch statement.
final class SwitchPatternCaseNode extends DartNode {
  /// Creates a [SwitchPatternCaseNode].
  const new({
    this.labels = const [],
    this.patterns = const [],
    this.whenGuard,
    this.isDefault = false,
    required this.statements,
  });

  /// The labels.
  final List<String> labels;

  /// The patterns.
  final List<PatternNode> patterns;

  /// The when guard.
  final ExpressionNode? whenGuard;

  /// Whether this node is default.
  final bool isDefault;

  /// The statements.
  final List<StatementNode> statements;

  @override
  String toString() => 'SwitchPatternCaseNode(patterns: $patterns)';
}

/// A traditional for loop (`for (init; cond; update) body`).
final class ForStatementNode extends StatementNode {
  /// Creates a [ForStatementNode].
  const new({
    this.initialization,
    this.condition,
    this.updates = const [],
    required this.body,
  });

  /// The initialization.
  final StatementNode? initialization;

  /// The condition.
  final ExpressionNode? condition;

  /// The updates.
  final List<ExpressionNode> updates;

  /// The body.
  final StatementNode body;

  @override
  String toString() => 'ForStatementNode()';
}

/// A for-in loop (`for (var x in iterable) body`).
final class ForInStatementNode extends StatementNode {
  /// Creates a [ForInStatementNode].
  const new({
    this.variable,
    this.pattern,
    required this.iterable,
    required this.body,
    this.isAsync = false,
  });

  /// The variable.
  final VariableDeclarationStatementNode? variable;

  /// The pattern.
  final PatternNode? pattern;

  /// The iterable.
  final ExpressionNode iterable;

  /// The body.
  final StatementNode body;

  /// Whether this node is async.
  final bool isAsync;

  @override
  String toString() => 'ForInStatementNode()';
}

/// A while loop.
final class WhileStatementNode extends StatementNode {
  /// Creates a [WhileStatementNode].
  const new({required this.condition, required this.body});

  /// The condition.
  final ExpressionNode condition;

  /// The body.
  final StatementNode body;

  @override
  String toString() => 'WhileStatementNode($condition)';
}

/// A do-while loop.
final class DoWhileStatementNode extends StatementNode {
  /// Creates a [DoWhileStatementNode].
  const new({required this.body, required this.condition});

  /// The body.
  final StatementNode body;

  /// The condition.
  final ExpressionNode condition;

  @override
  String toString() => 'DoWhileStatementNode($condition)';
}

/// A try-catch-finally statement.
final class TryStatementNode extends StatementNode {
  /// Creates a [TryStatementNode].
  const new({
    required this.body,
    this.catchClauses = const [],
    this.finallyBlock,
  });

  /// The body.
  final BlockStatementNode body;

  /// The catch clauses.
  final List<CatchClauseNode> catchClauses;

  /// The finally block.
  final BlockStatementNode? finallyBlock;

  @override
  String toString() => 'TryStatementNode()';
}

/// A catch or on clause in a try statement.
final class CatchClauseNode extends DartNode {
  /// Creates a [CatchClauseNode].
  const new({
    this.exceptionType,
    this.exceptionParameter,
    this.stackTraceParameter,
    required this.body,
  });

  /// The exception type.
  final TypeNode? exceptionType;

  /// The exception parameter.
  final String? exceptionParameter;

  /// The stack trace parameter.
  final String? stackTraceParameter;

  /// The body.
  final BlockStatementNode body;

  @override
  String toString() => 'CatchClauseNode(on: $exceptionType)';
}

/// A return statement (`return expr;`).
final class ReturnStatementNode extends StatementNode {
  /// Creates a [ReturnStatementNode].
  const new([this.expression]);

  /// The expression.
  final ExpressionNode? expression;

  @override
  String toString() => 'ReturnStatementNode($expression)';
}

/// A break statement (`break [label];`).
final class BreakStatementNode extends StatementNode {
  /// Creates a [BreakStatementNode].
  const new([this.label]);

  /// The label.
  final String? label;

  @override
  String toString() => 'BreakStatementNode($label)';
}

/// A continue statement (`continue [label];`).
final class ContinueStatementNode extends StatementNode {
  /// Creates a [ContinueStatementNode].
  const new([this.label]);

  /// The label.
  final String? label;

  @override
  String toString() => 'ContinueStatementNode($label)';
}

/// A rethrow statement (`rethrow;`).
final class RethrowStatementNode extends StatementNode {
  /// Creates a [RethrowStatementNode].
  const new();

  @override
  String toString() => 'RethrowStatementNode()';
}

/// A yield statement (`yield expr;` or `yield* expr;`).
final class YieldStatementNode extends StatementNode {
  /// Creates a [YieldStatementNode].
  const new(this.expression, {this.isStar = false});

  /// The expression.
  final ExpressionNode expression;

  /// Whether this node is star.
  final bool isStar;

  @override
  String toString() => 'YieldStatementNode($expression, isStar: $isStar)';
}

/// An assert statement (`assert(cond, message);`).
final class AssertStatementNode extends StatementNode {
  /// Creates an [AssertStatementNode].
  const new(this.condition, [this.message]);

  /// The condition.
  final ExpressionNode condition;

  /// The message.
  final ExpressionNode? message;

  @override
  String toString() => 'AssertStatementNode($condition)';
}

/// A labeled statement (`label: statement`).
final class LabeledStatementNode extends StatementNode {
  /// Creates a [LabeledStatementNode].
  const new({required this.label, required this.statement});

  /// The label.
  final String label;

  /// The statement.
  final StatementNode statement;

  @override
  String toString() => 'LabeledStatementNode($label)';
}

// ---------------------------------------------------------------------------
// Patterns (Dart 3)
// ---------------------------------------------------------------------------

/// Base class for Dart 3 patterns.
sealed class PatternNode extends DartNode {
  /// Const constructor for subclasses.
  const new();
}

/// A constant pattern (literal, identifier, const expression).
final class ConstantPatternNode extends PatternNode {
  /// Creates a [ConstantPatternNode].
  const new(this.expression);

  /// The expression.
  final ExpressionNode expression;

  @override
  String toString() => 'ConstantPatternNode($expression)';
}

/// A variable pattern (`var x`, `final int x`, `int x`).
final class VariablePatternNode extends PatternNode {
  /// Creates a [VariablePatternNode].
  const new({
    required this.name,
    this.type,
    this.isFinal = false,
    this.isVar = false,
  });

  /// The name.
  final String name;

  /// The type.
  final TypeNode? type;

  /// Whether this node is final.
  final bool isFinal;

  /// Whether this node is var.
  final bool isVar;

  @override
  String toString() => 'VariablePatternNode($name, type: $type)';
}

/// A wildcard pattern (`_` or `int _`).
final class WildcardPatternNode extends PatternNode {
  /// Creates a [WildcardPatternNode].
  const new([this.type]);

  /// The type.
  final TypeNode? type;

  @override
  String toString() => 'WildcardPatternNode($type)';
}

/// A relational pattern (`> 5`, `<= 10`).
final class RelationalPatternNode extends PatternNode {
  /// Creates a [RelationalPatternNode].
  const new({required this.operator, required this.operand});

  /// The operator.
  final String operator;

  /// The operand.
  final ExpressionNode operand;

  @override
  String toString() => 'RelationalPatternNode($operator $operand)';
}

/// A logical-and or logical-or pattern (`p1 && p2`, `p1 || p2`).
final class LogicalPatternNode extends PatternNode {
  /// Creates a [LogicalPatternNode].
  const new({required this.left, required this.operator, required this.right});

  /// The left.
  final PatternNode left;

  /// The operator.
  final String operator;

  /// The right.
  final PatternNode right;

  @override
  String toString() => 'LogicalPatternNode($left $operator $right)';
}

/// A cast pattern (`pattern as Type`).
final class CastPatternNode extends PatternNode {
  /// Creates a [CastPatternNode].
  const new(this.pattern, this.type);

  /// The pattern.
  final PatternNode pattern;

  /// The type.
  final TypeNode type;

  @override
  String toString() => 'CastPatternNode($pattern as $type)';
}

/// A null-check pattern (`pattern?`).
final class NullCheckPatternNode extends PatternNode {
  /// Creates a [NullCheckPatternNode].
  const new(this.pattern);

  /// The pattern.
  final PatternNode pattern;

  @override
  String toString() => 'NullCheckPatternNode($pattern?)';
}

/// A null-assert pattern (`pattern!`).
final class NullAssertPatternNode extends PatternNode {
  /// Creates a [NullAssertPatternNode].
  const new(this.pattern);

  /// The pattern.
  final PatternNode pattern;

  @override
  String toString() => 'NullAssertPatternNode($pattern!)';
}

/// A parenthesized pattern (`(pattern)`).
final class ParenthesizedPatternNode extends PatternNode {
  /// Creates a [ParenthesizedPatternNode].
  const new(this.pattern);

  /// The pattern.
  final PatternNode pattern;

  @override
  String toString() => 'ParenthesizedPatternNode($pattern)';
}

/// A list pattern (`[a, b, ...rest]`).
final class ListPatternNode extends PatternNode {
  /// Creates a [ListPatternNode].
  const new({this.typeArguments = const [], this.elements = const []});

  /// The type arguments.
  final List<TypeNode> typeArguments;

  /// The elements.
  final List<PatternNode> elements;

  @override
  String toString() => 'ListPatternNode($elements)';
}

/// A rest element in a list pattern (`...` or `...rest`).
final class RestPatternNode extends PatternNode {
  /// Creates a [RestPatternNode].
  const new([this.subPattern]);

  /// The sub pattern.
  final PatternNode? subPattern;

  @override
  String toString() => 'RestPatternNode($subPattern)';
}

/// A map pattern (`{'k': v}`).
final class MapPatternNode extends PatternNode {
  /// Creates a [MapPatternNode].
  const new({this.typeArguments = const [], this.entries = const []});

  /// The type arguments.
  final List<TypeNode> typeArguments;

  /// The entries.
  final List<MapPatternEntryNode> entries;

  @override
  String toString() => 'MapPatternNode($entries)';
}

/// A key-value pair in a map pattern.
final class MapPatternEntryNode extends DartNode {
  /// Creates a [MapPatternEntryNode].
  const new({required this.key, required this.value});

  /// The key.
  final ExpressionNode key;

  /// The value.
  final PatternNode value;

  @override
  String toString() => 'MapPatternEntryNode($key: $value)';
}

/// A record pattern (`(a, b)`, `(name: a)`).
final class RecordPatternNode extends PatternNode {
  /// Creates a [RecordPatternNode].
  const new({this.fields = const []});

  /// The fields.
  final List<PatternFieldNode> fields;

  @override
  String toString() => 'RecordPatternNode($fields)';
}

/// An object pattern (`Point(x: var x, y: 0)`).
final class ObjectPatternNode extends PatternNode {
  /// Creates an [ObjectPatternNode].
  const new({required this.type, this.fields = const []});

  /// The type.
  final TypeNode type;

  /// The fields.
  final List<PatternFieldNode> fields;

  @override
  String toString() => 'ObjectPatternNode($type, fields: $fields)';
}

/// A field within an object or record pattern.
final class PatternFieldNode extends DartNode {
  /// Creates a [PatternFieldNode].
  const new({this.name, required this.pattern});

  /// The name.
  final String? name;

  /// The pattern.
  final PatternNode pattern;

  @override
  String toString() =>
      'PatternFieldNode(${name != null ? '$name: ' : ''}$pattern)';
}

// ---------------------------------------------------------------------------
// Expressions
// ---------------------------------------------------------------------------

/// Base class for expressions.
sealed class ExpressionNode extends DartNode {
  /// Const constructor for subclasses.
  const new();
}

/// Base class for literal values.
sealed class LiteralNode<T> extends ExpressionNode {
  /// Const constructor for subclasses.
  const new(this.value);

  /// The value.
  final T value;
}

/// An integer literal (`42`, `0xCAFE`).
final class IntegerLiteralNode extends LiteralNode<int> {
  /// Creates an [IntegerLiteralNode].
  const new(super.value);

  @override
  String toString() => 'IntegerLiteralNode($value)';
}

/// A double literal (`3.14`, `1e-5`).
final class DoubleLiteralNode extends LiteralNode<double> {
  /// Creates a [DoubleLiteralNode].
  const new(super.value);

  @override
  String toString() => 'DoubleLiteralNode($value)';
}

/// A boolean literal (`true`, `false`).
final class BooleanLiteralNode extends LiteralNode<bool> {
  /// Creates a [BooleanLiteralNode].
  const new(super.value);

  @override
  String toString() => 'BooleanLiteralNode($value)';
}

/// A string literal (`'hello'`, `"world"`, `r'raw'`).
final class StringLiteralNode extends LiteralNode<String> {
  /// Creates a [StringLiteralNode].
  const new(super.value, {this.isRaw = false});

  /// Whether this node is raw.
  final bool isRaw;

  @override
  String toString() => 'StringLiteralNode($value, isRaw: $isRaw)';
}

/// An interpolated string (`'hello $name'`).
final class InterpolatedStringNode extends ExpressionNode {
  /// Creates an [InterpolatedStringNode].
  const new(this.parts);

  /// The parts.
  final List<DartNode> parts;

  @override
  String toString() => 'InterpolatedStringNode($parts)';
}

/// A null literal (`null`).
final class NullLiteralNode extends LiteralNode<void> {
  /// Creates a [NullLiteralNode].
  const new() : super(null);

  @override
  String toString() => 'NullLiteralNode()';
}

/// A symbol literal (`#foo`).
final class SymbolLiteralNode extends LiteralNode<String> {
  /// Creates a [SymbolLiteralNode].
  const new(super.value);

  @override
  String toString() => 'SymbolLiteralNode(#$value)';
}

/// An identifier expression.
final class IdentifierNode extends ExpressionNode {
  /// Creates an [IdentifierNode].
  const new(this.name);

  /// The name.
  final String name;

  @override
  String toString() => 'IdentifierNode($name)';
}

/// A binary expression (`a + b`, `x && y`, `a = b`).
final class BinaryExpressionNode extends ExpressionNode {
  /// Creates a [BinaryExpressionNode].
  const new({required this.left, required this.operator, required this.right});

  /// The left.
  final ExpressionNode left;

  /// The operator.
  final String operator;

  /// The right.
  final ExpressionNode right;

  @override
  String toString() => 'BinaryExpressionNode($left $operator $right)';
}

/// A prefix or postfix unary expression (`-a`, `!b`, `c++`, `d--`).
final class UnaryExpressionNode extends ExpressionNode {
  /// Creates a [UnaryExpressionNode].
  const new({
    required this.operator,
    required this.operand,
    this.isPrefix = true,
  });

  /// The operator.
  final String operator;

  /// The operand.
  final ExpressionNode operand;

  /// Whether this node is prefix.
  final bool isPrefix;

  @override
  String toString() =>
      'UnaryExpressionNode(${isPrefix ? '$operator$operand' : '$operand$operator'})';
}

/// A ternary conditional expression (`a ? b : c`).
final class ConditionalExpressionNode extends ExpressionNode {
  /// Creates a [ConditionalExpressionNode].
  const new({
    required this.condition,
    required this.thenExpression,
    required this.elseExpression,
  });

  /// The condition.
  final ExpressionNode condition;

  /// The then expression.
  final ExpressionNode thenExpression;

  /// The else expression.
  final ExpressionNode elseExpression;

  @override
  String toString() =>
      'ConditionalExpressionNode($condition ? $thenExpression : $elseExpression)';
}

/// An if-null expression (`a ?? b`).
final class IfNullExpressionNode extends ExpressionNode {
  /// Creates an [IfNullExpressionNode].
  const new({required this.left, required this.right});

  /// The left.
  final ExpressionNode left;

  /// The right.
  final ExpressionNode right;

  @override
  String toString() => 'IfNullExpressionNode($left ?? $right)';
}

/// A cascade expression (`a..b()..c = 1`).
final class CascadeExpressionNode extends ExpressionNode {
  /// Creates a [CascadeExpressionNode].
  const new({
    required this.target,
    required this.cascadeSections,
    this.isNullAware = false,
  });

  /// The target.
  final ExpressionNode target;

  /// The cascade sections.
  final List<ExpressionNode> cascadeSections;

  /// Whether this node is null aware.
  final bool isNullAware;

  @override
  String toString() => 'CascadeExpressionNode($target, $cascadeSections)';
}

/// An invocation expression (`foo(1, a: 2)` or `bar<T>()`).
final class InvocationExpressionNode extends ExpressionNode {
  /// Creates an [InvocationExpressionNode].
  const new({
    required this.target,
    this.typeArguments = const [],
    this.arguments = const [],
    this.isConst = false,
    this.hasTargetTypeArguments = false,
  });

  /// The target.
  final ExpressionNode target;

  /// The type arguments.
  final List<TypeNode> typeArguments;

  /// The arguments.
  final List<ArgumentNode> arguments;

  /// Whether this is an explicit `const` constructor invocation.
  final bool isConst;

  /// Whether [typeArguments] belong to the receiver of a named constructor
  /// (e.g. `List<T>.of(...)`) rather than the invoked member (`x.foo<T>(...)`).
  final bool hasTargetTypeArguments;

  @override
  String toString() => 'InvocationExpressionNode($target($arguments))';
}

/// A function call argument (`expr` or `name: expr`).
final class ArgumentNode extends DartNode {
  /// Creates an [ArgumentNode].
  const new({this.name, required this.value});

  /// The name.
  final String? name;

  /// The value.
  final ExpressionNode value;

  @override
  String toString() => 'ArgumentNode(${name != null ? '$name: ' : ''}$value)';
}

/// A property access expression (`a.b` or `a?.b`).
final class PropertyAccessNode extends ExpressionNode {
  /// Creates a [PropertyAccessNode].
  const new({
    required this.target,
    required this.propertyName,
    this.isNullAware = false,
  });

  /// The target.
  final ExpressionNode target;

  /// The property name.
  final String propertyName;

  /// Whether this node is null aware.
  final bool isNullAware;

  @override
  String toString() =>
      'PropertyAccessNode($target${isNullAware ? '?.' : '.'}$propertyName)';
}

/// An index expression (`a[0]` or `a?[0]`).
final class IndexExpressionNode extends ExpressionNode {
  /// Creates an [IndexExpressionNode].
  const new({
    required this.target,
    required this.index,
    this.isNullAware = false,
  });

  /// The target.
  final ExpressionNode target;

  /// The index.
  final ExpressionNode index;

  /// Whether this node is null aware.
  final bool isNullAware;

  @override
  String toString() =>
      'IndexExpressionNode($target${isNullAware ? '?' : ''}[$index])';
}

/// A parenthesized expression (`(expr)`).
final class ParenthesizedExpressionNode extends ExpressionNode {
  /// Creates a [ParenthesizedExpressionNode].
  const new(this.expression);

  /// The expression.
  final ExpressionNode expression;

  @override
  String toString() => 'ParenthesizedExpressionNode($expression)';
}

/// A `this` expression.
final class ThisExpressionNode extends ExpressionNode {
  /// Creates a [ThisExpressionNode].
  const new();

  @override
  String toString() => 'ThisExpressionNode()';
}

/// A `super` expression.
final class SuperExpressionNode extends ExpressionNode {
  /// Creates a [SuperExpressionNode].
  const new();

  @override
  String toString() => 'SuperExpressionNode()';
}

/// A throw expression (`throw expr`).
final class ThrowExpressionNode extends ExpressionNode {
  /// Creates a [ThrowExpressionNode].
  const new(this.expression);

  /// The expression.
  final ExpressionNode expression;

  @override
  String toString() => 'ThrowExpressionNode($expression)';
}

/// An await expression (`await expr`).
final class AwaitExpressionNode extends ExpressionNode {
  /// Creates an [AwaitExpressionNode].
  const new(this.expression);

  /// The expression.
  final ExpressionNode expression;

  @override
  String toString() => 'AwaitExpressionNode($expression)';
}

/// A type test expression (`a is T` or `a is! T`).
final class TypeTestExpressionNode extends ExpressionNode {
  /// Creates a [TypeTestExpressionNode].
  const new({
    required this.expression,
    required this.type,
    this.isNegated = false,
  });

  /// The expression.
  final ExpressionNode expression;

  /// The type.
  final TypeNode type;

  /// Whether this node is negated.
  final bool isNegated;

  @override
  String toString() =>
      'TypeTestExpressionNode($expression is${isNegated ? '!' : ''} $type)';
}

/// A type cast expression (`a as T`).
final class TypeCastExpressionNode extends ExpressionNode {
  /// Creates a [TypeCastExpressionNode].
  const new({required this.expression, required this.type});

  /// The expression.
  final ExpressionNode expression;

  /// The type.
  final TypeNode type;

  @override
  String toString() => 'TypeCastExpressionNode($expression as $type)';
}

/// A switch expression (`switch (x) { 1 => 'a', _ => 'b' }`).
final class SwitchExpressionNode extends ExpressionNode {
  /// Creates a [SwitchExpressionNode].
  const new({required this.expression, required this.cases});

  /// The expression.
  final ExpressionNode expression;

  /// The cases.
  final List<SwitchExpressionCaseNode> cases;

  @override
  String toString() => 'SwitchExpressionNode($expression, cases: $cases)';
}

/// A case in a switch expression (`pattern [when guard] => body`).
final class SwitchExpressionCaseNode extends DartNode {
  /// Creates a [SwitchExpressionCaseNode].
  const new({required this.pattern, this.whenGuard, required this.body});

  /// The pattern.
  final PatternNode pattern;

  /// The when guard.
  final ExpressionNode? whenGuard;

  /// The body.
  final ExpressionNode body;

  @override
  String toString() => 'SwitchExpressionCaseNode($pattern => $body)';
}

/// A collection literal (List, Set, or Map).
final class CollectionLiteralNode extends ExpressionNode {
  /// Creates a [CollectionLiteralNode].
  const new({
    this.typeArguments = const [],
    this.elements = const [],
    this.isConst = false,
    this.isBraced = false,
  });

  /// The type arguments.
  final List<TypeNode> typeArguments;

  /// The elements.
  final List<CollectionElementNode> elements;

  /// Whether this node is const.
  final bool isConst;

  /// Whether this literal uses `{...}` braces (Set/Map) instead of `[...]` (List).
  final bool isBraced;

  @override
  String toString() => 'CollectionLiteralNode($elements)';
}

/// Base class for collection literal elements.
sealed class CollectionElementNode extends DartNode {
  /// Const constructor for subclasses.
  const new();
}

/// An expression element in a collection (`[a, b]` or `[?a, ?b]`).
final class ExpressionElementNode extends CollectionElementNode {
  /// Creates an [ExpressionElementNode].
  const new(this.expression, {this.isNullAware = false});

  /// The expression.
  final ExpressionNode expression;

  /// Whether this node is null aware.
  final bool isNullAware;

  @override
  String toString() =>
      'ExpressionElementNode(${isNullAware ? '?' : ''}$expression)';
}

/// A key-value pair element in a map (`{'k': v}` or `{?k: ?v}`).
final class MapEntryElementNode extends CollectionElementNode {
  /// Creates a [MapEntryElementNode].
  const new({
    required this.key,
    required this.value,
    this.isKeyNullAware = false,
    this.isValueNullAware = false,
  });

  /// The key.
  final ExpressionNode key;

  /// The value.
  final ExpressionNode value;

  /// Whether this node is key null aware.
  final bool isKeyNullAware;

  /// Whether this node is value null aware.
  final bool isValueNullAware;

  @override
  String toString() =>
      'MapEntryElementNode(${isKeyNullAware ? '?' : ''}$key: ${isValueNullAware ? '?' : ''}$value)';
}

/// A spread element in a collection (`...list` or `...?list`).
final class SpreadElementNode extends CollectionElementNode {
  /// Creates a [SpreadElementNode].
  const new({required this.expression, this.isNullAware = false});

  /// The expression.
  final ExpressionNode expression;

  /// Whether this node is null aware.
  final bool isNullAware;

  @override
  String toString() =>
      'SpreadElementNode(...${isNullAware ? '?' : ''}$expression)';
}

/// An if-element in a collection (`if (c) a else b` or `if (x case p) a`).
final class IfElementNode extends CollectionElementNode {
  /// Creates an [IfElementNode].
  const new({
    required this.condition,
    this.casePattern,
    this.whenGuard,
    required this.thenElement,
    this.elseElement,
  });

  /// The condition.
  final ExpressionNode condition;

  /// The case pattern.
  final PatternNode? casePattern;

  /// The when guard.
  final ExpressionNode? whenGuard;

  /// The then element.
  final CollectionElementNode thenElement;

  /// The else element.
  final CollectionElementNode? elseElement;

  @override
  String toString() => 'IfElementNode($condition)';
}

/// A traditional for-element in a collection (`for (init; cond; update) element`).
final class ForElementNode extends CollectionElementNode {
  /// Creates a [ForElementNode].
  const new({
    this.initialization,
    this.condition,
    this.updates = const [],
    required this.body,
  });

  /// The initialization.
  final StatementNode? initialization;

  /// The condition.
  final ExpressionNode? condition;

  /// The updates.
  final List<ExpressionNode> updates;

  /// The body.
  final CollectionElementNode body;

  @override
  String toString() => 'ForElementNode()';
}

/// A for-in element in a collection (`for (var x in iterable) element`).
final class ForInElementNode extends CollectionElementNode {
  /// Creates a [ForInElementNode].
  const new({
    this.variable,
    this.pattern,
    required this.iterable,
    required this.body,
    this.isAsync = false,
  });

  /// The variable.
  final VariableDeclarationStatementNode? variable;

  /// The pattern.
  final PatternNode? pattern;

  /// The iterable.
  final ExpressionNode iterable;

  /// The body.
  final CollectionElementNode body;

  /// Whether this node is async.
  final bool isAsync;

  @override
  String toString() => 'ForInElementNode()';
}

/// A record literal (`(1, 2)` or `(a: 1, b: 2)`).
final class RecordLiteralNode extends ExpressionNode {
  /// Creates a [RecordLiteralNode].
  const new({this.fields = const [], this.isConst = false});

  /// The fields.
  final List<RecordLiteralFieldNode> fields;

  /// Whether this node is const.
  final bool isConst;

  @override
  String toString() => 'RecordLiteralNode($fields)';
}

/// A field within a record literal.
final class RecordLiteralFieldNode extends DartNode {
  /// Creates a [RecordLiteralFieldNode].
  const new({this.name, required this.value});

  /// The name.
  final String? name;

  /// The value.
  final ExpressionNode value;

  @override
  String toString() =>
      'RecordLiteralFieldNode(${name != null ? '$name: ' : ''}$value)';
}

/// An anonymous function / lambda expression (`(x) => x + 1` or `(x) { ... }`).
final class FunctionExpressionNode extends ExpressionNode {
  /// Creates a [FunctionExpressionNode].
  const new({
    this.typeParameters = const [],
    this.parameters = const [],
    required this.body,
  });

  /// The type parameters.
  final List<TypeParameterNode> typeParameters;

  /// The parameters.
  final List<ParameterNode> parameters;

  /// The body.
  final FunctionBodyNode body;

  @override
  String toString() => 'FunctionExpressionNode($parameters)';
}
