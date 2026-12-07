import 'package:meta/meta.dart';

/// Base class for all Python AST nodes.
@immutable
sealed class PythonNode {
  /// Const constructor for subclasses.
  const new();
}

// ---------------------------------------------------------------------------
// Modules & Root Nodes
// ---------------------------------------------------------------------------

/// Base class for top-level Python modules.
sealed class ModNode extends PythonNode {
  /// Const constructor for subclasses.
  const new();
}

/// A standard Python module consisting of a sequence of statements.
final class ModuleNode extends ModNode {
  /// Creates a [ModuleNode].
  const new({this.body = const []});

  /// The body.
  final List<StatementNode> body;

  @override
  String toString() => 'ModuleNode(body: ${body.length} statements)';
}

/// An interactive Python statement sequence.
final class InteractiveNode extends ModNode {
  /// Creates an [InteractiveNode].
  const new({this.body = const []});

  /// The body.
  final List<StatementNode> body;

  @override
  String toString() => 'InteractiveNode(body: ${body.length} statements)';
}

/// An expression parsed as a top-level module (eval context).
final class ExpressionModuleNode extends ModNode {
  /// Creates an [ExpressionModuleNode].
  const new(this.body);

  /// The body.
  final ExpressionNode body;

  @override
  String toString() => 'ExpressionModuleNode($body)';
}

// ---------------------------------------------------------------------------
// Statements
// ---------------------------------------------------------------------------

/// Base class for all Python statements.
sealed class StatementNode extends PythonNode {
  /// Const constructor for subclasses.
  const new();
}

/// Function definition statement (`def name(params): body`).
final class FunctionDefNode extends StatementNode {
  /// Creates a [FunctionDefNode].
  const new({
    required this.name,
    required this.args,
    required this.body,
    this.decoratorList = const [],
    this.returns,
    this.typeParams = const [],
  });

  /// The name.
  final String name;

  /// The args.
  final ArgumentsNode args;

  /// The body.
  final List<StatementNode> body;

  /// The decorator list.
  final List<ExpressionNode> decoratorList;

  /// The returns.
  final ExpressionNode? returns;

  /// The type params.
  final List<TypeParamNode> typeParams;

  @override
  String toString() =>
      'FunctionDefNode(name: $name, args: $args, body: ${body.length})';
}

/// Asynchronous function definition statement (`async def name(params): body`).
final class AsyncFunctionDefNode extends StatementNode {
  /// Creates an [AsyncFunctionDefNode].
  const new({
    required this.name,
    required this.args,
    required this.body,
    this.decoratorList = const [],
    this.returns,
    this.typeParams = const [],
  });

  /// The name.
  final String name;

  /// The args.
  final ArgumentsNode args;

  /// The body.
  final List<StatementNode> body;

  /// The decorator list.
  final List<ExpressionNode> decoratorList;

  /// The returns.
  final ExpressionNode? returns;

  /// The type params.
  final List<TypeParamNode> typeParams;

  @override
  String toString() =>
      'AsyncFunctionDefNode(name: $name, args: $args, body: ${body.length})';
}

/// Class definition statement (`class Name(bases): body`).
final class ClassDefNode extends StatementNode {
  /// Creates a [ClassDefNode].
  const new({
    required this.name,
    required this.body,
    this.bases = const [],
    this.keywords = const [],
    this.decoratorList = const [],
    this.typeParams = const [],
  });

  /// The name.
  final String name;

  /// The bases.
  final List<ExpressionNode> bases;

  /// The keywords.
  final List<KeywordNode> keywords;

  /// The body.
  final List<StatementNode> body;

  /// The decorator list.
  final List<ExpressionNode> decoratorList;

  /// The type params.
  final List<TypeParamNode> typeParams;

  @override
  String toString() =>
      'ClassDefNode(name: $name, bases: $bases, body: ${body.length})';
}

/// Return statement (`return value`).
final class ReturnNode extends StatementNode {
  /// Creates a [ReturnNode].
  const new([this.value]);

