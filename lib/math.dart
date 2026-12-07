/// Mathematical expression parser, AST models, and evaluation engine.
///
/// For example:
///
/// ```dart
/// final result = mathParser.parse('1 + 2 * 3');
/// final value = result.value.eval({});
/// print(value);  // 7
/// ```
library;

export 'src/math/ast.dart';
export 'src/math/common.dart';
export 'src/math/parser.dart';
