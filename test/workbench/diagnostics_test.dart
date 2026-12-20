import 'package:checks/checks.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('Profiler, Backtracking, Progress & Collapsible Trace', () {
    test('collects profile(), progress(), and hierarchical traceTree', () {
      final model = parsePeg('''
        start <- expr eof
        expr <- term (('+' / '-') term)*
        term <- digit+
      ''');
      final compiled = compileGrammar(model);
      final result = runPlayground(compiled, '12+34-5');
      check(result.succeeded).isTrue;

      // Collapsible trace tree is top-down with nested children.
      check(result.traceTree).length.equals(1);
      final root = result.traceTree.first;
      check(root.label).equals('start');
      check(root.succeeded).isTrue;
      check(root.children).isNotEmpty;
      check(root.children.first.label).equals('expr');
      check(root.children.first.children).isNotEmpty;

      // Profile entries capture rule counts and timings.
      check(result.profileEntries).isNotEmpty;
      final termProfile = result.profileEntries
          .where((e) => e.label == 'term')
          .firstOrNull;
      check(termProfile).isNotNull();
      check(termProfile!.count).equals(3);
      check(termProfile.successCount).equals(3);
      check(termProfile.failureCount).equals(0);

      // Progress entries record forward steps.
      check(result.progressEntries).isNotEmpty;
      check(result.positionHits).length.equals('12+34-5'.length + 1);
      // Zero backtracking means no position should exceed 1 hit.
      check(result.positionHits.every((h) => h <= 1)).isTrue;
    });

    test(
      'labeledOnlyTrace: false excludes synthetic ContinuationParser wrappers',
      () {
        final model = parsePeg('''
          start <- num '+' num eof
          num <- digit+
        ''');
        final compiled = compileGrammar(model);
        final result = runPlayground(
          compiled,
          '12+34',
          labeledOnlyTrace: false,
        );
        check(result.succeeded).isTrue;
        check(result.traceEntries).isNotEmpty;
        check(result.traceEntries.any((e) => e.label.contains('Continuation')))
            .isFalse;
        check(
          result.profileEntries.any((e) => e.label.contains('Continuation')),
        ).isFalse;
        check(
          result.progressEntries.any((e) => e.label.contains('Continuation')),
        ).isFalse;
      },
    );

    test('detects redundant backtracking hotspots via backtrack()', () {
      // Classic unfactored prefix causing redundant re-parsing of `atom`.
      final model = parsePeg('''
        start <- (a / b) eof
        a <- atom '!'
        b <- atom '?'
        atom <- word+
      ''');
      final compiled = compileGrammar(model);
      final result = runPlayground(compiled, 'hello?');
      check(result.succeeded).isTrue;
      check(result.backtrackEntries).isNotEmpty;

      final atomBt = result.backtrackEntries
          .where((e) => e.label == 'atom')
          .firstOrNull;
      check(atomBt).isNotNull();
      check(atomBt!.count).equals(2);
      check(atomBt.duplicateCount).equals(1);
      check(atomBt.worstPosition).equals(0);
      check(result.positionHits[0]).isGreaterThan(1);

      // Progress SVG should contain a red backtrack segment.
      final svg = renderProgressChartSvg(
        result.progressEntries,
        inputLength: 'hello?'.length,
      );
      check(svg).contains('<svg');
      check(svg).contains('pg-seg-back');
    });
  });

  group('SVG & Heatmap renderers', () {
    test('renderProgressChartSvg handles empty and large sequences', () {
      check(renderProgressChartSvg(const [], inputLength: 0))
          .contains('No progress events');

      final many = [
        for (var i = 0; i < 600; i++)
          ProgressEntry(step: i, position: i % 20, label: 'r', isRule: true),
      ];
      final svg = renderProgressChartSvg(many, inputLength: 20);
      check(svg).contains('<svg');
      check(svg).contains('data-rule="r"');
      check(svg).contains('pg-seg-fwd');
      check(svg).contains('pg-seg-back');
    });

    test('renderBacktrackHeatmapHtml preserves exact characters', () {
      const input = 'a<b&c>d';
      const hits = [1, 2, 5, 1, 9, 3, 1, 0];
      final html = renderBacktrackHeatmapHtml(input, hits);
      check(html).contains('wb-heat-');
      final stripped = html
          .replaceAll(RegExp('<[^>]+>'), '')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&amp;', '&');
      check(stripped).equals(input);
    });
  });
}