  /// The value.
  final ExpressionNode? value;

  @override
  String toString() => 'ReturnNode($value)';
}

/// Delete statement (`del x, y`).
final class DeleteNode extends StatementNode {
  /// Creates a [DeleteNode].
  const new(this.targets);

  /// The targets.
  final List<ExpressionNode> targets;

  @override
  String toString() => 'DeleteNode($targets)';
}

/// Assignment statement (`x = y = 1`).
final class AssignNode extends StatementNode {
  /// Creates an [AssignNode].
  const new({required this.targets, required this.value});

  /// The targets.
  final List<ExpressionNode> targets;

  /// The value.
  final ExpressionNode value;

  @override
  String toString() => 'AssignNode(targets: $targets, value: $value)';
}

/// Augmented assignment statement (`x += 1`).
final class AugAssignNode extends StatementNode {
  /// Creates an [AugAssignNode].
  const new({
    required this.target,
    required this.operator,
    required this.value,
  });

  /// The target.
  final ExpressionNode target;

  /// The operator.
  final String operator;

  /// The value.
  final ExpressionNode value;

  @override
  String toString() => 'AugAssignNode($target $operator $value)';
}

/// Annotated assignment statement (`x: int = 1`).
final class AnnAssignNode extends StatementNode {
  /// Creates an [AnnAssignNode].
  const new({required this.target, required this.annotation, this.value});

  /// The target.
  final ExpressionNode target;

  /// The annotation.
  final ExpressionNode annotation;

  /// The value.
  final ExpressionNode? value;

  @override
  String toString() => 'AnnAssignNode($target: $annotation = $value)';
}

/// PEP 695 type alias statement (`type X[T] = int`).
final class TypeAliasNode extends StatementNode {
  /// Creates a [TypeAliasNode].
  const new({
    required this.name,
    required this.value,
    this.typeParams = const [],
  });

  /// The name.
  final ExpressionNode name;

  /// The value.
  final ExpressionNode value;

  /// The type params.
  final List<TypeParamNode> typeParams;

  @override
  String toString() => 'TypeAliasNode(name: $name, value: $value)';
}

/// For loop statement (`for x in iter: body else: orelse`).
final class ForNode extends StatementNode {
  /// Creates a [ForNode].
  const new({
    required this.target,
    required this.iter,
    required this.body,
    this.orelse = const [],
  });

  /// The target.
  final ExpressionNode target;

  /// The iter.
  final ExpressionNode iter;

  /// The body.
  final List<StatementNode> body;

  /// The orelse.
  final List<StatementNode> orelse;

  @override
  String toString() =>
      'ForNode(target: $target, in: $iter, body: ${body.length})';
}

/// Async for loop statement (`async for x in iter: body else: orelse`).
final class AsyncForNode extends StatementNode {
  /// Creates an [AsyncForNode].
  const new({
    required this.target,
    required this.iter,
    required this.body,
    this.orelse = const [],
  });

  /// The target.
  final ExpressionNode target;

  /// The iter.
  final ExpressionNode iter;

  /// The body.
  final List<StatementNode> body;

  /// The orelse.
  final List<StatementNode> orelse;

  @override
  String toString() =>
      'AsyncForNode(target: $target, in: $iter, body: ${body.length})';
}

/// While loop statement (`while test: body else: orelse`).
final class WhileNode extends StatementNode {
  /// Creates a [WhileNode].
  const new({required this.test, required this.body, this.orelse = const []});

  /// The test.
  final ExpressionNode test;

  /// The body.
  final List<StatementNode> body;

  /// The orelse.
  final List<StatementNode> orelse;

  @override
  String toString() => 'WhileNode(test: $test, body: ${body.length})';
}

/// If statement (`if test: body elif ... else: orelse`).
final class IfNode extends StatementNode {
  /// Creates an [IfNode].
  const new({required this.test, required this.body, this.orelse = const []});

  /// The test.
  final ExpressionNode test;

