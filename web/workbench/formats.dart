import 'package:petitparser_examples/src/workbench/abnf_importer.dart'
    deferred as abnf_importer;
import 'package:petitparser_examples/src/workbench/antlr_importer.dart'
    deferred as antlr_importer;
import 'package:petitparser_examples/src/workbench/dart_exporter.dart'
    deferred as dart_exporter;
import 'package:petitparser_examples/src/workbench/dart_importer.dart'
    deferred as dart_importer;
import 'package:petitparser_examples/src/workbench/dependency_graph.dart';
import 'package:petitparser_examples/src/workbench/java_exporter.dart'
    deferred as java_exporter;
import 'package:petitparser_examples/src/workbench/kotlin_exporter.dart'
    deferred as kotlin_exporter;
import 'package:petitparser_examples/src/workbench/model.dart';
import 'package:petitparser_examples/src/workbench/peg/peg_grammar.dart';
import 'package:petitparser_examples/src/workbench/peg/peg_printer.dart';

export 'helpers.dart' show detectImportFormat;

/// Imports a grammar asynchronously, loading heavy format importers via Dart
/// `deferred as` code splitting on first use.
Future<GrammarModel> importGrammarAsync({
  required String rawSource,
  required String format,
  List<String>? multiFileContents,
  String? abnfName,
}) async {
  switch (format) {
    case 'dart':
      await dart_importer.loadLibrary();
      if (multiFileContents != null && multiFileContents.length > 1) {
        return dart_importer.importDartGrammarFiles(multiFileContents);
      }
      return dart_importer.importDartGrammar(rawSource.trim());
    case 'abnf':
      await abnf_importer.loadLibrary();
      return abnf_importer.importAbnfGrammar(
        rawSource,
        name: abnfName ?? 'AbnfGrammar',
      );
    case 'antlr':
      await antlr_importer.loadLibrary();
      return antlr_importer.importAntlrGrammar(rawSource.trim());
    case 'json':
      return decodeGrammarJson(rawSource.trim());
    default:
      return parsePeg(rawSource.trim(), name: 'ImportedGrammar');
  }
}

/// Exports [targetModel] asynchronously, loading Dart/Java/Kotlin exporters via
/// `deferred as` code splitting on demand.
Future<String> exportGrammarAsync({
  required String kind,
  required GrammarModel model,
  required GrammarModel targetModel,
  required DependencyGraphModel depGraph,
  required bool includeActions,
  bool useOptimized = false,
  required String Function() currentRailroadSvg,
  String Function()? currentGraphSvg,
}) async {
  switch (kind) {
    case 'dart':
      await dart_exporter.loadLibrary();
      return dart_exporter.exportDartGrammar(
        targetModel,
        includeActions: includeActions,
        pruneUnusedPrivateMacros: useOptimized,
      );
    case 'java':
      await java_exporter.loadLibrary();
      return java_exporter.exportJavaGrammar(
        targetModel,
        includeActions: includeActions,
      );
    case 'kotlin':
      await kotlin_exporter.loadLibrary();
      return kotlin_exporter.exportKotlinGrammar(
        targetModel,
        includeActions: includeActions,
      );
    case 'peg':
      return printPeg(targetModel, includeActions: includeActions);
    case 'json':
      return encodeGrammarJson(targetModel);
    case 'svg':
      return currentRailroadSvg();
    case 'deps-svg':
      return currentGraphSvg?.call() ?? '';
    case 'dot':
      return exportDependencyDot(depGraph);
    case 'mermaid':
      return exportDependencyMermaid(depGraph);
    default:
      return '';
  }
}
