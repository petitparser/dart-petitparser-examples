import 'package:meta/meta.dart';

/// Abstract base class for all Pascal AST nodes.
@immutable
sealed class PascalNode {
  /// Const constructor for subclasses.
  const new();

  /// Accepts a visitor to traverse the AST.
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]);

  /// Direct child nodes of this node.
  List<PascalNode> get children => const [];
}

/// Visitor interface for [PascalNode] AST hierarchies.
abstract interface class PascalVisitor<R, C> {
  /// Visits a [ProgramNode].
  R visitProgram(ProgramNode node, C? context);

  /// Visits a [BlockNode].
  R visitBlock(BlockNode node, C? context);

  /// Visits a [ConstantDefinitionNode].
  R visitConstantDefinition(ConstantDefinitionNode node, C? context);

  /// Visits a [TypeDefinitionNode].
  R visitTypeDefinition(TypeDefinitionNode node, C? context);

  /// Visits a [VariableDeclarationNode].
  R visitVariableDeclaration(VariableDeclarationNode node, C? context);

  /// Visits a [FormalParameterNode].
  R visitFormalParameter(FormalParameterNode node, C? context);

  /// Visits a [ProcedureNode].
  R visitProcedure(ProcedureNode node, C? context);

  /// Visits a [FunctionNode].
  R visitFunction(FunctionNode node, C? context);

  // Types
  /// Visits a [SimpleTypeNode].
  R visitSimpleType(SimpleTypeNode node, C? context);

  /// Visits a [SubrangeTypeNode].
  R visitSubrangeType(SubrangeTypeNode node, C? context);

  /// Visits an [EnumeratedTypeNode].
  R visitEnumeratedType(EnumeratedTypeNode node, C? context);

  /// Visits a [PointerTypeNode].
  R visitPointerType(PointerTypeNode node, C? context);

  /// Visits an [ArrayTypeNode].
  R visitArrayType(ArrayTypeNode node, C? context);

  /// Visits a [RecordTypeNode].
  R visitRecordType(RecordTypeNode node, C? context);

  /// Visits a [SetTypeNode].
  R visitSetType(SetTypeNode node, C? context);

  /// Visits a [FileTypeNode].
  R visitFileType(FileTypeNode node, C? context);

  // Statements
  /// Visits a [CompoundStatementNode].
  R visitCompoundStatement(CompoundStatementNode node, C? context);

  /// Visits an [AssignmentStatementNode].
  R visitAssignmentStatement(AssignmentStatementNode node, C? context);

  /// Visits a [ProcedureStatementNode].
  R visitProcedureStatement(ProcedureStatementNode node, C? context);

  /// Visits an [IfStatementNode].
  R visitIfStatement(IfStatementNode node, C? context);

  /// Visits a [CaseStatementNode].
  R visitCaseStatement(CaseStatementNode node, C? context);

  /// Visits a [CaseElementNode].
  R visitCaseElement(CaseElementNode node, C? context);

  /// Visits a [WhileStatementNode].
  R visitWhileStatement(WhileStatementNode node, C? context);

  /// Visits a [RepeatStatementNode].
  R visitRepeatStatement(RepeatStatementNode node, C? context);

  /// Visits a [ForStatementNode].
  R visitForStatement(ForStatementNode node, C? context);

  /// Visits a [WithStatementNode].
  R visitWithStatement(WithStatementNode node, C? context);

  /// Visits a [GotoStatementNode].
  R visitGotoStatement(GotoStatementNode node, C? context);

  /// Visits an [EmptyStatementNode].
  R visitEmptyStatement(EmptyStatementNode node, C? context);

  // Expressions
  /// Visits a [BinaryExpressionNode].
  R visitBinaryExpression(BinaryExpressionNode node, C? context);

  /// Visits a [UnaryExpressionNode].
  R visitUnaryExpression(UnaryExpressionNode node, C? context);

  /// Visits a [VariableExpressionNode].
  R visitVariableExpression(VariableExpressionNode node, C? context);

  /// Visits an [ArrayAccessExpressionNode].
  R visitArrayAccessExpression(ArrayAccessExpressionNode node, C? context);

  /// Visits a [FieldAccessExpressionNode].
  R visitFieldAccessExpression(FieldAccessExpressionNode node, C? context);