  /// The body.
  final List<StatementNode> body;

  /// The orelse.
  final List<StatementNode> orelse;

  @override
  String toString() => 'IfNode(test: $test, body: ${body.length})';
}

/// With statement (`with item1, item2: body`).
final class WithNode extends StatementNode {
  /// Creates a [WithNode].
  const new({required this.items, required this.body});

  /// The items.
  final List<WithItemNode> items;

  /// The body.
  final List<StatementNode> body;

  @override
  String toString() => 'WithNode(items: $items, body: ${body.length})';
}

/// Async with statement (`async with item1: body`).
final class AsyncWithNode extends StatementNode {
  /// Creates an [AsyncWithNode].
  const new({required this.items, required this.body});

  /// The items.
  final List<WithItemNode> items;

  /// The body.
  final List<StatementNode> body;

  @override
  String toString() => 'AsyncWithNode(items: $items, body: ${body.length})';
}

/// Pattern match statement (`match subject: case ...`).
final class MatchNode extends StatementNode {
  /// Creates a [MatchNode].
  const new({required this.subject, required this.cases});

  /// The subject.
  final ExpressionNode subject;

  /// The cases.
  final List<MatchCaseNode> cases;

  @override
  String toString() => 'MatchNode(subject: $subject, cases: ${cases.length})';
}

/// Raise statement (`raise exc from cause`).
final class RaiseNode extends StatementNode {
  /// Creates a [RaiseNode].
  const new({this.exc, this.cause});

  /// The exc.
  final ExpressionNode? exc;

  /// The cause.
  final ExpressionNode? cause;

  @override
  String toString() => 'RaiseNode(exc: $exc, cause: $cause)';
}

/// Try statement (`try: ... except: ... else: ... finally: ...`).
final class TryNode extends StatementNode {
  /// Creates a [TryNode].
  const new({
    required this.body,
    this.handlers = const [],
    this.orelse = const [],
    this.finalbody = const [],
  });

  /// The body.
  final List<StatementNode> body;

  /// The handlers.
  final List<ExceptHandlerNode> handlers;

  /// The orelse.
  final List<StatementNode> orelse;

  /// The finalbody.
  final List<StatementNode> finalbody;

  @override
  String toString() =>
      'TryNode(body: ${body.length}, handlers: ${handlers.length})';
}

/// Try-star statement (`try: ... except* ExceptionGroup: ...`).
final class TryStarNode extends StatementNode {
  /// Creates a [TryStarNode].
  const new({
    required this.body,
    this.handlers = const [],
    this.orelse = const [],
    this.finalbody = const [],
  });

  /// The body.
  final List<StatementNode> body;

  /// The handlers.
  final List<ExceptHandlerNode> handlers;

  /// The orelse.
  final List<StatementNode> orelse;

  /// The finalbody.
  final List<StatementNode> finalbody;

  @override
  String toString() =>
      'TryStarNode(body: ${body.length}, handlers: ${handlers.length})';
}

/// Assert statement (`assert test, msg`).
final class AssertNode extends StatementNode {
  /// Creates an [AssertNode].
  const new({required this.test, this.msg});

  /// The test.
  final ExpressionNode test;

  /// The msg.
  final ExpressionNode? msg;

  @override
  String toString() => 'AssertNode(test: $test, msg: $msg)';
}

/// Import statement (`import foo, bar as baz`).
final class ImportNode extends StatementNode {
  /// Creates an [ImportNode].
  const new(this.names);

  /// The names.
  final List<AliasNode> names;

  @override
  String toString() => 'ImportNode($names)';
}

/// From-import statement (`from foo import bar as baz`).
final class ImportFromNode extends StatementNode {
  /// Creates an [ImportFromNode].
  const new({this.module, this.names = const [], this.level = 0});

  /// The module.
  final String? module;

  /// The names.
  final List<AliasNode> names;

  /// The level.
  final int level;

  @override
  String toString() =>
      'ImportFromNode(module: $module, names: $names, level: $level)';
}

