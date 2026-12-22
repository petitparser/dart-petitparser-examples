import 'dart:io';

import 'package:checks/checks.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('exportJavaGrammar', () {
    test('exports idiomatic Java PetitParser GrammarDefinition', () {
      const peg = '''
start = expr eof
expr = term (('+' / '-') term)*
term = digit+.flatten().trim()
''';
      final model = parsePeg(peg, name: 'Arith');
      final code = exportJavaGrammar(model);

      check(code).contains('import org.petitparser.parser.Parser;');
      check(code).contains('import org.petitparser.tools.GrammarDefinition;');
      check(code)
          .contains('import org.petitparser.parser.primitive.CharacterParser;');
      check(
        code,
      ).contains('import org.petitparser.parser.combinators.EndOfInputParser;');
      check(code)
          .contains('public class ArithDefinition extends GrammarDefinition {');
      check(code).contains('public ArithDefinition() {');
      check(code).contains(
        'def("start", Parser.seq(ref("expr"), new EndOfInputParser("end of input expected")));',
      );
      check(code).contains(
        "def(\"expr\", Parser.seq(ref(\"term\"), Parser.seq(CharacterParser.of('+').or(CharacterParser.of('-')), ref(\"term\")).star()));",
      );
      check(code).contains(
        'def("term", CharacterParser.digit().plus().flatten().trim());',
      );
    });

    test('synthesizes start, handles all AST constructs and escapes', () {
      final model = GrammarModel(
        name: '123-bad',
        docComment: 'Top-level Javadoc',
        rules: const [
          GrammarRule(
            name: 'item',
            docComment: 'Sample rule',
            expression: SequenceExpr([
              StringLiteralExpr("a\"\n\t\\", ignoreCase: true),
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

      final code = exportJavaGrammar(model);
      check(code).contains('* Top-level Javadoc');
      check(code)
          .contains('public class G123badDefinition extends GrammarDefinition');
      check(code).contains('def("start", ref("item"));');
      check(code).contains('// Sample rule');
      check(code).contains('new SequenceParser(');
      check(code).contains(r'StringParser.ofIgnoringCase("a\"\n\t\\")');
      check(code).contains('StringParser.of("hello")');
      check(code).contains(r"CharacterParser.of('\'')");
      check(code).contains(r'CharacterParser.pattern("^\r\n")');
      check(code).contains("CharacterParser.of('^')");
      check(code).contains('CharacterParser.upperCase()');
      check(code).contains('CharacterParser.lowerCase()');
      check(code).contains('NewlineParser.INSTANCE');
      check(code).contains('EpsilonParser.INSTANCE');
      check(code).contains('PositionParser.INSTANCE');
      check(code).contains('RepeatingParser.UNBOUNDED');
      check(code).contains('.times(2)');
      check(code).contains('.repeat(2, 4)');
      check(code).contains('.repeat(2, RepeatingParser.UNBOUNDED)');
      check(code).contains('CharacterParser.digit().plus().flatten("digits")');
      check(code).contains('.starLazy(StringParser.of("*/"))');
      check(code).contains(".plusGreedy(CharacterParser.of('!'))");
      check(code).contains(".plusSeparated(CharacterParser.of(','))");
      check(code).contains(".repeatSeparated(CharacterParser.of(','), 2, 5)");
      check(code).contains('.optional()');
      check(code).contains('.and()');
      check(code).contains('.not()');
      check(code).contains('FailureParser.withMessage("oops")');
      check(code).contains('.pick(1)');
      check(code).contains('.permute(1, 0)');
      check(code).contains('/* inline note */');
      check(code).contains('.trim(CharacterParser.whitespace(), ref("ws"))');
      check(code)
          .contains(".skip(CharacterParser.of('('), CharacterParser.of(')'))");
      check(code).contains('.flatten("num")');
      check(code).contains('.token()');
      check(code).contains('.end("eof")');
      check(code).contains('.labeled("lbl")');
    });

    test('emits Java actions/headers/members natively and comments out foreign-language code', () {
      final javaModel = GrammarModel(
        name: 'ParamDemo',
        definitionName: 'ParamJava',
        language: 'java',
        headers: const ['package com.example;\nimport java.util.List;'],
        members: const [
          'private static int parse(String s) { return Integer.parseInt(s); }',
        ],
        rules: const [
          GrammarRule(
            name: 'start',
            expression: RefExpr(
              'class',
              arguments: [BuiltinCharExpr(BuiltinChar.digit)],
            ),
          ),
          GrammarRule(
            name: 'class',
            parameters: [GrammarParameter('default')],
            generic: '<T>',
            expression: ActionExpr(
              SequenceExpr([
                StringLiteralExpr('('),
                RefExpr('default'),
                StringLiteralExpr(')'),
              ]),
              ActionKind.map,
              'list -> list.get(1)',
            ),
          ),
        ],
      );

      final withActions = exportJavaGrammar(javaModel, includeActions: true);
      check(withActions).contains('package com.example;');
      check(withActions).contains('import java.util.List;');
      check(withActions)
          .contains('public class ParamJava extends GrammarDefinition');
      check(withActions).contains('private static int parse(String s)');
      check(withActions)
          .contains('def("start", classRule(CharacterParser.digit()));');
      check(withActions).contains('.map(list -> list.get(1))');
      check(withActions)
          .contains('protected <T> Parser classRule(Parser defaultRule) {');

      final withoutActions = exportJavaGrammar(
        javaModel,
        includeImports: false,
        includeActions: false,
      );
      check(withoutActions.contains('import ')).isFalse;
      check(withoutActions.contains('.map(')).isFalse;
      check(withoutActions.contains('private static int parse')).isFalse;

      // Foreign Dart model emits Dart headers/members/actions as clean comments.
      final dartModel = GrammarModel(
        name: 'DartSource',
        language: 'dart',
        headers: const ["import 'dart:math';"],
        members: const ['final int dartOnly = 1;'],
        rules: const [
          GrammarRule(
            name: 'start',
            expression: ActionExpr(
              BuiltinCharExpr(BuiltinChar.digit),
              ActionKind.map,
              'int.parse',
            ),
          ),
        ],
      );
      final commentedJava = exportJavaGrammar(dartModel);
      check(commentedJava).contains('// dart header:');
      check(commentedJava).contains("// import 'dart:math';");
      check(commentedJava).contains('// dart member:');
      check(commentedJava).contains('// final int dartOnly = 1;');
      check(commentedJava).contains('/* dart .map { int.parse } */');
      check(commentedJava.contains('.map(int.parse)')).isFalse;
    });

    test('exports optimized Smalltalk grammar cleanly with Dart actions commented', () {
      final src = File('lib/src/smalltalk/parser.dart').readAsStringSync();
      final model = importDartGrammar(src);
      final compiled = compileGrammar(model);
      final opt = optimizeGrammar(compiled);
      final java = exportJavaGrammar(opt.optimizedModel);
      check(java).contains('extends GrammarDefinition');
      check(java).contains('def("start"');
      check(java).contains('/* dart ');
      // Live `.map(` must not be emitted outside block comments for Dart code.
      final withoutComments = java.replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '');
      check(withoutComments.contains('.map(')).isFalse;

      final pureRecognizer = exportJavaGrammar(
        opt.optimizedModel,
        includeActions: false,
      );
      check(pureRecognizer.contains('/* dart')).isFalse;
      check(pureRecognizer.contains('// dart')).isFalse;
      check(pureRecognizer.contains('.map(')).isFalse;
    }, testOn: 'vm');

    test('sanitizes Javadoc terminators and Java 9 _', () {
      final model = GrammarModel(
        name: 'Edge',
        language: 'java',
        rules: const [
          GrammarRule(
            name: 'helper',
            parameters: [GrammarParameter('_')],
            docComment: 'Contains */ terminator',
            expression: ActionExpr(RefExpr('_'), ActionKind.map, 'v -> v'),
          ),
          GrammarRule(
            name: 'start',
            expression: RefExpr('helper', arguments: [StringLiteralExpr('a')]),
          ),
        ],
      );
      final code = exportJavaGrammar(model);
      check(code).contains('* Contains * / terminator');
      check(code).contains('.map(v -> v)');
      check(code).contains('protected Parser helper(Parser _Rule)');
    });

    test(
      'uses Parser.or / ChoiceParser for 3+ choices to avoid static shadowing',
      () {
        const peg = '''
grammar Choices
start = c2 / c3 / c10
c2 = 'a' / 'b'
c3 = 'a' / 'b' / 'c'
c10 = '0' / '1' / '2' / '3' / '4' / '5' / '6' / '7' / '8' / '9'
''';
        final code = exportJavaGrammar(parsePeg(peg));
        check(
          code,
        ).contains('import org.petitparser.parser.combinators.ChoiceParser;');
        check(code).contains(
          "def(\"c2\", CharacterParser.of('a').or(CharacterParser.of('b')));",
        );
        check(code).contains(
          "def(\"c3\", Parser.or(CharacterParser.of('a'), CharacterParser.of('b'), CharacterParser.of('c')));",
        );
        check(code).contains('def("c10", new ChoiceParser(');
      },
    );

    test('uses SequenceParser for .pick and .permute on sequences including through modifiers', () {
      const peg = '''
grammar PickPermute
start = picked / trimmedPicked / permuted
picked = ('(' digit ')').pick(1)
trimmedPicked = ('<' digit '>').trim().pick(1)
permuted = (letter digit).trim().permute(1, 0)
''';
      final code = exportJavaGrammar(parsePeg(peg));
      check(
        code,
      ).contains('import org.petitparser.parser.combinators.SequenceParser;');
      check(code).contains(
        "def(\"picked\", new SequenceParser(CharacterParser.of('('), CharacterParser.digit(), CharacterParser.of(')')).pick(1));",
      );
      check(code).contains(
        "def(\"trimmedPicked\", new SequenceParser(CharacterParser.of('<'), CharacterParser.digit(), CharacterParser.of('>')).trim().pick(1));",
      );
      check(code).contains(
        'def("permuted", new SequenceParser(CharacterParser.letter(), CharacterParser.digit()).trim().permute(1, 0));',
      );
    });

    test('emits native cast, castList, constant, where, and callCC APIs', () {
      const peg = r'''
grammar Actions(java)
start = castSimple / castGeneric / castChars / castListGeneric / constVal / wherePlain / whereMsg / cc / wrap(digit)
castSimple = letter+.flatten().cast<String>()
castGeneric = letter+.cast<List<Character>>()
castChars = letter+.castList<Character>()
castListGeneric = letter+.castList<List<Character>>()
constVal = 'true'.constant { Boolean.TRUE }
wherePlain = digit.where { (Character c) -> c > '0' }
whereMsg = digit.where({ (Character c) -> c > '5' }, message: 'big digit')
cc = letter+.callCC { (cont, ctx) -> cont.apply(ctx) }
wrap<T>(p) = p.cast<T>()
''';
      final code = exportJavaGrammar(parsePeg(peg));
      check(code).contains('.cast(String.class)');
      check(code).contains('.<List<Character>>cast()');
      check(code).contains('.castList(Character.class)');
      check(code).contains('.<List<Character>>castList()');
      check(code).contains('.constant(Boolean.TRUE)');
      check(code).contains(".where((Character c) -> c > '0')");
      check(code).contains(".where((Character c) -> c > '5', \"big digit\")");
      check(code).contains('.callCC((cont, ctx) -> cont.apply(ctx))');
      check(code).contains('return p.<T>cast();');
    });

    test('escapes odd backslashes before u in Java comments', () {
      final model = GrammarModel(
        name: 'UnicodeDoc',
        docComment: r'Supports \uXXXX and \\uYYYY escapes',
        rules: const [
          GrammarRule(
            name: 'start',
            docComment: r'Line doc with \uXXXX',
            expression: CommentExpr(StringLiteralExpr('a'), r'inline \uXXXX'),
          ),
        ],
      );
      final code = exportJavaGrammar(model);
      check(code).contains(r'* Supports \\uXXXX and \\uYYYY escapes');
      check(code).contains(r'// Line doc with \\uXXXX');
      check(code).contains(r'/* inline \\uXXXX */');
    });

    test(
      'propagates listSequence through castList, choices, and skipped actions',
      () {
        const peg = r'''
grammar ListProp(java)
start = castSeq / choicePick
castSeq = ('a' 'b').castList<Character>()
choicePick = ('a' 'b' / 'c' 'd').pick(1)
''';
        final code = exportJavaGrammar(parsePeg(peg));
        check(code).contains(
          "def(\"castSeq\", new SequenceParser(CharacterParser.of('a'), CharacterParser.of('b')).castList(Character.class));",
        );
        check(code).contains(
          "def(\"choicePick\", new SequenceParser(CharacterParser.of('a'), CharacterParser.of('b')).or(new SequenceParser(CharacterParser.of('c'), CharacterParser.of('d'))).pick(1));",
        );

        final foreignCode = exportJavaGrammar(
          parsePeg('''
grammar Foreign(dart)
start = (('e' 'f').map { (a, b) => [a, b] }).pick(0)
'''),
        );
        check(foreignCode).contains(
          "new SequenceParser(CharacterParser.of('e'), CharacterParser.of('f')) /* dart .map { (a, b) => [a, b] } */.pick(0)",
        );
      },
    );

    test('handles header comments, underscore class names, and explicit non-start entry rule', () {
      const headerPeg = '''
grammar _(java)
header {
  // file comment
  package demo;
  /* import note */
  import java.util.List; // trailing comment
  // record doc
  record Box(Object v) {}
}
start = digit+.flatten()
''';
      final headerCode = exportJavaGrammar(parsePeg(headerPeg));
      check(headerCode).startsWith('package demo;\n');
      check(headerCode).contains('import java.util.List; // trailing comment');
      check(headerCode).contains('public class G_ extends GrammarDefinition {');
      check(headerCode).contains('// record doc\nrecord Box(Object v) {}');

      final diffStartModel = GrammarModel(
        name: 'DiffStart',
        startRule: 'entry',
        rules: const [
          GrammarRule(name: 'entry', expression: RefExpr('start')),
          GrammarRule(name: 'start', expression: StringLiteralExpr('S')),
        ],
      );
      final diffCode = exportJavaGrammar(diffStartModel);
      check(diffCode).contains('def("start", ref("entry"));');
      check(diffCode).contains('def("entry", ref("startRule"));');
      check(diffCode).contains("def(\"startRule\", CharacterParser.of('S'));");
    });

    test('deduplicates duplicate rule definitions keeping the first', () {
      final model = GrammarModel(
        name: 'DupJava',
        rules: const [
          GrammarRule(name: 'start', expression: StringLiteralExpr('a')),
          GrammarRule(name: 'start', expression: StringLiteralExpr('b')),
        ],
      );
      final java = exportJavaGrammar(model);
      check('def("start"'.allMatches(java).length).equals(1);
      check(java).contains("CharacterParser.of('a')");
    });

    test(
      'exports failureJoiner comment, optionalWith, and trailing separated',
      () {
        const peg = '''
grammar IrExtJava(java)
choice = ('ab' / 'ac').failureJoiner(selectFarthest)
opt = digit.optionalWith { '0' }
list = (letter %+ ',').trailing()
start = choice / opt / list
''';
        final java = exportJavaGrammar(parsePeg(peg));
        check(java).contains('/* failureJoiner: selectFarthest */');
        check(java)
            .contains(".optional().map(value -> value != null ? value : '0')");
        check(java).contains(".skip(null, CharacterParser.of(',').optional())");
      },
    );

    test('exports min-0 trailing separated without lone sep and sanitizes foreign optionalWith', () {
      const peg = '''
grammar IrExtJava2(dart)
opt = digit.optionalWith { 'a*/b' }
list = (letter % ',').trailing()
zero = (letter %{0} ',').trailing()
start = opt / list / zero
''';
      final java = exportJavaGrammar(parsePeg(peg));
      check(java).contains(
        ".plusSeparated(CharacterParser.of(',')).skip(null, CharacterParser.of(',').optional()).optional()",
      );
      check(java).contains('new EpsilonParser()');
      check(java).contains("/* dart .optionalWith { 'a* /b' } */");
      check(java.contains('a*/b')).isFalse;
    });
  });
}