  /// Visits a [PointerDereferenceExpressionNode].
  R visitPointerDereferenceExpression(
    PointerDereferenceExpressionNode node,
    C? context,
  );

  /// Visits a [FunctionCallExpressionNode].
  R visitFunctionCallExpression(FunctionCallExpressionNode node, C? context);

  /// Visits a [LiteralExpressionNode].
  R visitLiteralExpression(LiteralExpressionNode node, C? context);

  /// Visits a [SetExpressionNode].
  R visitSetExpression(SetExpressionNode node, C? context);

  /// Visits a [SetElementNode].
  R visitSetElement(SetElementNode node, C? context);
}

/// A complete Pascal program.
final class ProgramNode extends PascalNode {
  /// Creates a [ProgramNode].
  const new({
    required this.name,
    required this.parameters,
    required this.block,
  });

  /// The name.
  final String name;

  /// The parameters.
  final List<String> parameters;

  /// The block.
  final BlockNode block;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitProgram(this, context);

  @override
  List<PascalNode> get children => [block];

  @override
  String toString() => 'ProgramNode($name)';
}

/// A Pascal block containing declarations and a compound statement.
final class BlockNode extends PascalNode {
  /// Creates a [BlockNode].
  const new({
    this.labels = const [],
    this.constants = const [],
    this.types = const [],
    this.variables = const [],
    this.subroutines = const [],
    required this.statement,
  });

  /// The labels.
  final List<String> labels;

  /// The constants.
  final List<ConstantDefinitionNode> constants;

  /// The types.
  final List<TypeDefinitionNode> types;

  /// The variables.
  final List<VariableDeclarationNode> variables;

  /// The nested procedure and function declarations.
  final List<SubroutineNode> subroutines;

  /// The statement.
  final CompoundStatementNode statement;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitBlock(this, context);

  @override
  List<PascalNode> get children => [
    ...constants,
    ...types,
    ...variables,
    ...subroutines,
    statement,
  ];
}

/// A constant definition: `name = value;`.
final class ConstantDefinitionNode extends PascalNode {
  /// Creates a [ConstantDefinitionNode].
  const new({required this.name, required this.value});

  /// The name.
  final String name;

  /// The value.
  final ExpressionNode value;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitConstantDefinition(this, context);

  @override
  List<PascalNode> get children => [value];
}

/// A type definition: `name = type;`.
final class TypeDefinitionNode extends PascalNode {
  /// Creates a [TypeDefinitionNode].
  const new({required this.name, required this.type});

  /// The name.
  final String name;

  /// The type.
  final TypeNode type;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitTypeDefinition(this, context);

  @override
  List<PascalNode> get children => [type];
}

/// A variable declaration: `var x, y: Integer;`.
final class VariableDeclarationNode extends PascalNode {
  /// Creates a [VariableDeclarationNode].
  const new({required this.names, required this.type});

  /// The names.
  final List<String> names;

  /// The type.
  final TypeNode type;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitVariableDeclaration(this, context);

  @override
  List<PascalNode> get children => [type];
}

/// A formal parameter in a procedure or function heading.
final class FormalParameterNode extends PascalNode {
  /// Creates a [FormalParameterNode].
  const new({
    required this.names,
    this.type,
    this.isVar = false,
    this.isFunction = false,
    this.isProcedure = false,
  });

  /// The names.
  final List<String> names;

  /// The type.
  final TypeNode? type;

  /// Whether this parameter is passed by reference (`var`).
  final bool isVar;

  /// Whether this parameter is a function parameter.
  final bool isFunction;

  /// Whether this parameter is a procedure parameter.
  final bool isProcedure;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitFormalParameter(this, context);

  @override
  List<PascalNode> get children => [?type];
}

/// Base class for procedure and function declarations.
sealed class SubroutineNode extends PascalNode {
  /// Const constructor for subclasses.
  const new();
}

/// A procedure declaration.
final class ProcedureNode extends SubroutineNode {
  /// Creates a [ProcedureNode].
  const new({
    required this.name,
    this.parameters = const [],
    required this.block,
  });

  /// The name.
  final String name;

  /// The parameters.
  final List<FormalParameterNode> parameters;

  /// The block.
  final BlockNode block;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitProcedure(this, context);

