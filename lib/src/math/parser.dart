import 'dart:math' as math;

import 'package:petitparser/petitparser.dart';

import 'ast.dart';
import 'common.dart';

/// A mathematical expression parser supporting arithmetic, functions, and variables.
///
/// Evaluates expressions using standard operator precedence: parentheses,
/// function calls, exponentiation (`^`), unary prefix operators (`+`, `-`),
/// multiplication/division (`*`, `/`), and addition/subtraction (`+`, `-`).
///
/// Returns an [Expression] AST node that can be evaluated against a variable map.
///
/// For example:
///
/// ```dart
/// final result = mathParser.parse('3 * (x + 2) ^ 2');
/// final expression = result.value;
/// print(expression.eval({'x': 4})); // 108
/// ```
final Parser<Expression> mathParser = _buildParser();

Parser<Expression> _buildParser() {
  final builder = ExpressionBuilder<Expression>();
  builder
    // Numbers
    ..primitive(
      seq3(
        digit().plus(),
        seq2(char('.'), digit().plus()).optional(),
        seq3(pattern('eE'), anyOf('+-').optional(), digit().plus()).optional(),
      ).flatten(message: 'number expected').trim().map(_createValue),
    )
    // Constant, variables, and functions
    ..primitive(
      seq2(
        seq2(
          letter(),
          word().starString(),
        ).flatten(message: 'name expected').trim(),
        builder.loopback
            .starSeparated(char(',').trim())
            .map((list) => list.elements)
            .skip(before: char('(').trim(), after: char(')').trim())
            .optionalWith(const <Expression>[]),
      ).map2((name, args) => _createBinding(name, args)),
    );
  // Parentheses (highest precedence wrapper)
  builder.wrapper(
    char('(').trim(),
    char(')').trim(),
    (left, value, right) => value,
  );
  // Exponentiation (right-associative)
  builder.group().right(
    char('^').trim(),
    (a, op, b) => Application('^', List.unmodifiable([a, b]), _pow),
  );
  // Unary prefix operators (+, -)
  builder.group()
    ..prefix(char('+').trim(), (op, a) => a)
    ..prefix(
      char('-').trim(),
      (op, a) => Application('-', List.unmodifiable([a]), _negate),
    );
  // Multiplicative operators (*, /, left-associative)
  builder.group()
    ..left(
      char('*').trim(),
      (a, op, b) => Application('*', List.unmodifiable([a, b]), _multiply),
    )
    ..left(
      char('/').trim(),
      (a, op, b) => Application('/', List.unmodifiable([a, b]), _divide),
    );
  // Additive operators (+, -, left-associative)
  builder.group()
    ..left(
      char('+').trim(),
      (a, op, b) => Application('+', List.unmodifiable([a, b]), _add),
    )
    ..left(
      char('-').trim(),
      (a, op, b) => Application('-', List.unmodifiable([a, b]), _subtract),
    );
  return builder.build().end();
}

num _negate(List<num> args) => -args[0];
num _pow(List<num> args) => math.pow(args[0], args[1]);
num _multiply(List<num> args) => args[0] * args[1];
num _divide(List<num> args) => args[0] / args[1];
num _add(List<num> args) => args[0] + args[1];
num _subtract(List<num> args) => args[0] - args[1];

MathFunction _unary(num Function(num) function) =>
    (args) => function(args[0]);
MathFunction _binary(num Function(num, num) function) =>
    (args) => function(args[0], args[1]);

Expression _createValue(String value) => Value(num.parse(value));

Expression _createBinding(String name, List<Expression> arguments) =>
    switch (arguments.length) {
      0 => switch (constants[name]) {
        final num value => Value(value),
        _ => Variable(name),
      },
      1 => Application(
        name,
        List.unmodifiable(arguments),
        _unary(_checkValue(name, functions1[name])),
      ),
      2 => Application(
        name,
        List.unmodifiable(arguments),
        _binary(_checkValue(name, functions2[name])),
      ),
      _ => _throwUnknown(name),
    };

T _checkValue<T>(String name, T? value) => value ?? _throwUnknown(name);

Never _throwUnknown(String name) =>
    throw ArgumentError.value(name, 'name', 'Unknown function');
