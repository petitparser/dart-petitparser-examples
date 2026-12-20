import 'package:checks/checks.dart';
import 'package:petitparser_examples/dart.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void _roundTripUnit(String source) {
  final first = parseDart(source);
  final printed = printDartCompilationUnit(first);
  final second = parseDart(printed);
  check(
    second.directives.length,
    because: 'Directive count mismatch for:\n$printed',
  ).equals(first.directives.length);
  check(
    second.declarations.length,
    because: 'Declaration count mismatch for:\n$printed',
  ).equals(first.declarations.length);
  // Second print must stabilize identically.
  check(printDartCompilationUnit(second)).equals(printed);
}

void main() {
  group('printDartCompilationUnit', () {
    test('round-trips directives and top-level declarations', () {
      _roundTripUnit(r'''
library demo.sample;

import 'dart:async' as async show Future hide Stream;
import 'dart:math' deferred as math;
export 'dart:core' show int;
part 'sub.dart';

typedef Callback<T extends num> = T Function(T a, [int b]);

const int kAnswer = 42;
final List<String> kNames = const <String>['a', 'b'];

int add(int a, {required int b, int c = 0}) => a + b + c;

int get computed => kAnswer;
set computed(int v) {}
''');
    });

    test(
      'round-trips classes, mixins, extensions, extension types, and enums',
      () {
        _roundTripUnit(r'''
sealed class Expr {
  const Expr();
}

final class NumExpr extends Expr with Comparable<NumExpr> {
  final num value;
  const NumExpr(this.value) : assert(value >= 0);
  factory NumExpr.zero() => const NumExpr(0);

  @override
  int compareTo(NumExpr other) => value.compareTo(other.value);

  NumExpr operator +(NumExpr other) => NumExpr(value + other.value);
}

mixin Printable on Object {
  String describe() => toString();
}

extension IntOps on int {
  int doubled() => this * 2;
}

extension type const UserId(int raw) implements int {
  bool get isValid => raw > 0;
}

enum Color {
  red(0xFF0000),
  blue(0x0000FF);

  const Color(this.hex);
  final int hex;
}
''');
      },
    );

    test('round-trips expressions: collections, records, cascades, strings, lambdas, switch', () {
      _roundTripUnit(r'''
void demo(List<int> items, Object? value) {
  final list = <int>[1, ...items, if (items.isNotEmpty) 2 else 3, for (final x in items) x + 1];
  final emptySet = <int>{};
  final nonEmptySet = {1, 2, 3};
  final emptyMap = <String, int>{};
  final map = {'a': 1, if (true) 'b': 2};
  final rec = (1, name: 'x', flag: true);
  final singleRec = (42,);
  final raw = r'raw \n string';
  final interp = 'hello $items and ${items.length + 1}';
  final esc = 'line1\nline2\t\'quoted\'';
  final fn = (int a, [int b = 1]) => a + b;
  final blockFn = (int a, {required int b}) {
    return a * b;
  };
  final cascaded = <int>[]
    ..add(1)
    ..addAll(items)
    ..[0] = 9;
  final nullCascaded = items?..clear();
  final label = switch (value) {
    int n when n > 0 => 'pos $n',
    (int x, name: final String s) => '$x:$s',
    [final first, ...final rest] => '$first/${rest.length}',
    {'k': final v} => '$v',
    >= 0 && <= 10 => 'small',
    _ => 'other',
  };
  final cond = items.isEmpty ? null : items.first;
  final coalesced = cond ?? 0;
  final checked = value is String ? value.length : (value as int?)?.abs();
}
''');
    });

    test('round-trips statements: loops, try/catch/finally, switch, labels, assert', () {
      _roundTripUnit(r'''
Future<int> run(Stream<int> stream) async {
  var total = 0;
  outer:
  for (var i = 0; i < 10; i++) {
    if (i == 2) continue outer;
    if (i == 8) break;
    total += i;
  }
  await for (final n in stream) {
    total += n;
  }
  while (total > 100) {
    total--;
  }
  do {
    total++;
  } while (total < 0);
  switch (total) {
    case 0:
      return 0;
    case final int x when x > 0:
      break;
    default:
      throw StateError('negative');
  }
  try {
    assert(total >= 0, 'non-negative');
  } on FormatException catch (e, st) {
    rethrow;
  } catch (e) {
    total = -1;
  } finally {
    total += 0;
  }
  return total;
}
''');
    });

    test('printDartNode dispatches all node categories cleanly', () {
      final unit = parseDart('final x = (int a, [int b = 2]) => a + b;');
      final decl = unit.declarations.single as FieldDeclarationNode;
      check(printDartNode(decl)).contains('final x =');
      final init = decl.variables.single.initializer!;
      check(printDartNode(init)).equals('(int a, [int b = 2]) => a + b');
      check(printDartExpression(init)).equals('(int a, [int b = 2]) => a + b');
    });

    test('preserves generic named constructors, const constructors, and single-interpolation strings', () {
      const src = r'''
void demo(int d, List<String> xs) {
  final a = List<String>.of(xs);
  final b = const Foo<int>.bar(1);
  final c = xs.map<String>((e) => '$e');
  final s = '$d';
}
''';
      final printed = printDartCompilationUnit(parseDart(src));
      check(printed).contains('List<String>.of(xs)');
      check(printed).contains('const Foo<int>.bar(1)');
      check(printed).contains('xs.map<String>(');
      check(printed).contains(r"'$e'");
      check(printed).contains(r"'$d'");
      final reparsed = parseDart(printed);
      check(printDartCompilationUnit(reparsed)).equals(printed);
    });
  });
}