  @override
  List<PascalNode> get children => [...parameters, block];
}

/// A function declaration.
final class FunctionNode extends SubroutineNode {
  /// Creates a [FunctionNode].
  const new({
    required this.name,
    this.parameters = const [],
    required this.returnType,
    required this.block,
  });

  /// The name.
  final String name;

  /// The parameters.
  final List<FormalParameterNode> parameters;

  /// The return type.
  final TypeNode returnType;

  /// The block.
  final BlockNode block;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitFunction(this, context);

  @override
  List<PascalNode> get children => [...parameters, returnType, block];
}

// ---------------------------------------------------------------------------
// Type AST
// ---------------------------------------------------------------------------

/// Abstract base class for Pascal types.
sealed class TypeNode extends PascalNode {
  /// Const constructor for subclasses.
  const new();
}

/// A simple named type, e.g. `Integer`, `Real`, `Boolean`.
final class SimpleTypeNode extends TypeNode {
  /// Creates a [SimpleTypeNode].
  const new(this.name);

  /// The name.
  final String name;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitSimpleType(this, context);
}

/// A subrange type, e.g. `1..100` or `'a'..'z'`.
final class SubrangeTypeNode extends TypeNode {
  /// Creates a [SubrangeTypeNode].
  const new({required this.start, required this.end});

  /// The start.
  final ExpressionNode start;

  /// The end.
  final ExpressionNode end;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitSubrangeType(this, context);

  @override
  List<PascalNode> get children => [start, end];
}

/// An enumerated type, e.g. `(Red, Green, Blue)`.
final class EnumeratedTypeNode extends TypeNode {
  /// Creates an [EnumeratedTypeNode].
  const new(this.values);

  /// The values.
  final List<String> values;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitEnumeratedType(this, context);
}

/// A pointer type, e.g. `^Integer` or `^Node`.
final class PointerTypeNode extends TypeNode {
  /// Creates a [PointerTypeNode].
  const new(this.baseType);

  /// The base type.
  final TypeNode baseType;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitPointerType(this, context);

  @override
  List<PascalNode> get children => [baseType];
}

/// An array type, e.g. `array [1..10] of Integer`.
final class ArrayTypeNode extends TypeNode {
  /// Creates an [ArrayTypeNode].
  const new({required this.indices, required this.elementType});

  /// The indices.
  final List<TypeNode> indices;

  /// The element type.
  final TypeNode elementType;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitArrayType(this, context);

  @override
  List<PascalNode> get children => [...indices, elementType];
}

/// A record type, e.g. `record x, y: Real; end`.
final class RecordTypeNode extends TypeNode {
  /// Creates a [RecordTypeNode].
  const new({required this.fields});

  /// The fields.
  final List<VariableDeclarationNode> fields;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitRecordType(this, context);

  @override
  List<PascalNode> get children => [...fields];
}

/// A set type, e.g. `set of Char`.
final class SetTypeNode extends TypeNode {
  /// Creates a [SetTypeNode].
  const new(this.baseType);

  /// The base type.
  final TypeNode baseType;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitSetType(this, context);

  @override
  List<PascalNode> get children => [baseType];
}

/// A file type, e.g. `file of Integer`.
final class FileTypeNode extends TypeNode {
  /// Creates a [FileTypeNode].
  const new(this.baseType);

  /// The base type.
  final TypeNode? baseType;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitFileType(this, context);

  @override
  List<PascalNode> get children => [?baseType];
}

// ---------------------------------------------------------------------------
// Statement AST
// ---------------------------------------------------------------------------

/// Abstract base class for Pascal statements.
sealed class StatementNode extends PascalNode {
  /// Const constructor for subclasses.
  const new({this.label});

  /// The label.
  final String? label;
}

/// A compound statement: `begin s1; s2; end`.
final class CompoundStatementNode extends StatementNode {
  /// Creates a [CompoundStatementNode].
  const new({super.label, required this.statements});

  /// The statements.
  final List<StatementNode> statements;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitCompoundStatement(this, context);

  @override
  List<PascalNode> get children => [...statements];
}

/// An assignment statement: `variable := expression`.
final class AssignmentStatementNode extends StatementNode {
  /// Creates an [AssignmentStatementNode].
  const new({super.label, required this.variable, required this.value});