/// Global statement (`global a, b`).
final class GlobalNode extends StatementNode {
  /// Creates a [GlobalNode].
  const new(this.names);

  /// The names.
  final List<String> names;

  @override
  String toString() => 'GlobalNode($names)';
}

/// Nonlocal statement (`nonlocal a, b`).
final class NonlocalNode extends StatementNode {
  /// Creates a [NonlocalNode].
  const new(this.names);

  /// The names.
  final List<String> names;

  @override
  String toString() => 'NonlocalNode($names)';
}

/// An expression evaluated as a statement.
final class ExprStatementNode extends StatementNode {
  /// Creates an [ExprStatementNode].
  const new(this.value);

  /// The value.
  final ExpressionNode value;

  @override
  String toString() => 'ExprStatementNode($value)';
}

/// Pass statement (`pass`).
final class PassNode extends StatementNode {
  /// Creates a [PassNode].
  const new();

  @override
  String toString() => 'PassNode()';
}

/// Break statement (`break`).
final class BreakNode extends StatementNode {
  /// Creates a [BreakNode].
  const new();

  @override
  String toString() => 'BreakNode()';
}

/// Continue statement (`continue`).
final class ContinueNode extends StatementNode {
  /// Creates a [ContinueNode].
  const new();

  @override
  String toString() => 'ContinueNode()';
}

// ---------------------------------------------------------------------------
// Expressions
// ---------------------------------------------------------------------------

/// Base class for all Python expressions.
sealed class ExpressionNode extends PythonNode {
  /// Const constructor for subclasses.
  const new();
}

/// Boolean binary operation (`a and b` or `a or b`).
final class BoolOpNode extends ExpressionNode {
  /// Creates a [BoolOpNode].
  const new({required this.operator, required this.values});

  /// The operator.
  final String operator;

  /// The values.
  final List<ExpressionNode> values;

  @override
  String toString() => 'BoolOpNode($operator, $values)';
}

/// Walrus named expression assignment (`target := value`).
final class NamedExprNode extends ExpressionNode {
  /// Creates a [NamedExprNode].
  const new({required this.target, required this.value});

  /// The target.
  final ExpressionNode target;

  /// The value.
  final ExpressionNode value;

  @override
  String toString() => 'NamedExprNode($target := $value)';
}

/// Binary operation (`left + right`).
final class BinOpNode extends ExpressionNode {
  /// Creates a [BinOpNode].
  const new({required this.left, required this.operator, required this.right});

  /// The left.
  final ExpressionNode left;

  /// The operator.
  final String operator;

  /// The right.
  final ExpressionNode right;

  @override
  String toString() => 'BinOpNode($left $operator $right)';
}

/// Unary operation (`-x`, `+x`, `~x`, `not x`).
final class UnaryOpNode extends ExpressionNode {
  /// Creates a [UnaryOpNode].
  const new({required this.operator, required this.operand});

  /// The operator.
  final String operator;

  /// The operand.
  final ExpressionNode operand;

  @override
  String toString() => 'UnaryOpNode($operator $operand)';
}

/// Lambda expression (`lambda x, y: x + y`).
final class LambdaNode extends ExpressionNode {
  /// Creates a [LambdaNode].
  const new({required this.args, required this.body});

  /// The args.
  final ArgumentsNode args;

  /// The body.
  final ExpressionNode body;

  @override
  String toString() => 'LambdaNode($args: $body)';
}

/// Ternary conditional expression (`body if test else orelse`).
final class IfExpNode extends ExpressionNode {
  /// Creates an [IfExpNode].
  const new({required this.test, required this.body, required this.orelse});

  /// The test.
  final ExpressionNode test;

  /// The body.
  final ExpressionNode body;

  /// The orelse.
  final ExpressionNode orelse;

  @override
  String toString() => 'IfExpNode($body if $test else $orelse)';
}

/// Dictionary literal (`{k1: v1, **rest}`).
final class DictNode extends ExpressionNode {
  /// Creates a [DictNode].
  const new({this.keys = const [], this.values = const []});

