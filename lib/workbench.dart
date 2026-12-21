/// Interactive grammar workbench inspired by the original PetitParser Browser
/// (*Practical Dynamic Grammars for Dynamic Languages*, Renggli et al., 2010).
///
/// Provides a canonical [GrammarModel] intermediate representation linking:
/// - PEG/EBNF parsing ([parsePeg], [PegGrammarDefinition]), lexing ([lexPeg]),
///   syntax highlighting ([highlightPegHtml]), and printing
///   ([printPeg], [printPegRule]),
/// - Dart `GrammarDefinition` import ([importDartGrammar],
///   [importDartGrammarFiles], powered by `lib/dart.dart`) and code export to
///   Dart ([exportDartGrammar]), Java ([exportJavaGrammar]), and Kotlin
///   ([exportKotlinGrammar]),
/// - Grammar refactorings ([renameProduction], [renameProductionInPeg],
///   [inlineProduction], [removeUnusedProductions], [sortProductions]),
/// - RFC 5234 ABNF import ([importAbnfGrammar], [AbnfGrammarDefinition]),
/// - ANTLR4 (`.g4`) subset import ([importAntlrGrammar],
///   [AntlrGrammarDefinition]),
/// - JSON IR serialization ([encodeGrammarJson], [decodeGrammarJson]),
/// - Live `Parser` graph decompilation ([decompileParser]) and optimization
///   ([optimizeGrammar]),
/// - Seeded random example synthesis ([generateExample], [generateExamples]),
/// - Static analysis, linting, and step-bounded playground execution with
///   `trace()`, `diagnose()`, `profile()`, `backtrack()`, and `progress()`
///   ([compileGrammar], [runPlayground], [renderProgressChartSvg],
///   [renderBacktrackHeatmapHtml]),
/// - Standalone SVG railroad diagrams ([renderRuleRailroadSvg],
///   [renderGrammarRailroadSvg]), and
/// - Rule dependency graphs and DOT/Mermaid export ([buildDependencyGraph],
///   [renderDependencyGraphSvg], [exportDependencyDot],
///   [exportDependencyMermaid]).
///
/// For example:
///
/// ```dart
/// final model = parsePeg('start = digit+ eof');
/// final compiled = compileGrammar(model);
/// final result = runPlayground(compiled, '1234');
/// print(result.succeeded); // true
/// ```
///
/// @docImport 'src/workbench/abnf_importer.dart';
/// @docImport 'src/workbench/antlr_importer.dart';
/// @docImport 'src/workbench/compiler.dart';
/// @docImport 'src/workbench/dart_exporter.dart';
/// @docImport 'src/workbench/dart_importer.dart';
/// @docImport 'src/workbench/decompiler.dart';
/// @docImport 'src/workbench/dependency_graph.dart';
/// @docImport 'src/workbench/diagnostics.dart';
/// @docImport 'src/workbench/generator.dart';
/// @docImport 'src/workbench/java_exporter.dart';
/// @docImport 'src/workbench/kotlin_exporter.dart';
/// @docImport 'src/workbench/model.dart';
/// @docImport 'src/workbench/optimizer.dart';
/// @docImport 'src/workbench/peg/peg_grammar.dart';
/// @docImport 'src/workbench/peg/peg_highlighter.dart';
/// @docImport 'src/workbench/peg/peg_lexer.dart';
/// @docImport 'src/workbench/peg/peg_printer.dart';
/// @docImport 'src/workbench/railroad.dart';
/// @docImport 'src/workbench/refactorings.dart';
library;

export 'src/workbench/abnf_importer.dart';
export 'src/workbench/antlr_importer.dart';
export 'src/workbench/compiler.dart'
    hide
        ActionMarkerParser,
        CommentMarkerParser,
        WorkbenchOptionalDefaultParser,
        WorkbenchPermuteParser,
        WorkbenchPickParser,
        normalizeCharClassPattern,
        patternParser;
export 'src/workbench/dart_exporter.dart' hide inferDartLambdaArity;
export 'src/workbench/dart_importer.dart';
export 'src/workbench/decompiler.dart';
export 'src/workbench/dependency_graph.dart';
export 'src/workbench/diagnostics.dart';
export 'src/workbench/generator.dart';
export 'src/workbench/java_exporter.dart';
export 'src/workbench/kotlin_exporter.dart';
export 'src/workbench/model.dart';
export 'src/workbench/optimizer.dart';
export 'src/workbench/peg/peg_grammar.dart';
export 'src/workbench/peg/peg_highlighter.dart';
export 'src/workbench/peg/peg_lexer.dart'
    hide
        isBalancedCodeBlock,
        pegBuiltinNames,
        skipBalancedAngles,
        skipBalancedCodeBlock;
export 'src/workbench/peg/peg_navigation.dart';
export 'src/workbench/peg/peg_printer.dart' hide formatPegString;
export 'src/workbench/railroad.dart' hide railroadSvgStyles;
export 'src/workbench/refactorings.dart';
