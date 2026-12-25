import 'cons.dart';
import 'environment.dart';
import 'evaluator.dart';
import 'name.dart';
import 'types.dart';

/// An environment pre-populated with Lisp built-in forms and primitives.
final class NativeEnvironment extends Environment {
  /// Creates a native environment with an optional owning [owner] and output [printer].
  new([super.owner, this.printer = print]) {
    // basic functions
    define(Name('define'), _define);
    define(Name('lambda'), _lambda);
    define(Name('quote'), _quote);
    define(Name('eval'), _eval);
    define(Name('apply'), _apply);
    define(Name('let'), _let);
    define(Name('set!'), _set);
    define(Name('print'), _print);

    // control structures
    define(Name('if'), _if);
    define(Name('while'), _while);
    define(Name('and'), _and);
    define(Name('or'), _or);
    define(Name('not'), _not);

    // arithmetic operators
    define(Name('+'), _plus);
    define(Name('-'), _minus);
    define(Name('*'), _multiply);
    define(Name('/'), _divide);
    define(Name('%'), _modulo);

    // arithmetic comparators
    define(Name('<'), _smaller);
    define(Name('<='), _smallerOrEqual);
    define(Name('='), _equal);
    define(Name('!='), _notEqual);
    define(Name('>'), _larger);
    define(Name('>='), _largerOrEqual);

    // list operators
    define(Name('cons'), _cons);
    define(Name('car'), _car);
    define(Name('car!'), _carSet);
    define(Name('cdr'), _cdr);
    define(Name('cdr!'), _cdrSet);
  }

  /// Callback invoked by the Lisp `print` primitive.
  final Printer printer;

  static Object? _define(Environment env, Cons? args) {
    final pair = args as Cons;
    final head = pair.head;
    if (head is Name) {
      return env.define(head, evalList(env, pair.tail));
    } else if (head is Cons) {
      final name = head.head;
      if (name is Name) {
        return env.define(name, _lambda(env, Cons(head.tail, pair.tail)));
      }
    }
    throw ArgumentError('Invalid define: $args');
  }

  static Lambda _lambda(Environment lambdaEnv, Cons? lambdaArgs) {
    final body = lambdaArgs as Cons;
    return (evalEnv, evalArgs) {
      final inner = lambdaEnv.create();
      var names = body.head as Cons?;
      var values = evalArguments(evalEnv, evalArgs);
      while (names != null && values != null) {
        inner.define(names.head as Name, values.head);
        names = names.tail;
        values = values.tail;
      }
      return evalList(inner, body.tail);
    };
  }

  static Object? _quote(Environment env, Cons? args) => (args as Cons).head;

  static Object? _eval(Environment env, Cons? args) =>
      eval(env.create(), eval(env, (args as Cons).head));

  static Object? _apply(Environment env, Cons? args) {
    final pair = args as Cons;
    final function = eval(env, pair.head) as Lambda;
    return function(env.create(), pair.tail);
  }

  static Object? _let(Environment env, Cons? args) {
    final pair = args as Cons;
    final inner = env.create();
    var binding = pair.head;
    while (binding is Cons) {
      final definition = binding.head;
      if (definition is Cons) {
        inner.define(definition.head as Name, eval(env, definition.tail?.head));
      } else {
        throw ArgumentError('Invalid let: $args');
      }
      binding = binding.tail;
    }
    return evalList(inner, pair.tail);
  }

  static Object? _set(Environment env, Cons? args) {
    final pair = args as Cons;
    return env[pair.head as Name] = eval(env, (pair.tail as Cons).head);
  }

  Object? _print(Environment env, Cons? args) {
    final buffer = StringBuffer();
    while (args != null) {
      buffer.write(eval(env, args.head));
      args = args.tail;
    }
    printer(buffer.toString());
    return null;
  }

  static Object? _if(Environment env, Cons? args) {
    final pair = args as Cons;
    final condition = eval(env, pair.head) as bool;
    final branch = pair.tail;
    if (condition) {
      if (branch != null) {
        return eval(env, branch.head);
      }
    } else {
      final elseBranch = branch?.tail;
      if (elseBranch != null) {
        return eval(env, elseBranch.head);
      }
    }
    return null;
  }

  static Object? _while(Environment env, Cons? args) {
    final pair = args as Cons;
    Object? result;
    while (eval(env, pair.head) as bool) {
      result = evalList(env, pair.tail);
    }
    return result;
  }