  /// The keys.
  final List<ExpressionNode?> keys;

  /// The values.
  final List<ExpressionNode> values;

  @override
  String toString() => 'DictNode(pairs: ${values.length})';
}

/// Set literal (`{1, 2, 3}`).
final class SetNode extends ExpressionNode {
  /// Creates a [SetNode].
  const new({this.elements = const []});

  /// The elements.
  final List<ExpressionNode> elements;

  @override
  String toString() => 'SetNode($elements)';
}

/// List comprehension (`[x for x in data if cond]`).
final class ListCompNode extends ExpressionNode {
  /// Creates a [ListCompNode].
  const new({required this.element, required this.generators});

  /// The element.
  final ExpressionNode element;

  /// The generators.
  final List<ComprehensionNode> generators;

  @override
  String toString() => 'ListCompNode($element, $generators)';
}

/// Set comprehension (`{x for x in data if cond]`).
final class SetCompNode extends ExpressionNode {
  /// Creates a [SetCompNode].
  const new({required this.element, required this.generators});

  /// The element.
  final ExpressionNode element;

  /// The generators.
  final List<ComprehensionNode> generators;

  @override
  String toString() => 'SetCompNode($element, $generators)';
}

/// Dict comprehension (`{k: v for k, v in data}`).
final class DictCompNode extends ExpressionNode {
  /// Creates a [DictCompNode].
  const new({required this.key, required this.value, required this.generators});

  /// The key.
  final ExpressionNode key;

  /// The value.
  final ExpressionNode value;

  /// The generators.
  final List<ComprehensionNode> generators;

  @override
  String toString() => 'DictCompNode($key: $value, $generators)';
}

/// Generator expression (`(x for x in data)`).
final class GeneratorExpNode extends ExpressionNode {
  /// Creates a [GeneratorExpNode].
  const new({required this.element, required this.generators});

  /// The element.
  final ExpressionNode element;

  /// The generators.
  final List<ComprehensionNode> generators;

  @override
  String toString() => 'GeneratorExpNode($element, $generators)';
}

/// Await expression (`await coro`).
final class AwaitNode extends ExpressionNode {
  /// Creates an [AwaitNode].
  const new(this.value);

  /// The value.
  final ExpressionNode value;

  @override
  String toString() => 'AwaitNode($value)';
}

/// Yield expression (`yield value`).
final class YieldNode extends ExpressionNode {
  /// Creates a [YieldNode].
  const new([this.value]);

  /// The value.
  final ExpressionNode? value;

  @override
  String toString() => 'YieldNode($value)';
}

/// Yield from expression (`yield from gen`).
final class YieldFromNode extends ExpressionNode {
  /// Creates a [YieldFromNode].
  const new(this.value);

  /// The value.
  final ExpressionNode value;

  @override
  String toString() => 'YieldFromNode($value)';
}

/// Comparison expression with chaining support (`a < b <= c`).
final class CompareNode extends ExpressionNode {
  /// Creates a [CompareNode].
  const new({
    required this.left,
    required this.operators,
    required this.comparators,
  });

  /// The left.
  final ExpressionNode left;

  /// The operators.
  final List<String> operators;

  /// The comparators.
  final List<ExpressionNode> comparators;

  @override
  String toString() =>
      'CompareNode($left, ops: $operators, comps: $comparators)';
}

/// Function / method call expression (`f(a, b, c=1)`).
final class CallNode extends ExpressionNode {
  /// Creates a [CallNode].
  const new({
    required this.function,
    this.args = const [],
    this.keywords = const [],
  });

  /// The function.
  final ExpressionNode function;

  /// The args.
  final List<ExpressionNode> args;

  /// The keywords.
  final List<KeywordNode> keywords;

  @override
  String toString() => 'CallNode($function, args: $args, kw: $keywords)';
}

