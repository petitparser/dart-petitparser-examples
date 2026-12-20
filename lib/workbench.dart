/// Interactive grammar workbench inspired by the original PetitParser Browser
/// (*Practical Dynamic Grammars for Dynamic Languages*, Renggli et al., 2010).
///
/// Provides a canonical [GrammarModel] intermediate representation linking:
/// - PEG/EBNF parsing ([parsePeg], [PegGrammarDefinition]) and printing
///   ([printPeg]),
/// - Dart `GrammarDefinition` import ([importDartGrammar], powered by
///   `lib/dart.dart`) and export ([exportDartGrammar]),
/// - Live `Parser` graph decompilation ([decompileParser]),
/// - Static analysis, linting, and step-bounded playground execution with
///   `trace()` and `diagnose()` ([compileGrammar], [runPlayground]),
/// - Standalone SVG railroad diagrams ([renderRuleRailroadSvg],
///   [renderGrammarRailroadSvg]), and
/// - Rule dependency graphs and DOT/Mermaid export ([buildDependencyGraph],
///   [renderDependencyGraphSvg], [exportDependencyDot],
///   [exportDependencyMermaid]).
///
/// For example:
///
/// ```dart
/// final model = parsePeg('start <- digit+ eof');
/// final compiled = compileGrammar(model);
/// final result = runPlayground(compiled, '1234');
/// print(result.succeeded); // true
/// ```
///
/// @docImport 'src/workbench/compiler.dart';
/// @docImport 'src/workbench/dart_exporter.dart';
/// @docImport 'src/workbench/dart_importer.dart';
/// @docImport 'src/workbench/decompiler.dart';
/// @docImport 'src/workbench/dependency_graph.dart';
/// @docImport 'src/workbench/model.dart';
/// @docImport 'src/workbench/peg/peg_grammar.dart';
/// @docImport 'src/workbench/peg/peg_highlighter.dart';
/// @docImport 'src/workbench/peg/peg_printer.dart';
/// @docImport 'src/workbench/railroad.dart';
library;

export 'src/workbench/compiler.dart';
export 'src/workbench/dart_exporter.dart';
export 'src/workbench/dart_importer.dart';
export 'src/workbench/decompiler.dart';
export 'src/workbench/dependency_graph.dart';
export 'src/workbench/model.dart';
export 'src/workbench/peg/peg_grammar.dart';
export 'src/workbench/peg/peg_highlighter.dart';
export 'src/workbench/peg/peg_printer.dart';
export 'src/workbench/railroad.dart';