  static bool _and(Environment env, Cons? args) {
    while (args != null) {
      if (!(eval(env, args.head) as bool)) {
        return false;
      }
      args = args.tail;
    }
    return true;
  }

  static bool _or(Environment env, Cons? args) {
    while (args != null) {
      if (eval(env, args.head) as bool) {
        return true;
      }
      args = args.tail;
    }
    return false;
  }

  static bool _not(Environment env, Cons? args) =>
      !(eval(env, (args as Cons).head) as bool);

  static num _plus(Environment env, Cons? args) {
    final first = args as Cons;
    var value = eval(env, first.head) as num;
    for (var next = first.tail; next != null; next = next.tail) {
      value += eval(env, next.head) as num;
    }
    return value;
  }

  static num _minus(Environment env, Cons? args) {
    final first = args as Cons;
    var value = eval(env, first.head) as num;
    if (first.tail == null) {
      return -value;
    }
    for (var next = first.tail; next != null; next = next.tail) {
      value -= eval(env, next.head) as num;
    }
    return value;
  }

  static num _multiply(Environment env, Cons? args) {
    final first = args as Cons;
    var value = eval(env, first.head) as num;
    for (var next = first.tail; next != null; next = next.tail) {
      value *= eval(env, next.head) as num;
    }
    return value;
  }

  static num _divide(Environment env, Cons? args) {
    final first = args as Cons;
    var value = eval(env, first.head) as num;
    for (var next = first.tail; next != null; next = next.tail) {
      value /= eval(env, next.head) as num;
    }
    return value;
  }

  static num _modulo(Environment env, Cons? args) {
    final first = args as Cons;
    var value = eval(env, first.head) as num;
    for (var next = first.tail; next != null; next = next.tail) {
      value %= eval(env, next.head) as num;
    }
    return value;
  }

  static bool _smaller(Environment env, Cons? args) {
    final first = args as Cons;
    final a = eval(env, first.head) as Comparable<Object?>;
    final b = eval(env, (first.tail as Cons).head);
    return a.compareTo(b) < 0;
  }

  static bool _smallerOrEqual(Environment env, Cons? args) {
    final first = args as Cons;
    final a = eval(env, first.head) as Comparable<Object?>;
    final b = eval(env, (first.tail as Cons).head);
    return a.compareTo(b) <= 0;
  }

  static bool _equal(Environment env, Cons? args) {
    final first = args as Cons;
    final a = eval(env, first.head);
    final b = eval(env, (first.tail as Cons).head);
    return a == b;
  }

  static bool _notEqual(Environment env, Cons? args) {
    final first = args as Cons;
    final a = eval(env, first.head);
    final b = eval(env, (first.tail as Cons).head);
    return a != b;
  }

  static bool _larger(Environment env, Cons? args) {
    final first = args as Cons;
    final a = eval(env, first.head) as Comparable<Object?>;
    final b = eval(env, (first.tail as Cons).head);
    return a.compareTo(b) > 0;
  }

  static bool _largerOrEqual(Environment env, Cons? args) {
    final first = args as Cons;
    final a = eval(env, first.head) as Comparable<Object?>;
    final b = eval(env, (first.tail as Cons).head);
    return a.compareTo(b) >= 0;
  }

  static Cons _cons(Environment env, Cons? args) {
    final first = args as Cons;
    final head = eval(env, first.head);
    final tail = eval(env, (first.tail as Cons).head);
    return Cons(head, tail);
  }

  static Object? _car(Environment env, Cons? args) {
    final cons = eval(env, (args as Cons).head);
    return cons is Cons ? cons.head : null;
  }

  static Object? _carSet(Environment env, Cons? args) {
    final first = args as Cons;
    final cons = eval(env, first.head);
    if (cons is Cons) {
      cons.car = eval(env, (first.tail as Cons).head);
    }
    return cons;
  }

  static Object? _cdr(Environment env, Cons? args) {
    final cons = eval(env, (args as Cons).head);
    return cons is Cons ? cons.cdr : null;
  }

  static Object? _cdrSet(Environment env, Cons? args) {
    final first = args as Cons;
    final cons = eval(env, first.head);
    if (cons is Cons) {
      cons.cdr = eval(env, (first.tail as Cons).head);
    }
    return cons;
  }
}