/// Formatted value inside an f-string (`{x!r:.2f}`).
final class FormattedValueNode extends ExpressionNode {
  /// Creates a [FormattedValueNode].
  const new({required this.value, this.conversion, this.formatSpec});

  /// The value.
  final ExpressionNode value;

  /// The conversion.
  final String? conversion;

  /// The format spec.
  final String? formatSpec;

  @override
  String toString() =>
      'FormattedValueNode($value, conv: $conversion, spec: $formatSpec)';
}

/// Joined f-string (`f"hello {name}"`).
final class JoinedStrNode extends ExpressionNode {
  /// Creates a [JoinedStrNode].
  const new(this.values);

  /// The values.
  final List<ExpressionNode> values;

  @override
  String toString() => 'JoinedStrNode($values)';
}

/// Literal constant (numbers, strings, booleans, None, Ellipsis).
final class ConstantNode extends ExpressionNode {
  /// Creates a [ConstantNode].
  const new(this.value);

  /// The value.
  final Object? value;

  @override
  String toString() => 'ConstantNode($value)';
}

/// Attribute access (`value.attr`).
final class AttributeNode extends ExpressionNode {
  /// Creates an [AttributeNode].
  const new({required this.value, required this.attribute});

  /// The value.
  final ExpressionNode value;

  /// The attribute.
  final String attribute;

  @override
  String toString() => 'AttributeNode($value.$attribute)';
}

/// Subscript indexing or slicing (`value[slice]`).
final class SubscriptNode extends ExpressionNode {
  /// Creates a [SubscriptNode].
  const new({required this.value, required this.slice});

  /// The value.
  final ExpressionNode value;

  /// The slice.
  final ExpressionNode slice;

  @override
  String toString() => 'SubscriptNode($value[$slice])';
}

/// Starred expression (`*args`).
final class StarredNode extends ExpressionNode {
  /// Creates a [StarredNode].
  const new(this.value);

  /// The value.
  final ExpressionNode value;

  @override
  String toString() => 'StarredNode(*$value)';
}

/// Identifier variable name (`foo`).
final class NameNode extends ExpressionNode {
  /// Creates a [NameNode].
  const new(this.id);

  /// The id.
  final String id;

  @override
  String toString() => 'NameNode($id)';
}

/// List literal (`[a, b, c]`).
final class ListNode extends ExpressionNode {
  /// Creates a [ListNode].
  const new({this.elements = const []});

  /// The elements.
  final List<ExpressionNode> elements;

  @override
  String toString() => 'ListNode($elements)';
}

/// Tuple literal (`(a, b, c)` or `a, b`).
final class TupleNode extends ExpressionNode {
  /// Creates a [TupleNode].
  const new({this.elements = const []});

  /// The elements.
  final List<ExpressionNode> elements;

  @override
  String toString() => 'TupleNode($elements)';
}

/// Slice expression used in subscripts (`lower:upper:step`).
final class SliceNode extends ExpressionNode {
  /// Creates a [SliceNode].
  const new({this.lower, this.upper, this.step});

  /// The lower.
  final ExpressionNode? lower;

  /// The upper.
  final ExpressionNode? upper;

  /// The step.
  final ExpressionNode? step;

  @override
  String toString() => 'SliceNode($lower:$upper:$step)';
}

// ---------------------------------------------------------------------------
// Match Patterns (Python 3.10+)
// ---------------------------------------------------------------------------

/// Base class for pattern matching in `match` statements.
sealed class PatternNode extends PythonNode {
  /// Const constructor for subclasses.
  const new();
}

/// Literal value pattern (`case 1:` or `case "abc":`).
final class MatchValueNode extends PatternNode {
  /// Creates a [MatchValueNode].
  const new(this.value);

  /// The value.
  final ExpressionNode value;

  @override
  String toString() => 'MatchValueNode($value)';
}

/// Singleton pattern (`case None:` or `case True:` or `case False:`).
final class MatchSingletonNode extends PatternNode {
  /// Creates a [MatchSingletonNode].
  const new(this.value);

  /// The value.
  final Object? value;

