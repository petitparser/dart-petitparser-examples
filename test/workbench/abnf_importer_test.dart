import 'package:checks/checks.dart';
import 'package:petitparser/reflection.dart';
import 'package:petitparser_examples/dart.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('AbnfGrammarDefinition', () {
    test('has zero linter issues', () {
      check(linter(AbnfGrammarDefinition().build())).isEmpty;
    });
  });

  group('importAbnfGrammar', () {
    test(
      'imports RFC 3339 date-time with Core Rules injection and exports Dart 3',
      () {
        const abnf = '''; RFC 3339 Date-Time
date-time      = full-date "T" full-time
full-date      = 4DIGIT "-" 2DIGIT "-" 2DIGIT
full-time      = 2DIGIT ":" 2DIGIT ":" 2DIGIT [ "." 1*DIGIT ] time-offset
time-offset    = "Z" / ("+" / "-") 2DIGIT ":" 2DIGIT
''';
        final model = importAbnfGrammar(abnf, name: 'Rfc3339');
        check(
          model.diagnostics.any((d) => d.severity == DiagnosticSeverity.error),
        ).isFalse;
        check(model.ruleByName('date-time')).isNotNull();
        check(model.ruleByName('DIGIT')).isNotNull();

        final compiled = compileGrammar(model);
        check(compiled.isSafeToRun).isTrue;
        check(runPlayground(compiled, '2026-12-20T14:32:09.25Z').succeeded)
            .isTrue;
        check(runPlayground(compiled, '2026-12-20t14:32:09+01:00').succeeded)
            .isTrue;
        check(runPlayground(compiled, 'not-a-date').succeeded).isFalse;

        final dartCode = exportDartGrammar(model);
        check(dartCode).contains('date_time');
        check(parseDart(dartCode).declarations).isNotEmpty;
      },
    );

    test('supports incremental =/, folded continuations, %x/%d/%b, %s/%i, and prose', () {
      const abnf = '''
token = %s"GET"
      / %i"post"
token =/ %x48.45.41.44
hex-byte = 2(%x30-39 / %x41-46)
dec-a = %d65
bin-bit = %b00110000-00110001
note = <free-form prose>
''';
      final model = importAbnfGrammar(abnf);
      check(
        model.diagnostics.any((d) => d.severity == DiagnosticSeverity.warning),
      ).isTrue;
      final compiled = compileGrammar(model);
      check(runPlayground(compiled, 'GET', ruleName: 'token').succeeded).isTrue;
      check(runPlayground(compiled, 'get', ruleName: 'token').succeeded)
          .isFalse;
      check(runPlayground(compiled, 'PoSt', ruleName: 'token').succeeded)
          .isTrue;
      check(runPlayground(compiled, 'HEAD', ruleName: 'token').succeeded)
          .isTrue;
      check(runPlayground(compiled, 'AF', ruleName: 'hex-byte').succeeded)
          .isTrue;
      check(runPlayground(compiled, 'A', ruleName: 'dec-a').succeeded).isTrue;
      check(runPlayground(compiled, '1', ruleName: 'bin-bit').succeeded).isTrue;
    });

    test('matches supplementary-plane Unicode ranges accurately without over-matching', () {
      const abnf = '''
narrow = %x10001-10005
cross = %x103FE-10402
spanning = %x103FF-10C01
inverted = %x50-40
''';
      final model = importAbnfGrammar(abnf);
      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;

      // %x10001-10005 must NOT over-match U+10000 or U+10006.
      check(
        runPlayground(
          compiled,
          String.fromCharCode(0x10000),
          ruleName: 'narrow',
        ).succeeded,
      ).isFalse;
      for (var cp = 0x10001; cp <= 0x10005; cp++) {
        check(
          runPlayground(
            compiled,
            String.fromCharCode(cp),
            ruleName: 'narrow',
          ).succeeded,
        ).isTrue;
      }
      check(
        runPlayground(
          compiled,
          String.fromCharCode(0x10006),
          ruleName: 'narrow',
        ).succeeded,
      ).isFalse;

      // %x103FE-10402 spans adjacent high surrogates (0xD800 -> 0xD801).
      check(
        runPlayground(
          compiled,
          String.fromCharCode(0x103FD),
          ruleName: 'cross',
        ).succeeded,
      ).isFalse;
      for (var cp = 0x103FE; cp <= 0x10402; cp++) {
        check(
          runPlayground(
            compiled,
            String.fromCharCode(cp),
            ruleName: 'cross',
          ).succeeded,
        ).isTrue;
      }
      check(
        runPlayground(
          compiled,
          String.fromCharCode(0x10403),
          ruleName: 'cross',
        ).succeeded,
      ).isFalse;

      // %x103FF-10C01 spans leading partial, full middle, and trailing partial.
      check(
        runPlayground(
          compiled,
          String.fromCharCode(0x103FE),
          ruleName: 'spanning',
        ).succeeded,
      ).isFalse;
      check(
        runPlayground(
          compiled,
          String.fromCharCode(0x103FF),
          ruleName: 'spanning',
        ).succeeded,
      ).isTrue;
      check(
        runPlayground(
          compiled,
          String.fromCharCode(0x10800),
          ruleName: 'spanning',
        ).succeeded,
      ).isTrue;
      check(
        runPlayground(
          compiled,
          String.fromCharCode(0x10C01),
          ruleName: 'spanning',
        ).succeeded,
      ).isTrue;
      check(
        runPlayground(
          compiled,
          String.fromCharCode(0x10C02),
          ruleName: 'spanning',
        ).succeeded,
      ).isFalse;

      // Inverted range fails cleanly.
      check(runPlayground(compiled, 'A', ruleName: 'inverted').succeeded)
          .isFalse;

      // Out-of-range Unicode numeric terminals fail cleanly without throwing.
      final outOfRange = importAbnfGrammar('''
bad-single = %x110000
bad-concat = %x41.110000
''');
      final badCompiled = compileGrammar(outOfRange);
      check(runPlayground(badCompiled, 'A', ruleName: 'bad-single').succeeded)
          .isFalse;
      check(runPlayground(badCompiled, 'A', ruleName: 'bad-concat').succeeded)
          .isFalse;
    });

    test('reports error on invalid ABNF syntax', () {
      final bad = importAbnfGrammar('=== invalid ===');
      check(bad.rules).isEmpty;
      check(bad.diagnostics.first.severity).equals(DiagnosticSeverity.error);
    });

    test('imports RFC-indented JSON ABNF (RFC 8259) with >0xFFFF Unicode ranges and exports Dart 3', () {
      const rfcJson = '''
   string = quotation-mark *char quotation-mark
   char = unescaped /
       escape (
           %x22 /          ; "    quotation mark  U+0022
           %x5C /          ; \\    reverse solidus U+005C
           %x2F /          ; /    solidus         U+002F
           %x62 /          ; b    backspace       U+0008
           %x66 /          ; f    form feed       U+000C
           %x6E /          ; n    line feed       U+000A
           %x72 /          ; r    carriage return U+000D
           %x74 /          ; t    tab             U+0009
           %x75 4HEXDIG )  ; uXXXX                U+XXXX
   escape = %x5C
   quotation-mark = %x22
   unescaped = %x20-21 / %x23-5B / %x5D-10FFFF
''';
      final model = importAbnfGrammar(rfcJson, name: 'Rfc8259String');
      check(
        model.diagnostics.where((d) => d.severity == DiagnosticSeverity.error),
      ).isEmpty;
      final compiled = compileGrammar(model);
      check(
        compiled.diagnostics.where(
          (d) => d.severity == DiagnosticSeverity.error,
        ),
      ).isEmpty;
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, r'"hello \u0041 🌍"').succeeded).isTrue;
      check(runPlayground(compiled, '"unterminated').succeeded).isFalse;

      final dartCode = exportDartGrammar(model);
      check(parseDart(dartCode).declarations).isNotEmpty;
      final reimported = importDartGrammar(dartCode);
      final recompiled = compileGrammar(reimported);
      check(runPlayground(recompiled, r'"ok \n 🌍"').succeeded).isTrue;
    });
  });
}