  /// The variable.
  final ExpressionNode variable;

  /// The value.
  final ExpressionNode value;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitAssignmentStatement(this, context);

  @override
  List<PascalNode> get children => [variable, value];
}

/// A procedure statement / invocation: `WriteLn('hello')`.
final class ProcedureStatementNode extends StatementNode {
  /// Creates a [ProcedureStatementNode].
  const new({super.label, required this.name, this.arguments = const []});

  /// The name.
  final String name;

  /// The arguments.
  final List<ExpressionNode> arguments;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitProcedureStatement(this, context);

  @override
  List<PascalNode> get children => [...arguments];
}

/// An `if` statement: `if condition then thenStatement [else elseStatement]`.
final class IfStatementNode extends StatementNode {
  /// Creates an [IfStatementNode].
  const new({
    super.label,
    required this.condition,
    required this.thenStatement,
    this.elseStatement,
  });

  /// The condition.
  final ExpressionNode condition;

  /// The then statement.
  final StatementNode thenStatement;

  /// The else statement.
  final StatementNode? elseStatement;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitIfStatement(this, context);

  @override
  List<PascalNode> get children => [condition, thenStatement, ?elseStatement];
}

/// A `case` statement: `case expr of const: stmt; ... end`.
final class CaseStatementNode extends StatementNode {
  /// Creates a [CaseStatementNode].
  const new({super.label, required this.expression, required this.cases});

  /// The expression.
  final ExpressionNode expression;

  /// The cases.
  final List<CaseElementNode> cases;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitCaseStatement(this, context);

  @override
  List<PascalNode> get children => [expression, ...cases];
}

/// A single element in a case statement: `const1, const2: stmt`.
final class CaseElementNode extends PascalNode {
  /// Creates a [CaseElementNode].
  const new({required this.constants, required this.statement});

  /// The constants.
  final List<ExpressionNode> constants;

  /// The statement.
  final StatementNode statement;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitCaseElement(this, context);

  @override
  List<PascalNode> get children => [...constants, statement];
}

/// A `while` loop: `while condition do statement`.
final class WhileStatementNode extends StatementNode {
  /// Creates a [WhileStatementNode].
  const new({super.label, required this.condition, required this.statement});

  /// The condition.
  final ExpressionNode condition;

  /// The statement.
  final StatementNode statement;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitWhileStatement(this, context);

  @override
  List<PascalNode> get children => [condition, statement];
}

/// A `repeat` loop: `repeat s1; s2 until condition`.
final class RepeatStatementNode extends StatementNode {
  /// Creates a [RepeatStatementNode].
  const new({super.label, required this.statements, required this.condition});

  /// The statements.
  final List<StatementNode> statements;

  /// The condition.
  final ExpressionNode condition;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitRepeatStatement(this, context);

  @override
  List<PascalNode> get children => [...statements, condition];
}

/// A `for` loop: `for variable := initial to/downto final do statement`.
final class ForStatementNode extends StatementNode {
  /// Creates a [ForStatementNode].
  const new({
    super.label,
    required this.variable,
    required this.initialValue,
    required this.isDownTo,
    required this.finalValue,
    required this.statement,
  });

  /// The variable.
  final String variable;

  /// The initial value.
  final ExpressionNode initialValue;

  /// Whether this node is down to.
  final bool isDownTo;

  /// The final value.
  final ExpressionNode finalValue;

  /// The statement.
  final StatementNode statement;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitForStatement(this, context);

  @override
  List<PascalNode> get children => [initialValue, finalValue, statement];
}

/// A `with` statement: `with r1, r2 do statement`.
final class WithStatementNode extends StatementNode {
  /// Creates a [WithStatementNode].
  const new({super.label, required this.records, required this.statement});

  /// The records.
  final List<ExpressionNode> records;

  /// The statement.
  final StatementNode statement;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitWithStatement(this, context);

  @override
  List<PascalNode> get children => [...records, statement];
}

/// A `goto` statement: `goto label`.
final class GotoStatementNode extends StatementNode {
  /// Creates a [GotoStatementNode].
  const new({super.label, required this.targetLabel});

  /// The target label.
  final String targetLabel;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitGotoStatement(this, context);
}

