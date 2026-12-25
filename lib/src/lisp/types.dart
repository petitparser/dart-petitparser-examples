import 'cons.dart';
import 'environment.dart';

/// Lambda function type in the Dart world.
typedef Lambda = Object? Function(Environment env, Cons? args);

/// Type of printer function to output text on the console.
typedef Printer = void Function(Object? object);
