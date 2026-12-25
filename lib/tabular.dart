/// A configurable parser definition for CSV, TSV, and other delimited text formats.
///
/// For example:
///
/// ```dart
/// final parser = TabularDefinition.csv().build();
/// final result = parser.parse('a,b,c\n1,2,3');
/// print(result.value); // [[a, b, c], [1, 2, 3]]
/// ```
library;

export 'src/tabular/definition.dart';
