import 'dart:io';

import 'package:checks/checks.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('exportKotlinGrammar', () {
    test('exports idiomatic Kotlin PetitParser GrammarDefinition', () {
      const peg = '''
start = expr eof
expr = term (('+' / '-') term)*
term = digit+.flatten().trim()
''';
      final model = parsePeg(peg, name: 'Arith');
      final code = exportKotlinGrammar(model);

      check(code)
          .contains('import org.petitparser.core.definition.GrammarDefinition');
      check(code).contains('import org.petitparser.core.definition.ref');
      check(code).contains('import org.petitparser.core.parser.Parser');
      check(code).contains('import org.petitparser.core.parser.combinator.seq');
      check(code).contains('import org.petitparser.core.parser.combinator.or');
      check(code).contains('import org.petitparser.core.parser.consumer.char');
      check(code).contains('import org.petitparser.core.parser.consumer.digit');
      check(code)
          .contains('import org.petitparser.core.parser.misc.endOfInput');
      check(code)
          .contains('class ArithDefinition : GrammarDefinition<Any?>() {');
      check(code).contains(
        'override fun start(): Parser<Any?> = seq(ref(::expr), endOfInput())',
      );
      check(code).contains(
        "val expr: Parser<Any?> by def { seq(ref(::term), seq(or(char('+'), char('-')), ref(::term)).star()) }",
      );
      check(code).contains(
        'val term: Parser<Any?> by def { digit().plus().flatten().trim() }',
      );
    });

    test('synthesizes start, handles keywords, escapes, and all AST nodes', () {
      final model = GrammarModel(
        name: '123-bad',
        docComment: 'Top-level KDoc',
        rules: const [
          GrammarRule(
            name: 'when',
            docComment: 'Sample rule',
            expression: SequenceExpr([
              StringLiteralExpr(
                r'a"$'
                '\n\t\\',
                ignoreCase: true,
              ),
              StringLiteralExpr('hello'),
              StringLiteralExpr("'"),
              CharClassExpr(r'^\r\n'),
              CharClassExpr(r'\^'),
              BuiltinCharExpr(BuiltinChar.any),
              BuiltinCharExpr(BuiltinChar.letter),
              BuiltinCharExpr(BuiltinChar.word),
              BuiltinCharExpr(BuiltinChar.whitespace),
              BuiltinCharExpr(BuiltinChar.uppercase),
              BuiltinCharExpr(BuiltinChar.lowercase),
              BuiltinCharExpr(BuiltinChar.newline),
              BuiltinCharExpr(BuiltinChar.epsilon),
              BuiltinCharExpr(BuiltinChar.position),
            ]),
          ),
          GrammarRule(
            name: 'repeats',
            expression: SequenceExpr([
              RepeatExpr(BuiltinCharExpr(BuiltinChar.digit), 2, 2),
              RepeatExpr(BuiltinCharExpr(BuiltinChar.digit), 2, 4),
              RepeatExpr(BuiltinCharExpr(BuiltinChar.digit), 2, null),
              RepeatExpr(
                BuiltinCharExpr(BuiltinChar.digit),
                1,
                null,
                asString: true,
                message: 'digits',
              ),
              RepeatExpr(
                BuiltinCharExpr(BuiltinChar.any),
                0,
                null,
                mode: RepeatMode.lazy,
                limit: StringLiteralExpr('*/'),
              ),
              RepeatExpr(
                BuiltinCharExpr(BuiltinChar.any),
                1,
                null,
                mode: RepeatMode.greedy,
                limit: StringLiteralExpr('!'),
              ),
              SeparatedExpr(
                BuiltinCharExpr(BuiltinChar.digit),
                StringLiteralExpr(','),
                min: 1,
              ),
              SeparatedExpr(
                BuiltinCharExpr(BuiltinChar.digit),
                StringLiteralExpr(','),
                min: 2,
                max: 5,
              ),
              OptionalExpr(StringLiteralExpr('-')),
              LookaheadExpr(
                BuiltinCharExpr(BuiltinChar.letter),
                positive: true,
              ),
              LookaheadExpr(BuiltinCharExpr(BuiltinChar.eof), positive: false),
              FailureExpr('oops'),
              PickExpr(
                SequenceExpr([
                  StringLiteralExpr('('),
                  BuiltinCharExpr(BuiltinChar.digit),
                  StringLiteralExpr(')'),
                ]),
                1,
              ),
              PermuteExpr(
                SequenceExpr([
                  BuiltinCharExpr(BuiltinChar.letter),
                  BuiltinCharExpr(BuiltinChar.digit),
                ]),
                [1, 0],
              ),
              CommentExpr(StringLiteralExpr('z'), 'inline note'),
            ]),
          ),
          GrammarRule(
            name: 'mods',
            expression: SequenceExpr([
              ModifierExpr(
                StringLiteralExpr('x'),
                GrammarModifier.trim,
                after: RefExpr('ws'),
              ),
              ModifierExpr(
                StringLiteralExpr('y'),
                GrammarModifier.skip,
                before: StringLiteralExpr('('),
                after: StringLiteralExpr(')'),
              ),
              ModifierExpr(
                BuiltinCharExpr(BuiltinChar.digit),
                GrammarModifier.flatten,
                message: 'num',
              ),
              ModifierExpr(
                BuiltinCharExpr(BuiltinChar.word),
                GrammarModifier.token,
              ),
              ModifierExpr(
                BuiltinCharExpr(BuiltinChar.word),
                GrammarModifier.end,
                message: 'eof',
              ),
              ModifierExpr(
                BuiltinCharExpr(BuiltinChar.word),
                GrammarModifier.label,
                label: 'lbl',
              ),
            ]),
          ),
          GrammarRule(name: 'ws', expression: StringLiteralExpr(' ')),
        ],
      );

      final code = exportKotlinGrammar(model);
      check(code).contains('* Top-level KDoc');
      check(code)
          .contains('class G123badDefinition : GrammarDefinition<Any?>() {');
      check(code)
          .contains('override fun start(): Parser<Any?> = ref(::whenRule)');
      check(code).contains('* Sample rule');
      check(code).contains('seqOf(');
      check(code).contains(r'string("a\"\$\n\t\\", ignoreCase = true)');
      check(code).contains('string("hello")');
      check(code).contains(r"char('\'')");
      check(code).contains(r'pattern("^\r\n")');
      check(code).contains("char('^')");
      check(code).contains('uppercase()');
      check(code).contains('lowercase()');
      check(code).contains('newline()');
      check(code).contains('epsilon()');
      check(code).contains('position()');
      check(code).contains('.times(2)');
      check(code).contains('.repeat(2, 4)');
      check(code).contains('.repeat(2, Int.MAX_VALUE)');
      check(code).contains('digit().plus().flatten("digits")');
      check(code).contains('.starLazy(string("*/"))');
      check(code).contains(".plusGreedy(char('!'))");
      check(code).contains(".plusSeparated(char(','))");
      check(code).contains(".repeatSeparated(char(','), 2, 5)");
      check(code).contains('.optional()');
      check(code).contains('.and()');
      check(code).contains('.not()');
      check(code).contains('failure<Nothing>("oops")');
      check(code).contains("seqOf(char('('), digit(), char(')')).pick(1)");
      check(code).contains('seqOf(letter(), digit()).permute(listOf(1, 0))');
      check(code).contains('/* inline note */');
      check(code).contains('.trim(right = ref(::ws))');
      check(code).contains(".skip(before = char('('), after = char(')'))");
      check(code).contains('.flatten("num")');
      check(code).contains('.token()');
      check(code).contains('.end("eof")');
      check(code).contains('.label("lbl")');
    });

    test('emits Kotlin types, actions, headers, members and comments out foreign-language code', () {
      final ktModel = GrammarModel(
        name: 'ParamDemo',
        definitionName: 'ParamKt',
        language: 'kotlin',
        headers: const ['package demo\nimport kotlin.math.abs'],
        members: const ['val scale = 2'],
        rules: const [
          GrammarRule(
            name: 'start',
            type: 'Int',
            expression: RefExpr(
              'fun',
              arguments: [BuiltinCharExpr(BuiltinChar.digit)],
            ),
          ),
          GrammarRule(
            name: 'fun',
            generic: 'T',
            type: 'T',
            parameters: [GrammarParameter('val', type: 'T')],
            expression: ActionExpr(
              SequenceExpr([
                StringLiteralExpr('('),
                RefExpr('val'),
                StringLiteralExpr(')'),
              ]),
              ActionKind.map,
              '{ (_, v, _) -> v }',
            ),
          ),
        ],
      );

      final withActions = exportKotlinGrammar(ktModel, includeActions: true);
      check(withActions).contains('package demo');
      check(withActions).contains('import kotlin.math.abs');
      check(withActions).contains('class ParamKt : GrammarDefinition<Int>()');
      check(withActions).contains('  val scale = 2');
      check(
        withActions,
      ).contains('override fun start(): Parser<Int> = ref(::funRule, digit())');
      check(withActions).contains(
        "fun <T> funRule(valRule: Parser<T>): Parser<T> = seq(char('('), valRule, char(')')).map { (_, v, _) -> v }",
      );

      final withoutActions = exportKotlinGrammar(
        ktModel,
        includeImports: false,
        includeActions: false,
      );
      check(withoutActions.contains('import ')).isFalse;
      check(withoutActions)
          .contains('class ParamKt : GrammarDefinition<Any?>()');
      check(withoutActions.contains('.map')).isFalse;
      check(withoutActions.contains('val scale = 2')).isFalse;

      // Foreign Dart model emits Dart headers/members/actions as clean comments.
      final dartModel = GrammarModel(
        name: 'DartSource',
        language: 'dart',
        headers: const ["import 'dart:math';"],
        members: const ['final int dartOnly = 1;'],
        rules: const [
          GrammarRule(
            name: 'start',
            type: 'int',
            expression: ActionExpr(
              BuiltinCharExpr(BuiltinChar.digit),
              ActionKind.map,
              'int.parse',
            ),
          ),
        ],
      );
      final commentedKt = exportKotlinGrammar(dartModel);
      check(commentedKt).contains('GrammarDefinition<Any?>()');
      check(commentedKt).contains('// dart header:');
      check(commentedKt).contains("// import 'dart:math';");
      check(commentedKt).contains('// dart member:');
      check(commentedKt).contains('// final int dartOnly = 1;');
      check(commentedKt).contains('/* dart .map { int.parse } */');
      check(commentedKt.contains('.map(int.parse)')).isFalse;
    });

    test('exports optimized Smalltalk grammar cleanly with Dart actions commented', () {
      final src = File('lib/src/smalltalk/parser.dart').readAsStringSync();
      final model = importDartGrammar(src);
      final compiled = compileGrammar(model);
      final opt = optimizeGrammar(compiled);
      final kotlin = exportKotlinGrammar(opt.optimizedModel);
      check(kotlin).contains(': GrammarDefinition<Any?>()');
      check(kotlin).contains('override fun start(): Parser<Any?>');
      check(kotlin).contains('/* dart ');
      // Live `.map(` must not be emitted outside block comments for Dart code.
      final withoutComments = kotlin.replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '');
      check(withoutComments.contains('.map(')).isFalse;

      final pureRecognizer = exportKotlinGrammar(
        opt.optimizedModel,
        includeActions: false,
      );
      check(pureRecognizer.contains('/* dart')).isFalse;
      check(pureRecognizer.contains('// dart')).isFalse;
      check(pureRecognizer.contains('.map(')).isFalse;
    }, testOn: 'vm');

    test('handles recursive start, underscore params, >9 args, KDoc, and Kotlin actions', () {
      final model = GrammarModel(
        name: 'Edge',
        language: 'kotlin',
        rules: const [
          GrammarRule(
            name: 'helper',
            parameters: [GrammarParameter('_'), GrammarParameter('__')],
            docComment: 'Contains */ terminator',
            expression: ActionExpr(
              SequenceExpr([RefExpr('_'), RefExpr('__')]),
              ActionKind.map,
              '::pair',
            ),
          ),
          GrammarRule(
            name: 'many',
            parameters: [
              GrammarParameter('p1'),
              GrammarParameter('p2'),
              GrammarParameter('p3'),
              GrammarParameter('p4'),
              GrammarParameter('p5'),
              GrammarParameter('p6'),
              GrammarParameter('p7'),
              GrammarParameter('p8'),
              GrammarParameter('p9'),
              GrammarParameter('p10'),
            ],
            expression: RefExpr('p1'),
          ),
          GrammarRule(
            name: 'start',
            expression: ChoiceExpr([
              RefExpr('start'),
              RefExpr(
                'helper',
                arguments: [StringLiteralExpr('a'), StringLiteralExpr('b')],
              ),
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
        ],
      );
      final code = exportKotlinGrammar(model);
      check(code).contains('* Contains * / terminator');
      check(code).contains('.map(::pair)');
      check(code).contains(
        'fun helper(_Rule: Parser<*>, __Rule: Parser<*>): Parser<Any?>',
      );
      check(code).contains('ref { many(');
      check(code)
          .contains('override fun start(): Parser<Any?> = or(ref(::start),');
    });

    test(
      'emits filter for .where with and without message for lambdas and refs',
      () {
        const peg = r'''
grammar FilterDemo(kotlin)
start = a / b / c / d
a = digit.where { { it > '0' } }
b = digit.where({ { it > '5' } }, message: 'big digit')
c = digit.where { ::isBig }
d = digit.where({ ::isBig }, message: 'big ref')
''';
        final code = exportKotlinGrammar(parsePeg(peg));
        check(code)
            .contains('import org.petitparser.core.parser.action.filter');
        check(code.contains('action.where')).isFalse;
        check(code).contains("digit().filter { it > '0' }");
        check(code).contains("digit().filter(\"big digit\") { it > '5' }");
        check(code).contains('digit().filter(::isBig)');
        check(code).contains('digit().filter(::isBig, message = "big ref")');
      },
    );

    test(
      'handles .pick and .permute through modifiers and untyped/typed refs',
      () {
        const peg = '''
grammar PickKt(kotlin)
start = trimmedSeq / untypedPick / typedPick / trimmedPerm
trimmedSeq = ('<' digit '>').trim().pick(1)
untypedDigits = digit+
untypedPick = untypedDigits.pick(0)
typedDigits: List<Char> = digit+
typedPick = typedDigits.pick(0)
trimmedPerm = (letter digit).trim().permute(1, 0)
''';
        final code = exportKotlinGrammar(parsePeg(peg));
        check(code)
            .contains("seqOf(char('<'), digit(), char('>')).trim().pick(1)");
        check(code).contains('ref(::untypedDigits).castList<Any?>().pick(0)');
        check(code).contains('ref(::typedDigits).pick(0)');
        check(code)
            .contains('seqOf(letter(), digit()).trim().permute(listOf(1, 0))');
      },
    );

    test('neutralizes nested block comment delimiters /* and */ in KDoc and inline comments', () {
      final model = GrammarModel(
        name: 'NestedDoc',
        docComment: 'Supports /* nested */ comments',
        rules: const [
          GrammarRule(
            name: 'start',
            docComment: 'Rule /* doc */',
            expression: CommentExpr(StringLiteralExpr('a'), 'inline /* x */'),
          ),
        ],
      );
      final code = exportKotlinGrammar(model);
      check(code).contains('* Supports / * nested * / comments');
      check(code).contains('* Rule / * doc * /');
      check(code).contains('/* inline / * x * / */');
    });

    test(
      'propagates listSequence through castList, choices, and skipped actions',
      () {
        const peg = '''
grammar ListPropKt(kotlin)
start = castSeq / choicePick
castSeq = ('a' 'b').castList<Char>()
choicePick = ('a' 'b' / 'c' 'd').pick(1)
''';
        final code = exportKotlinGrammar(parsePeg(peg));
        check(code).contains(
          "val castSeq: Parser<Any?> by def { seqOf(char('a'), char('b')).castList<Char>() }",
        );
        check(code).contains(
          "val choicePick: Parser<Any?> by def { or(seqOf(char('a'), char('b')), seqOf(char('c'), char('d'))).pick(1) }",
        );

        final noActions = exportKotlinGrammar(
          parsePeg(r'''
grammar NoAct(kotlin)
start = (('a' 'b').map { { a, b -> "$a$b" } }).pick(0)
'''),
          includeActions: false,
        );
        check(noActions).contains("seqOf(char('a'), char('b')).pick(0)");
      },
    );

    test('emits seqMap for multi-parameter Kotlin lambdas on sequences and preserves destructuring', () {
      const peg = r'''
grammar SeqMapDemo(kotlin)
start = pair / triple / destructured / typed / refArity
pair = ('a' 'b').map { { a, b -> "$a$b" } }
triple = ('x' 'y' 'z').map { { a, b, c -> "$a$b$c" } }
destructured = ('1' '2').map { { (a, b) -> "$a$b" } }
typed = ('p' 'q').map { { a: Char, b: Char -> "$a$b" } }
refArity = ('u' 'v').map({ ::joinChars }, arity: 2)
''';
      final code = exportKotlinGrammar(parsePeg(peg));
      check(code)
          .contains('import org.petitparser.core.parser.combinator.seqMap');
      check(code)
          .contains("seqMap(char('a'), char('b')) { a, b -> \"\$a\$b\" }");
      check(code).contains(
        "seqMap(char('x'), char('y'), char('z')) { a, b, c -> \"\$a\$b\$c\" }",
      );
      check(code)
          .contains("seq(char('1'), char('2')).map { (a, b) -> \"\$a\$b\" }");
      check(code).contains(
        "seqMap(char('p'), char('q')) { a: Char, b: Char -> \"\$a\$b\" }",
      );
      check(code).contains("seqMap(char('u'), char('v'), ::joinChars)");
    });

    test('handles header comments, underscore class names, and explicit non-start entry rule', () {
      const headerPeg = '''
grammar ___(kotlin)
header {
  // file comment
  package demo
  /* import note */
  import kotlin.text.Regex // trailing comment
  // data class doc
  data class KtBox(val v: Any?)
}
start = digit+.flatten()
''';
      final headerCode = exportKotlinGrammar(parsePeg(headerPeg));
      check(headerCode).startsWith('package demo\n');
      check(headerCode)
          .contains('import kotlin.text.Regex // trailing comment');
      check(headerCode).contains('class G___ : GrammarDefinition<Any?>() {');
      check(headerCode)
          .contains('// data class doc\ndata class KtBox(val v: Any?)');

      final diffStartModel = GrammarModel(
        name: 'DiffStart',
        language: 'kotlin',
        startRule: 'entry',
        rules: const [
          GrammarRule(
            name: 'entry',
            type: 'Int',
            expression: ActionExpr(
              RefExpr('start'),
              ActionKind.map,
              '{ it.code }',
            ),
          ),
          GrammarRule(
            name: 'start',
            type: 'Char',
            expression: StringLiteralExpr('S'),
          ),
        ],
      );
      final diffCode = exportKotlinGrammar(diffStartModel);
      check(diffCode)
          .contains('override fun start(): Parser<Int> = ref(::entry)');
      check(diffCode).contains(
        'val entry: Parser<Int> by def { ref(::startRule).map { it.code } }',
      );
      check(diffCode)
          .contains("val startRule: Parser<Char> by def { char('S') }");
    });

    test(
      'handles reserved keywords, foreign Dart actions, and combinators',
      () {
        const peg = '''
grammar KotlinCov(dart)
header {
import 'dart:math';
}
member {
int x = 1;
}
// Block /* comment */ doc
class = 'a'.where({ true }, message: 'ok').constant { 1 }.callCC { (c) => c }.trim().skip('(', ')').label('lbl')
fun = digit+.cast<int>() / letter*.castList<String>()
start = class fun
''';
        final model = parsePeg(peg);
        final code = exportKotlinGrammar(model);
        check(code).contains('/* dart .where');
        check(code).contains('/* dart .constant');
        check(code).contains('/* dart .callCC');
        check(code).contains('classRule');
        check(code).contains('funRule');
        check(code).contains('/ * comment * /');
        check(code).contains('.trim()');
        check(code).contains('.skip(');
      },
    );

    test(
      'exports failureJoiner comment, optionalWith, and trailing separated',
      () {
        const peg = '''
grammar IrExtKt(kotlin)
choice = ('ab' / 'ac').failureJoiner(selectFarthest)
opt = digit.optionalWith { '0' }
list = (letter %+ ',').trailing()
start = choice / opt / list
''';
        final kt = exportKotlinGrammar(parsePeg(peg));
        check(kt).contains('/* failureJoiner: selectFarthest */');
        check(kt).contains('import org.petitparser.core.parser.action.map');
        check(kt).contains(".optional().map { it ?: '0' }");
        check(kt).contains(".skip(after = char(',').optional())");
      },
    );

    test('exports min-0 trailing separated without lone sep and sanitizes foreign optionalWith', () {
      const peg = '''
grammar IrExtKt2(dart)
opt = digit.optionalWith { 'a*/b' }
list = (letter % ',').trailing()
zero = (letter %{0} ',').trailing()
start = opt / list / zero
''';
      final kt = exportKotlinGrammar(parsePeg(peg));
      check(kt).contains(
        ".plusSeparated(char(',')).skip(after = char(',').optional()).optional()",
      );
      check(kt).contains('EpsilonParser()');
      check(kt).contains("/* dart .optionalWith { 'a* /b' } */");
      check(kt.contains('a*/b')).isFalse;
    });
  });
}
