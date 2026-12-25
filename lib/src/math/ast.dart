import 'package:meta/meta.dart';

/// Function signature used to evaluate a mathematical [Application] node.
typedef MathFunction = num Function(List<num> arguments);

/// An abstract mathematical expression that can be evaluated.
@immutable
sealed class Expression {
  /// Const constructor for subclasses.
  const new();

  /// Evaluates this expression using the variable bindings in [variables].
  num eval(Map<String, num> variables);
}

/// A literal numeric value expression.
@immutable
final class Value extends Expression {
  /// Creates a literal numeric [value] expression.
  const new(this.value);

  /// The literal numeric value.
  final num value;

  @override
  num eval(Map<String, num> variables) => value;

  @override
  String toString() => 'Value{$value}';
}

/// A named variable expression resolved from a variable map.
@immutable
final class Variable extends Expression {
  /// Creates a variable expression referencing [name].
  const new(this.name);

  /// The name of the variable to look up.
  final String name;

  @override
  num eval(Map<String, num> variables) =>
      variables[name] ??
      (throw ArgumentError.value(name, 'name', 'Unknown variable'));

  @override
  String toString() => 'Variable{$name}';
}

/// A function or operator application expression.
@immutable
final class Application extends Expression {
  /// Creates a function application with [name], [arguments], and evaluation [function].
  const new(this.name, this.arguments, this.function);

  /// The name of the operator or function.
  final String name;

  /// The argument expressions passed to the function.
  final List<Expression> arguments;

  /// The underlying Dart function used to evaluate this application.
  final MathFunction function;

  @override
  num eval(Map<String, num> variables) =>
      function([for (final argument in arguments) argument.eval(variables)]);

  @override
  String toString() => 'Application{$name}';
}
