import 'dart:math';

import 'package:petitparser/reflection.dart';
import 'package:petitparser_examples/math.dart';
import 'package:test/scaffolding.dart';

import 'utils/checks.dart';

void verify(
  String input,
  num result, {
  Map<String, num> variables = const {},
  double epsilon = 0.00001,
}) {
  final ast = mathParser.parse(input).value;
  check(ast.eval(variables)).isCloseTo(result, epsilon);
  check(ast.toString()).isNotNull();
}

void main() {
  test('linter', () {
    check(linter(mathParser, excludedRules: {})).isEmpty;
  });
  test('number', () {
    verify('0', 0);
    verify('42', 42);
    verify('3.141', 3.141);
    verify('1.2e5', 1.2e5);
    verify('3.4e-1', 3.4e-1);
  });
  test('variable', () {
    verify('x', 42, variables: {'x': 42});
    verify('x / y', 0.5, variables: {'x': 1, 'y': 2});
    final error = check(() => verify('x', double.nan, variables: {}))
        .throws<ArgumentError>();
    error.has('name', (e) => e.name).equals('name');
    error.has('message', (e) => e.message).equals('Unknown variable');
  });
  test('constants', () {
    verify('pi', pi);
    verify('e', e);
  });
  test('functions (1 arg)', () {
    verify('acos(0.5)', acos(0.5));
    verify('asin(0.5)', asin(0.5));
    verify('atan(0.5)', atan(0.5));
    verify('cos(7)', cos(7));
    verify('exp(7)', exp(7));
    verify('log(7)', log(7));
    verify('sin(7)', sin(7));
    verify('sqrt(2)', sqrt(2));
    verify('tan(7)', tan(7));
    verify('abs(-1)', 1);
    verify('ceil(1.2)', 2);
    verify('floor(1.2)', 1);
    verify('round(1.6)', 2);
    verify('sign(-2)', -1);
    verify('truncate(-1.2)', -1);
  });
  test('functions (2 args)', () {
    verify('atan2(2, 3)', atan2(2, 3));
    verify('max(2, 3)', max(2, 3));
    verify('min(2, 3)', min(2, 3));
    verify('pow(2, 3)', pow(2, 3));
  });
  test('unknown functions throw ArgumentError', () {
    for (final input in const ['unknown(1)', 'unknown(1, 2)', 'foo(1, 2, 3)']) {
      final error = check(() => mathParser.parse(input))
          .throws<ArgumentError>();
      error.has('name', (e) => e.name).equals('name');
      error.has('message', (e) => e.message).equals('Unknown function');
    }
  });
  test('parsed application arguments are unmodifiable', () {
    final ast = mathParser.parse('pow(2, 3)').value as Application;
    check(() => ast.arguments.add(const Value(1))).throws<UnsupportedError>();
  });
  test('prefix', () {
    verify('+2', 2);
    verify('-pi', -pi);
  });
  test('power', () {
    verify('2 ^ 3', 8);
    verify('2 ^ 2', 4);
    verify('2 ^ 0', 1);
    verify('2 ^ (-3)', 0.125);
    verify('2 ^ -3', 0.125);
    verify('2 ^ +3', 8);
    verify('2 ^ --3', 8);
    verify('-2 ^ 2', -4);
    verify('(-2) ^ 2', 4);
    verify('-2 ^ 3', -8);
    verify('(-2) ^ 3', -8);
    verify('-2 ^ (-3)', -0.125);
    verify('-2 ^ -3', -0.125);
    verify('-(2 ^ 2)', -4);
    verify('-x ^ 2', -16, variables: {'x': 4});
    verify('(-x) ^ 2', 16, variables: {'x': 4});
    verify('-(x ^ 2)', -16, variables: {'x': 4});
    verify('+x ^ 2', 16, variables: {'x': 4});
    verify('2 ^ 2 ^ 3', 256);
    verify('-2 ^ 2 ^ 3', -256);
    verify('2 ^ -2 ^ 3', pow(2, -8));
    verify('-2 ^ -2 ^ 3', -pow(2, -8));
    verify('e ^ - x ^ 2', exp(-4), variables: {'x': 2});
    verify('e ^ -(x ^ 2 + y ^ 2)', exp(-5), variables: {'x': 1, 'y': 2});

    final ast = mathParser.parse('e ^ - x ^ 2').value as Application;
    check(ast.name).equals('^');
    check(ast.arguments).length.equals(2);
    check(ast.arguments[0]).isA<Value>().has('value', (v) => v.value).equals(e);
    final neg = ast.arguments[1] as Application;
    check(neg.name).equals('-');
    check(neg.arguments).length.equals(1);
    final inner = neg.arguments.single as Application;
    check(inner.name).equals('^');
    check(inner.arguments).length.equals(2);
    check(inner.arguments[0])
        .isA<Variable>()
        .has('name', (v) => v.name)
        .equals('x');
    check(inner.arguments[1])
        .isA<Value>()
        .has('value', (v) => v.value)
        .equals(2);
  });
  test('multiply', () {
    verify('2 * 3', 6);
    verify('2 * 3 * 4', 24);
    verify('6 / 3', 2);
    verify('6 / 3 / 2', 1);
  });
  test('addition', () {
    verify('2 + 3', 5);
    verify('2 + 3 + 4', 9);
    verify('5 - 3', 2);
    verify('5 - 3 - 2', 0);
  });
  test('priority', () {
    verify('1 + 2 * 3', 7);
    verify('1 + (2 * 3)', 7);
    verify('(1 + 2) * 3', 9);
    verify('-2 ^ 2', -4);
    verify('(-2) ^ 2', 4);
    verify('2 * -3 ^ 2', -18);
    verify('-2 * 3 ^ 2', -18);
    verify('10 - 2 ^ 3', 2);
    verify('10 - -2 ^ 3', 18);
  });
  group('failures', () {
    test('empty', () {
      check(mathParser).isFailure('');
    });
    test('trailing operator', () {
      check(mathParser).isFailure('1 +');
      check(mathParser).isFailure('2 *');
      check(mathParser).isFailure('2 ^');
      check(mathParser).isFailure('2 ^ -');
      check(mathParser).isFailure('2 ^ +');
    });
    test('unbalanced parentheses', () {
      check(mathParser).isFailure('(');
      check(mathParser).isFailure('(1 + 2');
      check(mathParser).isFailure('1 + 2)');
      check(mathParser).isFailure('()');
    });
    test('invalid tokens', () {
      check(mathParser).isFailure('1.');
      check(mathParser).isFailure('@');
      check(mathParser).isFailure('1 & 2');
      check(mathParser).isFailure('^ 2');
    });
  });
}
