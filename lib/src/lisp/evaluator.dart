import 'package:petitparser/petitparser.dart';

import 'cons.dart';
import 'environment.dart';
import 'name.dart';
import 'quote.dart';
import 'types.dart';

/// The evaluation function.
Object? eval(Environment env, Object? expr) => switch (expr) {
  final Quote quote => quote.datum,
  final Cons cons => (eval(env, cons.head) as Lambda)(env, cons.tail),
  final Name name => env[name],
  _ => expr,
};

/// Evaluate a cons of instructions.
Object? evalList(Environment env, Object? expr) {
  Object? result;
  while (expr is Cons) {
    result = eval(env, expr.head);
    expr = expr.tail;
  }
  return result;
}

/// The arguments evaluation function.
Cons? evalArguments(Environment env, Object? args) => switch (args) {
  final Cons cons => Cons(eval(env, cons.head), evalArguments(env, cons.tail)),
  _ => null,
};

/// Reads and evaluates a [script].
Object? evalString(
  Parser<List<Object?>> parser,
  Environment env,
  String script,
) {
  Object? result;
  for (final cell in parser.parse(script).value) {
    result = eval(env, cell);
  }
  return result;
}
