import 'package:checks/checks.dart';
import 'package:petitparser_examples/dart.dart';
import 'package:petitparser_examples/src/workbench/dart_exporter.dart'
    show inferDartLambdaArity;
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('exportDartGrammar', () {
    test('round-trips parsePeg -> exportDartGrammar -> parseDart -> importDartGrammar', () {
      const peg = '''
start = expr eof
expr = term ('+' term)*
term = digit+.flatten().trim()
''';
      final model = parsePeg(peg, name: 'Arith');
      final dartCode = exportDartGrammar(model);
      check(dartCode)
          .contains('class ArithDefinition extends GrammarDefinition<Object?>');

      final unit = parseDart(dartCode);
      check(unit.declarations).isNotEmpty;

      final reimported = importDartGrammar(dartCode);
      check(reimported.name).equals('ArithDefinition');
      check(reimported.definitionName).equals('ArithDefinition');
      check(exportDartGrammar(reimported))
          .contains('class ArithDefinition extends GrammarDefinition<Object?>');

      final compiled = compileGrammar(reimported);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, '1 + 2').succeeded).isTrue;
    });

    test('synthesizes start(), handles special escapes, char ignoreCase, and >9 args', () {
      final model = GrammarModel(
        name: '123-bad',
        rules: [
          const GrammarRule(
            name: 'item',
            expression: SequenceExpr([
              StringLiteralExpr("a'\$\n", ignoreCase: true),
              StringLiteralExpr('z', ignoreCase: true),
              CharClassExpr('a-z'),
              RepeatExpr(BuiltinCharExpr(BuiltinChar.word), 2, 4),
              RepeatExpr(
                BuiltinCharExpr(BuiltinChar.digit),
                1,
                null,
                asString: true,
                message: 'digits',
              ),
              LookaheadExpr(BuiltinCharExpr(BuiltinChar.eof), positive: false),
              RefExpr(
                'many',
                arguments: [
                  StringLiteralExpr('1'),
                  StringLiteralExpr('2'),
                  StringLiteralExpr('3'),
                  StringLiteralExpr('4'),
                  StringLiteralExpr('5'),
                  StringLiteralExpr('6'),
                  StringLiteralExpr('7'),
                  StringLiteralExpr('8'),
                  StringLiteralExpr('9'),
                  StringLiteralExpr('0'),
                ],
              ),
            ]),
          ),
          GrammarRule(
            name: 'many',
            parameters: [for (var i = 1; i <= 10; i++) GrammarParameter('p$i')],
            expression: const RefExpr('p1'),
          ),
        ],
      );
      final code = exportDartGrammar(model);
      check(code).contains('class G123badDefinition');
      check(code).contains('start() => ref0(item);');
      check(code).contains("char('z', ignoreCase: true)");
      check(code).contains("digit().plusString(message: 'digits')");
      check(code).contains('ref0(() => many(');
      check(parseDart(code).declarations).isNotEmpty;
    });

    test(
      'sanitizes hyphenated & reserved rule names and toggles live actions',
      () {
        final model = GrammarModel(
          name: 'ActionDemo',
          language: 'dart',
          rules: const [
            GrammarRule(
              name: 'sub-rule',
              type: 'int',
              expression: SequenceExpr([
                ActionExpr(
                  BuiltinCharExpr(BuiltinChar.digit),
                  ActionKind.map,
                  'int.parse',
                ),
                RefExpr('class'),
              ]),
            ),
            GrammarRule(name: 'class', expression: StringLiteralExpr('cls')),
          ],
        );

        final withActions = exportDartGrammar(model, includeActions: true);
        check(withActions).contains('extends GrammarDefinition<int>');
        check(withActions).contains('Parser<int> subRule()');
        check(withActions).contains('.map(int.parse)');
        check(withActions).contains('class_rule()');
        check(parseDart(withActions).declarations).isNotEmpty;

        final withoutActions = exportDartGrammar(model, includeActions: false);
        check(withoutActions).contains('extends GrammarDefinition<Object?>');
        check(withoutActions).contains('Parser<Object?> subRule()');
        check(withoutActions.contains('.map(int.parse)')).isFalse;
        check(parseDart(withoutActions).declarations).isNotEmpty;
      },
    );

    test(
      'emits foreign-language headers, members, and actions as clean comments',
      () {
        final model = parsePeg('''
grammar KtCalc(kotlin)

header {
  package demo
  import kotlin.math.abs
}

member {
  val offset = 1
}

start: Int = digit+.flatten().map { it.toInt() }
''');
        final dartCode = exportDartGrammar(model);
        check(dartCode).contains('extends GrammarDefinition<Object?>');
        check(dartCode).contains('// kotlin header:');
        check(dartCode).contains('// package demo');
        check(dartCode).contains('// kotlin member:');
        check(dartCode).contains('// val offset = 1');
        check(dartCode).contains('/* kotlin .map { it.toInt() } */');
        check(parseDart(dartCode).declarations).isNotEmpty;
      },
    );

    test('emits headers, members, types, generics, comments, portable combinators, and all actions', () {
      const peg = r'''
// Calculator grammar
grammar CalcDef(dart)

header {
  library calc;
  import 'dart:math' as math;
  int combine(String a, String b) => int.parse(a) + int.parse(b);
}

member {
  final int offset = 1;
}

// Start rule
start: int = (position '(' sum ')' eof).pick(2)

wrap<T>(inner: T): T = ('[' inner ']').pick(1)

sum: int =
    /* addition */ (num '+' num).map { (a, _, b) => a + b }
  / (digit digit).map({ combine }, arity: 2)
  / (digit digit).permute(1, 0).map { (pair) => int.parse(pair.join()) }

num: int =
  digit+.flatten().trim()
    .where({ (s) => s.isNotEmpty }, message: 'digits required')
    .map { int.parse }
    .cast<int>()

list = digit+.castList<String>()
flag = 'ok'.constant { true }
cc = digit.callCC { (continuation, context) => continuation(context) }
''';
      final model = parsePeg(peg);
      final code = exportDartGrammar(model);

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

      check(code).contains('/// Calculator grammar');
      check(code).contains('class CalcDef extends GrammarDefinition<int>');
      check(code).contains('  final int offset = 1;');
      check(code).contains('  /// Start rule');
      check(code).contains('Parser<T> wrap<T>(Parser<T> inner)');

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

    test('never emits .map2..map9 on List-producing parsers and preserves List sequences for List callbacks', () {
      const peg = r'''
grammar MapSafety(dart)
start = permMap / seq10Map / listCallback / recordCallback / destructureCallback
permMap = (digit digit).permute(1, 0).map({ fn }, arity: 2)
seq10Map = ('a' 'b' 'c' 'd' 'e' 'f' 'g' 'h' 'i' 'j').map({ fn }, arity: 2)
listCallback = ('(' digit ')').map { (values) => values[1] }
recordCallback = ('(' digit ')').map { (r) => r.$2 }
destructureCallback = ('(' digit ')').map { ((_, d, _)) => d }
''';
      final code = exportDartGrammar(parsePeg(peg));
      // PermuteExpr and >9 sequences produce List, NOT Record — must NOT emit .map2!
      check(code).contains(
        '[digit(), digit()].toSequenceParser().permute(const [1, 0]).map(fn)',
      );
      check(code).contains('.toSequenceParser().map(fn)');
      // 1-arg List callback gets List-producing sequence:
      check(code).contains(
        "[char('('), digit(), char(')')].toSequenceParser().map((values) => values[1])",
      );
      // Record callbacks keep seq3:
      check(code)
          .contains("seq3(char('('), digit(), char(')')).map((r) => r.\$2)");
      check(
        code,
      ).contains("seq3(char('('), digit(), char(')')).map(((_, d, _)) => d)");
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
      final model = GrammarModel(
        rules: const [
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
start = line '\n' eof
line = [^\r\n]+
ws = [ \t]+
caret = [\^]
rhs = 'x'.trim(after: ws)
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

    test('propagates listSequence through castList, choices, modifiers, and foreign actions', () {
      const peg = r'''
grammar ListPropDart(dart)
start = castSeq / choicePick / trimPick
castSeq = ('a' 'b').castList<String>()
choicePick = ('a' 'b' / 'c' 'd').pick(1)
trimPick = ('<' digit '>').trim().pick(1)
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
    });

    test('preserves List sequences for standalone .where and List-typed lambdas accessing nested record fields', () {
      const peg = r'''
grammar ListActionDart(dart)
start = whereList / listOfRecord
whereList = ('a' 'b').where { (v) => v[0] == 'a' }
listOfRecord = ('a' 'b').map { (List<Object?> v) => (v[0] as (String, String)).$1 }
''';
      final code = exportDartGrammar(parsePeg(peg));
      check(code).contains(
        "[char('a'), char('b')].toSequenceParser().where((v) => v[0] == 'a')",
      );
      check(code).contains(
        "[char('a'), char('b')].toSequenceParser().map((List<Object?> v) => (v[0] as (String, String)).\$1)",
      );
    });

    test('handles startRule conflict, duplicate params, header comments, underscore class, doc refs, castList, and pruning', () {
      const peg = r'''
grammar ___(dart)
header {
// leading comment before import
import 'dart:math';
/* block comment */
import 'dart:convert';
int helper() => 1;
}
// See [Box] and `inline [ok]` docs.
start = 'S'
entry = start
pair(a-b, a_b) = a-b a_b
untypedList = ('a' 'b')
picked = untypedList.pick(0)
_unusedMacro(x) = x
''';
      final parsed = parsePeg(peg).copyWith(startRule: 'entry');
      final code = exportDartGrammar(parsed, pruneUnusedPrivateMacros: true);
      check(code).contains("import 'dart:math';");
      check(code).contains("import 'dart:convert';");
      check(code).contains('class G___ extends GrammarDefinition<Object?>');
      check(code).contains('/// See \\[Box\\] and `inline [ok]` docs.');
      check(code).contains('Parser<Object?> start() => ref0(entry);');
      check(code).contains('Parser<Object?> start_2() =>');
      check(code).contains(
        'Parser<Object?> pair(Parser<Object?> aB, Parser<Object?> a_b)',
      );
      check(code).contains('ref0(untypedList).castList<Object?>().pick(0)');
      check(code.contains('_unusedMacro')).isFalse;
      check(parseDart(code).declarations).isNotEmpty;
    });

    test(
      'preserves block and line doc comments and escapes foreign actions',
      () {
        const peg = '''
grammar ForeignDart(java)
/* leading block comment */
start = 'a'.where({ true }, message: 'bad */ msg').constant { 1 }.callCC { x }
''';
        final code = exportDartGrammar(parsePeg(peg));
        check(code).contains('/* java .where');
        check(code).contains('bad * / msg');
        check(code).contains('/* java .constant');
        check(code).contains('/* java .callCC');
        check(code).contains('/// leading block comment');
        check(parseDart(code).declarations).isNotEmpty;
      },
    );

    test(
      'exports failureJoiner, optionalWith, timesSeparated, and trailing',
      () {
        const peg = '''
grammar IrExt(dart)
choice = ('ab' / 'ac').failureJoiner(selectFarthest)
opt = digit.optionalWith { '0' }
fixed = letter %{2} ','
list = (letter %+ ',').trailing()
start = choice / opt / fixed / list
''';
        final code = exportDartGrammar(parsePeg(peg));
        check(code).contains('toChoiceParser(failureJoiner: selectFarthest)');
        check(code).contains(".optionalWith('0')");
        check(code).contains(".timesSeparated(char(','), 2)");
        check(code).contains(
          ".plusSeparated(char(',')).skip(after: char(',').optional())",
        );
        check(parseDart(code).declarations).isNotEmpty;
      },
    );

    test('exports min-0 trailing separated safely without lone separator', () {
      const peg = '''
grammar TrailZero(dart)
list = (letter % ',').trailing()
zero = (letter %{0} ',').trailing()
start = list / zero
''';
      final code = exportDartGrammar(parsePeg(peg));
      check(code).contains(
        ".plusSeparated(char(',')).skip(after: char(',').optional()).optional()",
      );
      check(code).contains('epsilon()');
      check(parseDart(code).declarations).isNotEmpty;
    });
  });
}