/// An empty statement.
final class EmptyStatementNode extends StatementNode {
  /// Creates an [EmptyStatementNode].
  const new({super.label});

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitEmptyStatement(this, context);
}

// ---------------------------------------------------------------------------
// Expression AST
// ---------------------------------------------------------------------------

/// Abstract base class for Pascal expressions.
sealed class ExpressionNode extends PascalNode {
  /// Const constructor for subclasses.
  const new();
}

/// A binary expression: `left operator right`.
final class BinaryExpressionNode extends ExpressionNode {
  /// Creates a [BinaryExpressionNode].
  const new({required this.operator, required this.left, required this.right});

  /// The operator.
  final String operator;

  /// The left.
  final ExpressionNode left;

  /// The right.
  final ExpressionNode right;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitBinaryExpression(this, context);

  @override
  List<PascalNode> get children => [left, right];
}

/// A unary expression: `+x`, `-x`, `not b`.
final class UnaryExpressionNode extends ExpressionNode {
  /// Creates a [UnaryExpressionNode].
  const new({required this.operator, required this.operand});

  /// The operator.
  final String operator;

  /// The operand.
  final ExpressionNode operand;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitUnaryExpression(this, context);

  @override
  List<PascalNode> get children => [operand];
}

/// A simple variable identifier: `x`.
final class VariableExpressionNode extends ExpressionNode {
  /// Creates a [VariableExpressionNode].
  const new(this.name);

  /// The name.
  final String name;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitVariableExpression(this, context);
}

/// An array element access: `arr[i, j]`.
final class ArrayAccessExpressionNode extends ExpressionNode {
  /// Creates an [ArrayAccessExpressionNode].
  const new({required this.array, required this.indices});

  /// The array.
  final ExpressionNode array;

  /// The indices.
  final List<ExpressionNode> indices;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitArrayAccessExpression(this, context);

  @override
  List<PascalNode> get children => [array, ...indices];
}

/// A record field access: `rec.field`.
final class FieldAccessExpressionNode extends ExpressionNode {
  /// Creates a [FieldAccessExpressionNode].
  const new({required this.record, required this.field});

  /// The record.
  final ExpressionNode record;

  /// The field.
  final String field;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitFieldAccessExpression(this, context);

  @override
  List<PascalNode> get children => [record];
}

/// A pointer dereference: `ptr^`.
final class PointerDereferenceExpressionNode extends ExpressionNode {
  /// Creates a [PointerDereferenceExpressionNode].
  const new(this.pointer);

  /// The pointer.
  final ExpressionNode pointer;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitPointerDereferenceExpression(this, context);

  @override
  List<PascalNode> get children => [pointer];
}

/// A function invocation: `Sin(x)` or `Func(a, b)`.
final class FunctionCallExpressionNode extends ExpressionNode {
  /// Creates a [FunctionCallExpressionNode].
  const new({required this.name, this.arguments = const []});

  /// The name.
  final String name;

  /// The arguments.
  final List<ExpressionNode> arguments;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitFunctionCallExpression(this, context);

  @override
  List<PascalNode> get children => [...arguments];
}

/// A literal value (number, string, char, nil, boolean).
final class LiteralExpressionNode extends ExpressionNode {
  /// Creates a [LiteralExpressionNode].
  const new({required this.raw, required this.value});

  /// The raw literal source text.
  final String raw;

  /// The value.
  final Object? value;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitLiteralExpression(this, context);
}

/// A set literal: `[1, 2..5, 8]`.
final class SetExpressionNode extends ExpressionNode {
  /// Creates a [SetExpressionNode].
  const new(this.elements);

  /// The elements.
  final List<SetElementNode> elements;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitSetExpression(this, context);

  @override
  List<PascalNode> get children => [...elements];
}

/// A single element or range in a set literal: `e` or `e1..e2`.
final class SetElementNode extends PascalNode {
  /// Creates a [SetElementNode].
  const new({required this.start, this.end});

  /// The start.
  final ExpressionNode start;

  /// The end.
  final ExpressionNode? end;

  @override
  R accept<R, C>(PascalVisitor<R, C> visitor, [C? context]) =>
      visitor.visitSetElement(this, context);

  @override
  List<PascalNode> get children => [start, ?end];
}
