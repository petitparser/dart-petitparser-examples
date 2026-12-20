import 'package:checks/checks.dart';
import 'package:petitparser_examples/dart.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('exportDartGrammar', () {
    test('round-trips parsePeg -> exportDartGrammar -> parseDart -> importDartGrammar', () {
      const peg = '''
start <- expr eof
expr <- term ('+' term)*
term <- digit+@flatten@trim
''';
      final model = parsePeg(peg, name: 'Arith');
      final dartCode = exportDartGrammar(model);
      check(dartCode)
          .contains('class ArithDefinition extends GrammarDefinition<Object?>');

      // Must parse cleanly with lib/dart.dart.
      final unit = parseDart(dartCode);
      check(unit.declarations).isNotEmpty;

      // Must re-import and preserve the exact definition name without doubling.
      final reimported = importDartGrammar(dartCode);
      check(reimported.name).equals('ArithDefinition');
      check(reimported.definitionName?.resolveName('dart'))
          .equals('ArithDefinition');
      check(exportDartGrammar(reimported))
          .contains('class ArithDefinition extends GrammarDefinition<Object?>');

      final compiled = compileGrammar(reimported);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, '1 + 2').succeeded).isTrue;
    });

    test('synthesizes start() when absent and handles special escapes', () {
      const model = GrammarModel(
        name: '123-bad',
        rules: [
          GrammarRule(
            name: 'item',
            expression: SequenceExpr([
              StringLiteralExpr("a'\$\n", ignoreCase: true),
              CharClassExpr('a-z'),
              RepeatExpr(BuiltinCharExpr(BuiltinChar.word), 2, 4),
              LookaheadExpr(BuiltinCharExpr(BuiltinChar.eof), positive: false),
            ]),
          ),
        ],
      );
      final code = exportDartGrammar(model);
      check(code).contains('class G123badDefinition');
      check(code).contains('start() => ref0(item);');
      check(parseDart(code).declarations).isNotEmpty;
    });

    test(
      'sanitizes hyphenated & reserved rule names and toggles live actions',
      () {
        const model = GrammarModel(
          name: 'ActionDemo',
          defaultLanguage: 'dart',
          rules: [
            GrammarRule(
              name: 'sub-rule',
              type: TargetCode.single('int'),
              expression: SequenceExpr([
                ActionExpr(
                  BuiltinCharExpr(BuiltinChar.digit),
                  ActionKind.map,
                  TargetCode.single('int.parse'),
                ),
                RefExpr('class'),
              ]),
            ),
            GrammarRule(name: 'class', expression: StringLiteralExpr('cls')),
          ],
        );

        final withActions = exportDartGrammar(model, includeActions: true);
        check(withActions).contains('extends GrammarDefinition<int>');
        check(withActions).contains('Parser<int> sub_rule()');
        check(withActions).contains('.map(int.parse)');
        check(withActions).contains('class_rule()');
        check(parseDart(withActions).declarations).isNotEmpty;

        final withoutActions = exportDartGrammar(model, includeActions: false);
        check(withoutActions).contains('extends GrammarDefinition<Object?>');
        check(withoutActions).contains('Parser<Object?> sub_rule()');
        check(withoutActions.contains('.map(int.parse)')).isFalse;
        check(parseDart(withoutActions).declarations).isNotEmpty;
      },
    );

    test('emits headers, members, types, generics, comments, portable combinators, and all actions', () {
      const peg = r'''
// Calculator grammar
@name(dart: 'CalcDef', java: 'CalcJava')
@lang('dart')
@header('library calc;')
@header("import 'dart:math' as math;")
@header('int combine(String a, String b) => int.parse(a) + int.parse(b);')
@header(java: 'package ignored;')
@member('final int offset = 1;')
@member(java: 'int ignored = 0;')

// Start rule
@type('int')
start <- (position '(' sum ')' eof) @pick(2)

@generic('T')
@type('T')
wrap(@type('T') inner) <- ('[' inner ']') @pick(1)

@type('int')
sum <-
    /* addition */ (num '+' num) @map('(a, _, b) => a + b')
  / (digit digit) @map('combine', arity: 2)
  / (digit digit) @permute(1, 0) @map('(pair) => int.parse(pair.join())')

@type('int')
num <-
  digit+@flatten@trim
    @where('(s) => s.isNotEmpty', message: 'digits required')
    @map(dart: 'int.parse', java: 'Integer::parseInt')
    @cast('int')

list <- digit+ @castList('String')
flag <- 'ok' @constant('true')
cc <- digit @callCC('(continuation, context) => continuation(context)')
javaOnly <- digit @map(java: 'x -> x')
''';
      final model = parsePeg(peg);
      final code = exportDartGrammar(model);

      // Library directive precedes dart: imports, then package: imports, then helpers.
      final libIdx = code.indexOf('library calc;');
      final mathIdx = code.indexOf("import 'dart:math' as math;");
      final ppIdx = code.indexOf(
        "import 'package:petitparser/petitparser.dart';",
      );
      final helperIdx = code.indexOf('int combine(');
      check(libIdx).isGreaterOrEqual(0);
      check(mathIdx).isGreaterThan(libIdx);
      check(ppIdx).isGreaterThan(mathIdx);
      check(helperIdx).isGreaterThan(ppIdx);
      check(code.contains('package ignored')).isFalse;
      check(code.contains('int ignored')).isFalse;
      check(code.contains('x -> x')).isFalse;

      // Class header, doc comments, members, generics, and types.
      check(code).contains('/// Calculator grammar');
      check(code).contains('class CalcDef extends GrammarDefinition<int>');
      check(code).contains('  final int offset = 1;');
      check(code).contains('  /// Start rule');
      check(code).contains('Parser<T> wrap<T>(Parser<T> inner)');

      // Portable combinators and actions.
      check(code).contains('position()');
      check(code).contains('.toSequenceParser().pick(2)');
      check(code).contains('.toSequenceParser().permute(const [1, 0])');
      check(code).contains('/* addition */');
      check(code).contains('.map3((a, _, b) => a + b)');
      check(code).contains('.map2(combine)');
      check(code)
          .contains(".where((s) => s.isNotEmpty, message: 'digits required')");
      check(code).contains('.map(int.parse)');
      check(code).contains('.cast<int>()');
      check(code).contains('.castList<String>()');
      check(code).contains('.constant(true)');
      check(
        code,
      ).contains('.callCC((continuation, context) => continuation(context))');

      check(parseDart(code).declarations).isNotEmpty;
    });

    test('infers Dart lambda arity accurately for map vs map2..map9', () {
      check(inferDartLambdaArity('int.parse')).equals(1);
      check(inferDartLambdaArity('(x) => x')).equals(1);
      check(inferDartLambdaArity('(a, b) => a + b')).equals(2);
      check(inferDartLambdaArity('(String a, List<int> b, (int, int) c) => a'))
          .equals(3);
      check(inferDartLambdaArity('(a, b, c, d) { return a; }')).equals(4);
      check(inferDartLambdaArity('() => 0')).equals(1);
      check(inferDartLambdaArity('(a, {int b = 0}) => a')).equals(1);
      check(inferDartLambdaArity('([a, b]) => a')).equals(1);
      check(inferDartLambdaArity(r"(String a, [String b = r'\']) => a"))
          .equals(2);
    });

    test('unwraps CommentExpr inside PickExpr/PermuteExpr and collapses symmetric trim', () {
      const model = GrammarModel(
        rules: [
          GrammarRule(
            name: 'start',
            expression: SequenceExpr([
              PickExpr(
                CommentExpr(
                  SequenceExpr([
                    StringLiteralExpr('('),
                    BuiltinCharExpr(BuiltinChar.digit),
                    StringLiteralExpr(')'),
                  ]),
                  'wrapped',
                ),
                1,
              ),
              PermuteExpr(
                CommentExpr(
                  SequenceExpr([
                    BuiltinCharExpr(BuiltinChar.letter),
                    BuiltinCharExpr(BuiltinChar.digit),
                  ]),
                  'pair',
                ),
                [1, 0],
              ),
              ModifierExpr(
                StringLiteralExpr('x'),
                GrammarModifier.trim,
                before: RefExpr('ws'),
                after: RefExpr('ws'),
              ),
            ]),
          ),
          GrammarRule(name: 'ws', expression: StringLiteralExpr(' ')),
        ],
      );
      final code = exportDartGrammar(model);
      check(code).contains(
        "/* wrapped */ [char('('), digit(), char(')')].toSequenceParser().pick(1)",
      );
      check(code).contains(
        '/* pair */ [letter(), digit()].toSequenceParser().permute(const [1, 0])',
      );
      check(code).contains("char('x').trim(ref0(ws))");
      check(code.contains('.trim(ref0(ws), ref0(ws))')).isFalse;
    });

    test('preserves escaped character classes and asymmetric trim across Dart round-trip', () {
      final model = parsePeg(r'''
start <- line '\n' eof
line <- [^\r\n]+
ws <- [ \t]+
caret <- [\^]
rhs <- 'x'@trim(after: ws)
''', name: 'Escaped');

      final exported = exportDartGrammar(model);
      check(exported).contains(r"pattern('^\r\n')");
      check(exported).contains(r"pattern(' \t')");
      check(exported).contains("char('^')");
      check(exported).contains('.trim(null, ref0(ws))');

      final reimported = importDartGrammar(exported);
      final compiled = compileGrammar(reimported);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, 'hello world\n').succeeded).isTrue;
      check(runPlayground(compiled, 'hello\r\n').succeeded).isFalse;
      check(runPlayground(compiled, ' \t ', ruleName: 'ws').succeeded).isTrue;
      check(runPlayground(compiled, r'\t', ruleName: 'ws').succeeded).isFalse;
      check(runPlayground(compiled, '^', ruleName: 'caret').succeeded).isTrue;
      check(runPlayground(compiled, 'a', ruleName: 'caret').succeeded).isFalse;
    });

    test('propagates listSequence through castList, choices, modifiers, and skipped actions', () {
      const peg = r'''
@name('ListPropDart')
start <- castSeq / choicePick / trimPick / foreignPick
castSeq <- ('a' 'b')@castList(dart: 'String')
choicePick <- ('a' 'b' / 'c' 'd')@pick(1)
trimPick <- ('<' digit '>')@trim@pick(1)
foreignPick <- (('e' 'f')@map(kotlin: '{ a, b -> "$a$b" }'))@pick(0)
''';
      final code = exportDartGrammar(parsePeg(peg));
      check(code).contains(
        "[char('a'), char('b')].toSequenceParser().castList<String>()",
      );
      check(code).contains(
        "[[char('a'), char('b')].toSequenceParser(), [char('c'), char('d')].toSequenceParser()].toChoiceParser().pick(1)",
      );
      check(code).contains(
        "[char('<'), digit(), char('>')].toSequenceParser().trim().pick(1)",
      );
      check(code).contains("[char('e'), char('f')].toSequenceParser().pick(0)");
    });
  });
}