  @override
  String toString() => 'MatchSingletonNode($value)';
}

/// Sequence pattern (`case [x, y]:` or `case (x, y):`).
final class MatchSequenceNode extends PatternNode {
  /// Creates a [MatchSequenceNode].
  const new(this.patterns);

  /// The patterns.
  final List<PatternNode> patterns;

  @override
  String toString() => 'MatchSequenceNode($patterns)';
}

/// Mapping pattern (`case {"name": name, **rest}:`).
final class MatchMappingNode extends PatternNode {
  /// Creates a [MatchMappingNode].
  const new({this.keys = const [], this.patterns = const [], this.rest});

  /// The keys.
  final List<ExpressionNode> keys;

  /// The patterns.
  final List<PatternNode> patterns;

  /// The rest.
  final String? rest;

  @override
  String toString() =>
      'MatchMappingNode(keys: $keys, patterns: $patterns, rest: $rest)';
}

/// Class pattern (`case Point(x, y, z=0):`).
final class MatchClassNode extends PatternNode {
  /// Creates a [MatchClassNode].
  const new({
    required this.cls,
    this.patterns = const [],
    this.kwdAttrs = const [],
    this.kwdPatterns = const [],
  });

  /// The cls.
  final ExpressionNode cls;

  /// The patterns.
  final List<PatternNode> patterns;

  /// The kwd attrs.
  final List<String> kwdAttrs;

  /// The kwd patterns.
  final List<PatternNode> kwdPatterns;

  @override
  String toString() => 'MatchClassNode(cls: $cls, patterns: $patterns)';
}

/// Star pattern in sequences (`case [first, *rest]:` or wildcard `case _:`).
final class MatchStarNode extends PatternNode {
  /// Creates a [MatchStarNode].
  const new([this.name]);

  /// The name.
  final String? name;

  @override
  String toString() => 'MatchStarNode($name)';
}

/// As-pattern (`case pattern as name:` or simple capture `case name:`).
final class MatchAsNode extends PatternNode {
  /// Creates a [MatchAsNode].
  const new({this.pattern, this.name});

  /// The pattern.
  final PatternNode? pattern;

  /// The name.
  final String? name;

  @override
  String toString() => 'MatchAsNode(pattern: $pattern, as: $name)';
}

/// Or-pattern (`case p1 | p2 | p3:`).
final class MatchOrNode extends PatternNode {
  /// Creates a [MatchOrNode].
  const new(this.patterns);

  /// The patterns.
  final List<PatternNode> patterns;

  @override
  String toString() => 'MatchOrNode($patterns)';
}

// ---------------------------------------------------------------------------
// Auxiliary Elements
// ---------------------------------------------------------------------------

/// Function argument definition.
final class ArgNode extends PythonNode {
  /// Creates an [ArgNode].
  const new({required this.arg, this.annotation});

  /// The arg.
  final String arg;

  /// The annotation.
  final ExpressionNode? annotation;

  @override
  String toString() =>
      'ArgNode($arg${annotation != null ? ': $annotation' : ''})';
}

/// Function parameter list (`def foo(a, b=1, *args, c=2, **kwargs):`).
final class ArgumentsNode extends PythonNode {
  /// Creates an [ArgumentsNode].
  const new({
    this.posonlyargs = const [],
    this.args = const [],
    this.vararg,
    this.kwonlyargs = const [],
    this.kwDefaults = const [],
    this.kwarg,
    this.defaults = const [],
  });

  /// The posonlyargs.
  final List<ArgNode> posonlyargs;

  /// The args.
  final List<ArgNode> args;

  /// The vararg.
  final ArgNode? vararg;

  /// The kwonlyargs.
  final List<ArgNode> kwonlyargs;

  /// The kw defaults.
  final List<ExpressionNode?> kwDefaults;

  /// The kwarg.
  final ArgNode? kwarg;

  /// The defaults.
  final List<ExpressionNode> defaults;

