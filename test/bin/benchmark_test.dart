@TestOn('vm')
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

import '../../bin/benchmark/benchmark.dart' as benchmark_cli;
import '../../bin/benchmark/utils/runner.dart' as runner;
import 'utils.dart';

void main() {
  group('benchmark ArgParser configuration', () {
    final parser = benchmark_cli.arguments;

    test('defines required flags and options', () {
      check(parser.options.containsKey('help')).isTrue;
      check(parser.options.containsKey('verify')).isTrue;
      check(parser.options.containsKey('benchmark')).isTrue;
      check(parser.options.containsKey('stderr')).isTrue;
      check(parser.options.containsKey('confidence')).isTrue;
      check(parser.options.containsKey('filter')).isTrue;
      check(parser.options.containsKey('exact')).isTrue;
      check(parser.options.containsKey('separator')).isTrue;
      check(parser.options.containsKey('human')).isTrue;
    });

    test('parses options and sets runner properties via callbacks', () {
      parser.parse([
        '--no-benchmark',
        '--no-verify',
        '--stderr',
        '--confidence',
        '--filter=json',
        '--exact',
        '--separator=,',
        '--no-human',
      ]);

      check(runner.optionBenchmark).isFalse;
      check(runner.optionVerification).isFalse;
      check(runner.optionPrintStandardError).isTrue;
      check(runner.optionPrintConfidenceIntervals).isTrue;
      check(runner.optionFilter).equals('json');
      check(runner.optionExact).isTrue;
      check(runner.optionSeparator).equals(',');
      check(runner.optionHumanReadable).isFalse;

      // Restore defaults
      runner.optionBenchmark = true;
      runner.optionVerification = true;
      runner.optionPrintStandardError = false;
      runner.optionPrintConfidenceIntervals = false;
      runner.optionFilter = null;
      runner.optionExact = false;
      runner.optionSeparator = '\t';
      runner.optionHumanReadable = true;
    });
  });

  group('CLI execution', () {
    test('prints usage and exits with 1 on --help', () async {
      final res = await Process.run(dartExecutable, [
        'bin/benchmark/benchmark.dart',
        '--help',
      ]);
      check(res.exitCode).equals(1);
      check(res.stdout.toString()).contains('-h, --[no-]help');
      check(res.stdout.toString()).contains('-v, --[no-]verify');
    });

    test('exits with 1 on unexpected positional argument', () async {
      final res = await Process.run(dartExecutable, [
        'bin/benchmark/benchmark.dart',
        'unexpected_arg',
      ]);
      check(res.exitCode).equals(1);
      check(res.stdout.toString()).contains('show the help text');
    });

    test(
      'runs verification mode quickly with --no-benchmark --filter json',
      () async {
        final res = await Process.run(dartExecutable, [
          'bin/benchmark/benchmark.dart',
          '--no-benchmark',
          '--filter',
          'json',
        ]);
        check(res.exitCode).equals(0);
        check(res.stdout.toString()).contains('OK');
      },
    );

    test(
      'runs verification mode quickly with --no-benchmark --filter char',
      () async {
        final res = await Process.run(dartExecutable, [
          'bin/benchmark/benchmark.dart',
          '--no-benchmark',
          '--filter',
          'char',
        ]);
        check(res.exitCode).equals(0);
        check(res.stdout.toString()).contains('OK');
      },
    );

    test(
      'runs verification mode cleanly with --no-benchmark --filter example',
      () async {
        final res = await Process.run(dartExecutable, [
          'bin/benchmark/benchmark.dart',
          '--no-benchmark',
          '--filter',
          'example',
        ]);
        check(res.exitCode).equals(0);
        final output = res.stdout.toString();
        check(output).contains('example - math\tOK');
        final lines = output
            .split('\n')
            .where((line) => line.trim().isNotEmpty)
            .toList();
        check(lines).isNotEmpty;
        for (final line in lines) {
          check(line).endsWith('\tOK');
        }
      },
    );
    test(
      'runs exact match with --no-benchmark --exact --filter "action - cast"',
      () async {
        final res = await Process.run(dartExecutable, [
          'bin/benchmark/benchmark.dart',
          '--no-benchmark',
          '--exact',
          '--filter',
          'action - cast',
        ]);
        check(res.exitCode).equals(0);
        final lines = res.stdout
            .toString()
            .split('\n')
            .where((line) => line.trim().isNotEmpty)
            .toList();
        check(lines).deepEquals(['action - cast\tOK']);
      },
    );
  });
}
