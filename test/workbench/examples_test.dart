@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:checks/checks.dart';
import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('Curated workbench JSON examples', () {
    final examplesDir = Directory('web/workbench/examples');
    final jsonFiles =
        examplesDir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.json'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));

    final presetsSource = File('web/workbench/presets.dart').readAsStringSync();
    final catalogRuleCounts = <String, int>{
      for (final m in RegExp(
        r"id:\s*'([a-z0-9_-]+)'[\s\S]*?ruleCount:\s*(\d+)",
      ).allMatches(presetsSource))
        m.group(1)!: int.parse(m.group(2)!),
    };

    test(
      'match the presets.dart catalog with no missing or orphaned files',
      () {
        check(jsonFiles).isNotEmpty;
        final fileIds = {
          for (final f in jsonFiles)
            f.uri.pathSegments.last.replaceFirst('.json', ''),
        };
        check(fileIds).deepEquals(catalogRuleCounts.keys.toSet());
      },
    );

    for (final file in jsonFiles) {
      final id = file.uri.pathSegments.last.replaceFirst('.json', '');
      test('"$id" is self-contained, bug-free, parses sample, and lays out fast', () {
        final decoded = jsonDecode(file.readAsStringSync());
        check(decoded).isA<Map<String, Object?>>();
        final map = decoded as Map<String, Object?>;
        final name = map['name'];
        final grammar = map['grammar'];
        final input = map['input'];
        check(name).isA<String>().isNotEmpty;
        check(grammar).isA<String>().isNotEmpty;
        check(input).isA<String>().isNotEmpty;

        final grammarText = grammar as String;
        final inputText = input as String;

        // No external file references or invisible/control chars (e.g. raw BOM).
        check(grammarText.contains("import '")).isFalse;
        check(grammarText.contains('import "')).isFalse;
        check(grammarText.contains('\uFEFF')).isFalse;

        final model = parsePeg(grammarText, name: name as String);
        check(model.rules).isNotEmpty;
        check(
          model.rules.length,
          because: '$id catalog ruleCount in presets.dart must stay accurate',
        ).equals(catalogRuleCounts[id]!);

        final compiled = compileGrammar(model);
        check(compiled.diagnostics).isEmpty;
        final errors = compiled.lintIssues
            .where((i) => i.type == LinterType.error)
            .toList();
        final warnings = compiled.lintIssues
            .where((i) => i.type == LinterType.warning)
            .toList();
        check(errors, because: '$id must have 0 lint errors').isEmpty;
        check(warnings, because: '$id must have 0 lint warnings').isEmpty;

        final depGraph = buildDependencyGraph(model);
        check(depGraph.undefinedRules).isEmpty;
        check(depGraph.unreachableRules).isEmpty;

        // Sample input parses cleanly end-to-end.
        final parsed = compiled.parser.parse(inputText);
        check(
          parsed,
          because:
              '$id sample failed: ${parsed is Failure ? '${parsed.message} at ${parsed.toPositionString()}' : ''}',
        ).isA<Success>();

        // Curated testCases suite has valid + invalid cases and all match.
        final rawTestCases = map['testCases'];
        check(
          rawTestCases,
          because: '$id must ship testCases',
        ).isA<List<Object?>>();
        final testCases = rawTestCases as List<Object?>;
        check(
          testCases.length,
          because: '$id needs >= 2 testCases',
        ).isGreaterOrEqual(2);
        var hasPositive = false;
        var hasNegative = false;
        for (final rawCase in testCases) {
          final tc = rawCase as Map<String, Object?>;
          final tcName = tc['name'] as String;
          final tcInput = tc['input'] as String;
          final shouldPass = tc['shouldPass'] as bool? ?? true;
          final tcRule = tc['ruleName'] as String?;
          if (shouldPass) {
            hasPositive = true;
          } else {
            hasNegative = true;
          }
          final targetParser = tcRule != null
              ? (compiled.rules[tcRule] ?? compiled.parser)
              : compiled.parser;
          final tcResult = targetParser.parse(tcInput);
          check(
            tcResult is Success,
            because:
                '$id testCase "$tcName" expected shouldPass=$shouldPass, got $tcResult',
          ).equals(shouldPass);
        }
        check(hasPositive, because: '$id needs a positive test case').isTrue;
        check(hasNegative, because: '$id needs a negative test case').isTrue;

        // Dependency graph renders fast across all layouts.
        for (final layout in DependencyLayoutKind.values) {
          final sw = Stopwatch()..start();
          final svg = renderDependencyGraphSvg(depGraph, layout: layout);
          sw.stop();
          check(svg).contains('<svg');
          check(
            sw.elapsedMilliseconds,
            because: '$id (${layout.name}) must not hang',
          ).isLessThan(2000);
        }
      });
    }

    test('Python repository grammar lays out dependencies without hanging', () {
      final files = Directory('lib/src/python')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart') && f.path.contains('grammar'))
          .map((f) => f.readAsStringSync())
          .toList();
      final model = importDartGrammarFiles(files);
      final depGraph = buildDependencyGraph(model);
      check(depGraph.graph.vertices.length).isGreaterThan(150);

      for (final layout in DependencyLayoutKind.values) {
        final sw = Stopwatch()..start();
        final svg = renderDependencyGraphSvg(depGraph, layout: layout);
        sw.stop();
        check(svg).contains('<svg');
        check(
          sw.elapsedMilliseconds,
          because: 'Python (${layout.name}) must not hang',
        ).isLessThan(2000);
      }
    });

    test('dart.json compiles and optimizes quickly and pascal.json generates verified examples', () {
      final dartMap = jsonDecode(
        File('web/workbench/examples/dart.json').readAsStringSync(),
      ) as Map<String, Object?>;
      final dartModel = parsePeg(
        dartMap['grammar'] as String,
        name: dartMap['name'] as String,
      );
      final swCompile = Stopwatch()..start();
      final dartCompiled = compileGrammar(dartModel);
      swCompile.stop();
      check(
        swCompile.elapsedMilliseconds,
        because: 'compileGrammar(dart.json) must keep info lints lazy',
      ).isLessThan(500);
      check(dartCompiled.hasComputedInfoLints).isFalse;

      final swOpt = Stopwatch()..start();
      final dartOpt = optimizeGrammar(dartCompiled);
      swOpt.stop();
      check(
        swOpt.elapsedMilliseconds,
        because: 'optimizeGrammar(dart.json) must use bucketed dedup',
      ).isLessThan(1000);
      check(dartOpt.afterNodeCount).isLessThan(dartOpt.beforeNodeCount);

      final pascalMap = jsonDecode(
        File('web/workbench/examples/pascal.json').readAsStringSync(),
      ) as Map<String, Object?>;
      final pascalCompiled = compileGrammar(
        parsePeg(
          pascalMap['grammar'] as String,
          name: pascalMap['name'] as String,
        ),
      );
      final examples = generateExamples(pascalCompiled, count: 5, seed: 42);
      final verified = examples.where((e) => e.verified).length;
      check(
        verified,
        because: 'pascal.json should generate verified examples',
      ).isGreaterOrEqual(4);
    });
  });
}