  @override
  String toString() => 'ArgumentsNode(pos: $args, defaults: $defaults)';
}

/// Keyword argument in calls or class headers (`name=value` or `**kw`).
final class KeywordNode extends PythonNode {
  /// Creates a [KeywordNode].
  const new({this.arg, required this.value});

  /// The arg.
  final String? arg;

  /// The value.
  final ExpressionNode value;

  @override
  String toString() => 'KeywordNode(${arg != null ? '$arg=' : '**'}$value)';
}

/// Comprehension clause (`for target in iter if cond`).
final class ComprehensionNode extends PythonNode {
  /// Creates a [ComprehensionNode].
  const new({
    required this.target,
    required this.iter,
    this.ifs = const [],
    this.isAsync = false,
  });

  /// The target.
  final ExpressionNode target;

  /// The iter.
  final ExpressionNode iter;

  /// The ifs.
  final List<ExpressionNode> ifs;

  /// Whether this node is async.
  final bool isAsync;

  @override
  String toString() =>
      'ComprehensionNode(${isAsync ? 'async ' : ''}for $target in $iter)';
}

/// Except handler in `try` statement (`except Error as e:`).
final class ExceptHandlerNode extends PythonNode {
  /// Creates an [ExceptHandlerNode].
  const new({this.type, this.name, required this.body});

  /// The type.
  final ExpressionNode? type;

  /// The name.
  final String? name;

  /// The body.
  final List<StatementNode> body;

  @override
  String toString() => 'ExceptHandlerNode(type: $type, as: $name)';
}

/// Match case in `match` statement (`case pattern if guard: body`).
final class MatchCaseNode extends PythonNode {
  /// Creates a [MatchCaseNode].
  const new({required this.pattern, this.guard, required this.body});

  /// The pattern.
  final PatternNode pattern;

  /// The guard.
  final ExpressionNode? guard;

  /// The body.
  final List<StatementNode> body;

  @override
  String toString() => 'MatchCaseNode(pattern: $pattern, guard: $guard)';
}

/// With item (`context_expr as optional_vars`).
final class WithItemNode extends PythonNode {
  /// Creates a [WithItemNode].
  const new({required this.contextExpr, this.optionalVars});

  /// The context expr.
  final ExpressionNode contextExpr;

  /// The optional vars.
  final ExpressionNode? optionalVars;

  @override
  String toString() => 'WithItemNode($contextExpr as $optionalVars)';
}

/// Import alias (`module as asname`).
final class AliasNode extends PythonNode {
  /// Creates an [AliasNode].
  const new({required this.name, this.asname});

  /// The name.
  final String name;

  /// The asname.
  final String? asname;

  @override
  String toString() => 'AliasNode($name${asname != null ? ' as $asname' : ''})';
}

/// PEP 695 type parameter (`[T, *Ts, **P]`).
sealed class TypeParamNode extends PythonNode {
  /// Const constructor for subclasses.
  const new(this.name);

  /// The name.
  final String name;
}

/// Simple type variable (`T: str = int`).
final class TypeVarParamNode extends TypeParamNode {
  /// Creates a [TypeVarParamNode].
  const new(super.name, {this.bound, this.defaultValue});

  /// The bound.
  final ExpressionNode? bound;

  /// The default value.
  final ExpressionNode? defaultValue;

  @override
  String toString() => 'TypeVarParamNode($name)';
}

/// Parameter specification (`**P`).
final class ParamSpecNode extends TypeParamNode {
  /// Creates a [ParamSpecNode].
  const new(super.name, {this.defaultValue});

  /// The default value.
  final ExpressionNode? defaultValue;

  @override
  String toString() => 'ParamSpecNode($name)';
}

/// Type variable tuple (`*Ts`).
final class TypeVarTupleNode extends TypeParamNode {
  /// Creates a [TypeVarTupleNode].
  const new(super.name, {this.defaultValue});

  /// The default value.
  final ExpressionNode? defaultValue;

  @override
  String toString() => 'TypeVarTupleNode($name)';
}
