import 'package:petitparser_examples/src/workbench/abnf_importer.dart'
    deferred as abnf_importer;
import 'package:petitparser_examples/src/workbench/antlr_importer.dart'
    deferred as antlr_importer;
import 'package:petitparser_examples/src/workbench/dart_exporter.dart';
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

final _pegHeaderPattern = RegExp(
  r'^\s*(?:grammar\s+(?:[A-Za-z_][A-Za-z0-9_-]*\s*)?\(|grammar\s+[A-Za-z_][A-Za-z0-9_-]*\s*(?:$|//|/\*)|header\s*\{|member\s*\{)',
  multiLine: true,
);
final _dartMixinPattern = RegExp(r'\bmixin\s+\w+\s+on\b');
final _antlrHeaderPattern = RegExp(
  r'^\s*(?:lexer\s+|parser\s+)?grammar\s+\w+\s*;',
  multiLine: true,
);
final _abnfNumValPattern = RegExp(r'%[xdbXB][0-9A-Fa-f]+');
final _abnfCommentPattern = RegExp(r'^\s*;', multiLine: true);
final _antlrRulePattern = RegExp(
  r'^\s*(?:fragment\s+)?[a-zA-Z_]\w*\s*:',
  multiLine: true,
);

/// Auto-detects the input grammar format (`'json'`, `'peg'`, `'dart'`,
/// `'antlr'`, or `'abnf'`).
///
/// Recognizes v1 PEG files containing Dart `header { ... }` / `member { ... }`
/// blocks or `grammar Name(lang)` headers before checking raw Dart patterns.
String detectImportFormat(String source) {
  final trimmed = source.trimLeft();
  if (trimmed.startsWith('{') && trimmed.contains('"rules"')) {
    return 'json';
  }
  if (_pegHeaderPattern.hasMatch(source)) {
    return 'peg';
  }
  if (source.contains('extends GrammarDefinition') ||
      _dartMixinPattern.hasMatch(source) ||
      source.contains('Parser<') ||
      source.contains('ExpressionBuilder') ||
      source.contains('ref0(')) {
    return 'dart';
  }
  if (_antlrHeaderPattern.hasMatch(source)) {
    return 'antlr';
  }
  if (source.contains('=/') ||
      _abnfNumValPattern.hasMatch(source) ||
      _abnfCommentPattern.hasMatch(source)) {
    return 'abnf';
  }
  if (_antlrRulePattern.hasMatch(source) && source.contains(';')) {
    return 'antlr';
  }
  return 'peg';
}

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

/// Exports [targetModel] asynchronously, loading Java/Kotlin exporters via
/// `deferred as` code splitting on demand.
Future<String> exportGrammarAsync({
  required String kind,
  required GrammarModel model,
  required GrammarModel targetModel,
  required DependencyGraphModel depGraph,
  required bool includeActions,
  bool useOptimized = false,
  required String Function() currentRailroadSvg,
}) async {
  switch (kind) {
    case 'dart':
      return exportDartGrammar(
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
      return encodeGrammarJson(model);
    case 'svg':
      return currentRailroadSvg();
    case 'dot':
      return exportDependencyDot(depGraph);
    case 'mermaid':
      return exportDependencyMermaid(depGraph);
    default:
      return '';
  }
}
