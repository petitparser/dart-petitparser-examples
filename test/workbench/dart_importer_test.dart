import 'dart:io';

import 'package:checks/checks.dart';
import 'package:petitparser_examples/dart.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('importDartGrammar', () {
    test('imports real repository JsonDefinition', () {
      final source = File('lib/src/json/definition.dart').readAsStringSync();
      final model = importDartGrammar(source);
      check(model.name).equals('JsonDefinition');
      check(model.language).equals('dart');
      check(model.definitionName).equals('JsonDefinition');
      check(model.ruleByName('start')).isNotNull();
      check(model.ruleByName('object')).isNotNull();
      check(model.ruleByName('array')).isNotNull();
      check(model.ruleByName('numberToken')).isNotNull();
      check(
        model.diagnostics.any(
          (d) => d.message.contains('host-language semantic action'),
        ),
      ).isFalse;
      check(
        model.diagnostics.any((d) => d.severity == DiagnosticSeverity.warning),
      ).isTrue;

      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, '{"a": [1, true, null]}').succeeded).isTrue;
    }, testOn: 'vm');

    test('imports Smalltalk without preserved-action info or StringParser flatten warnings', () {
      final source = File('lib/src/smalltalk/parser.dart').readAsStringSync();
      final model = importDartGrammar(source);
      check(
        model.diagnostics.any(
          (d) => d.message.contains('host-language semantic action'),
        ),
      ).isFalse;

      final compiled = compileGrammar(model);
      final badFlattens = compiled.lintIssues.where(
        (issue) =>
            issue.title == 'Unnecessary flatten' &&
            issue.description.contains('StringParser'),
      );
      check(badFlattens).isEmpty;
      check(compiled.ruleLintCount('start')).equals(0);
    }, testOn: 'vm');

    test('translates ExpressionBuilder into precedence-tiered rules', () {
      const source = '''
class CalcDefinition extends GrammarDefinition<num> {
  @override
  Parser<num> start() {
    final builder = ExpressionBuilder<num>();
    builder
      ..primitive(digit().plusString().trim())
      ..wrapper(char('(').trim(), char(')').trim(), (_, v, _) => v);
    builder.group()
      ..right(char('^').trim(), (a, _, b) => a);
    builder.group()
      ..prefix(char('-').trim(), (_, a) => -a);
    builder.group()
      ..left(char('*').trim(), (a, _, b) => a * b)
      ..left(char('/').trim(), (a, _, b) => a / b);
    builder.group()
      ..left(char('+').trim(), (a, _, b) => a + b)
      ..left(char('-').trim(), (a, _, b) => a - b);
    return builder.build().end();
  }
}
''';
      final model = importDartGrammar(source);
      check(model.name).equals('CalcDefinition');
      check(model.rules.length).isGreaterThan(4);
      check(model.ruleByName('start')).isNotNull();
      check(model.ruleByName('start')?.type).equals('num');
      check(model.ruleByName('start_primitive')).isNotNull();

      final peg = printPeg(model);
      check(peg).contains('.map {');
      final dartOut = exportDartGrammar(parsePeg(peg));
      check(dartOut)
          .contains('class CalcDefinition extends GrammarDefinition<num>');
      check(dartOut).contains('.foldRight(');
      check(dartOut).contains('.foldLeft(');
      check(parseDart(dartOut).declarations).isNotEmpty;

      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, '1 + 2 * (3 - 4)').succeeded).isTrue;
      check(runPlayground(compiled, '2 ^ -3').succeeded).isTrue;
      check(runPlayground(compiled, '2 ^ -2 ^ 3').succeeded).isTrue;
    });

    test('supports ExpressionBuilder cascades, multiple builders in one block, and pattern ignoreCase', () {
      const source = '''
class CascadeBuilderDefinition extends GrammarDefinition<Object?> {
  @override
  Parser<Object?> start() {
    final hex = ExpressionBuilder<Object?>()
      ..primitive(pattern('a-f', ignoreCase: true).plusString().trim())
      ..wrapper(char('(').trim(), char(')').trim(), (_, v, _) => v);
    final mul = hex.group()
      ..left(char('*').trim(), (a, _, b) => [a, b])
      ..postfix(char('!').trim(), (a, _) => a);
    final add = hex.group()
      ..prefix(char('-').trim(), (_, a) => a)
      ..left(char('+').trim(), (a, _, b) => [a, b]);

    final numBuilder = ExpressionBuilder<Object?>()
      ..primitive(digit().plusString().trim());
    final numAdd = numBuilder.group()
      ..left(char('+').trim(), (a, _, b) => [a, b]);

    return seq3(hex.build(), char(';').trim(), numBuilder.build()).end();
  }
}
''';
      final model = importDartGrammar(source);
      check(
        model.diagnostics.where((d) => d.severity != DiagnosticSeverity.info),
      ).isEmpty;
      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, 'aB! * cd + -EF ; 1 + 2').succeeded).isTrue;
      check(runPlayground(compiled, 'xyz ; 1').succeeded).isFalse;
    });

    test('handles anyOf/noneOf empty, ignoreCase/unicode on char primitives, ref6..ref9, sort, and accept/hasMatch', () {
      const source = r'''
final _onlyLower = lowercase().plusString().end();
final _reUpper = RegExp(r'^[A-Z]+$');
const _ops = ['+', '++', '==='];

class FeatureDefinition extends GrammarDefinition<Object?> {
  @override
  Parser<Object?> start() => ref0(ciChar);

  Parser<String> emptyAny() => anyOf('');
  Parser<String> emptyNone() => noneOf('');
  Parser<String> ciChar() => char('a', ignoreCase: true);
  Parser<String> ciAny() => anyOf('ab', ignoreCase: true);
  Parser<String> ciNone() => noneOf('xy', ignoreCase: true);
  Parser<String> ciRange() => range('a', 'c', ignoreCase: true);
  Parser<String> uniAny() => anyOf('a😀', unicode: true);

  Parser<Object?> useRef6() => ref6(
    six,
    char('1'),
    char('2'),
    char('3'),
    char('4'),
    char('5'),
    char('6'),
  );
  Parser<Object?> six(
    Parser<String> a,
    Parser<String> b,
    Parser<String> c,
    Parser<String> d,
    Parser<String> e,
    Parser<String> f,
  ) => seq6(a, b, c, d, e, f);

  Parser<String> sortedLongest() =>
      (_ops.toList()..sort((a, b) => b.length.compareTo(a.length)))
          .map(string)
          .toChoiceParser();

  Parser<String> sortedAlpha() =>
      (['b', 'a', 'c']..sort()).map(string).toChoiceParser();

  Parser<String> kwCheck(String s) {
    if (_onlyLower.accept(s)) {
      return string(s, ignoreCase: true);
    }
    return string(s);
  }

  Parser<String> reCheck(String s) =>
      _reUpper.hasMatch(s) ? string(s, ignoreCase: true) : string(s);

  Parser<Object?> useChecks() => seq2(ref1(kwCheck, 'let'), ref1(reCheck, 'END'));
}
''';
      final model = importDartGrammar(source);
      check(
        model.diagnostics.where((d) => d.severity != DiagnosticSeverity.info),
      ).isEmpty;
      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;

      check(runPlayground(compiled, 'a', ruleName: 'emptyAny').succeeded)
          .isFalse;
      check(runPlayground(compiled, 'z', ruleName: 'emptyNone').succeeded)
          .isTrue;
      check(runPlayground(compiled, 'A', ruleName: 'ciChar').succeeded).isTrue;
      check(runPlayground(compiled, 'B', ruleName: 'ciAny').succeeded).isTrue;
      check(runPlayground(compiled, 'X', ruleName: 'ciNone').succeeded).isFalse;
      check(runPlayground(compiled, 'z', ruleName: 'ciNone').succeeded).isTrue;
      check(runPlayground(compiled, 'C', ruleName: 'ciRange').succeeded).isTrue;
      check(runPlayground(compiled, '😀', ruleName: 'uniAny').succeeded).isTrue;
      check(runPlayground(compiled, '123456', ruleName: 'useRef6').succeeded)
          .isTrue;

      // sortedLongest puts '++' before '+' so '++' matches completely (pos 2).
      final opRes = runPlayground(compiled, '++', ruleName: 'sortedLongest');
      check(opRes.succeeded).isTrue;
      check(opRes.matchedPosition).equals(2);

      // sortedAlpha sorts ['b', 'a', 'c'] -> ['a', 'b', 'c'].
      final alphaChoice =
          model.ruleByName('sortedAlpha')!.expression as ChoiceExpr;
      check(
        alphaChoice.children
            .map((c) => (c as StringLiteralExpr).value)
            .toList(),
      ).deepEquals(['a', 'b', 'c']);

      // `_onlyLower.accept('let')` and `_reUpper.hasMatch('END')` both evaluate true -> ignoreCase!
      check(runPlayground(compiled, 'LETend', ruleName: 'useChecks').succeeded)
          .isTrue;
    });

    test('imports multi-file grammars via importDartGrammarFiles', () {
      final model = importDartGrammarFiles([
        File('lib/src/markdown/grammar.dart').readAsStringSync(),
        File('lib/src/markdown/grammar/lexical.dart').readAsStringSync(),
        File('lib/src/markdown/grammar/inlines.dart').readAsStringSync(),
        File('lib/src/markdown/grammar/blocks.dart').readAsStringSync(),
      ]);
      check(model.name).equals('MarkdownGrammarDefinition');
      check(
        model.diagnostics.where((d) => d.severity != DiagnosticSeverity.info),
      ).isEmpty;
      final compiled = compileGrammar(model);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, '# Heading\n\nParagraph.\n').succeeded)
          .isTrue;
    }, testOn: 'vm');

    test('round-trips headers, members, doc comments, types, generics, portable combinators, and all actions', () {
      const source = r'''
import 'dart:math' as math;
import 'package:petitparser/petitparser.dart';

int combineTwo(String a, String b) => int.parse(a) + int.parse(b);

/// Top-level calculator grammar.
class FullCalcDefinition extends GrammarDefinition<int> {
  final int bias = 1;

  /// Entry production.
  @override
  Parser<int> start() =>
      [position(), ref0(expr), endOfInput()].toSequenceParser().pick(1).cast<int>();

  /// Generic wrapper helper.
  Parser<T> wrap<T>(Parser<T> inner) =>
      [char('('), inner, char(')')].toSequenceParser().pick(1).cast<T>();

  Parser<int> expr() => [
    seq3(ref0(numRule), char('+'), ref0(numRule)).map3((a, _, b) => a + b),
    seq2(digit(), digit()).map2(combineTwo),
    [digit(), digit()].toSequenceParser().permute(const [1, 0]).map((l) => int.parse(l.join())),
    ref0(numRule),
  ].toChoiceParser();

  Parser<int> numRule() => digit()
      .plusString()
      .trim()
      .where((s) => s.length < 10, message: 'too large')
      .map(int.parse)
      .cast<int>();

  Parser<List<String>> digits() => digit().plus().castList<String>();
  Parser<bool> flag() => string('ok').constant(true);
  Parser<String> cc() => digit().callCC((c, ctx) => c(ctx));
}
''';
      final imported = importDartGrammar(source);
      check(imported.name).equals('FullCalcDefinition');
      check(imported.definitionName).equals('FullCalcDefinition');
      check(imported.language).equals('dart');
      check(imported.docComment).equals('Top-level calculator grammar.');
      check(imported.headers.length).equals(2);
      check(imported.members.length).equals(1);
      check(imported.ruleByName('start')!.docComment)
          .equals('Entry production.');
      check(imported.ruleByName('start')!.type).equals('int');
      check(imported.ruleByName('wrap')!.generic).equals('T');
      check(imported.ruleByName('wrap')!.parameters.single.type).equals('T');

      final peg = printPeg(imported);
      check(peg).contains('grammar FullCalcDefinition(dart)');
      check(peg).contains('header {');
      check(peg).contains('member {');
      check(peg).contains('position');
      check(peg).contains('.pick(1)');
      check(peg).contains('.permute(1, 0)');
      check(peg).contains('.map({ combineTwo }, arity: 2)');
      check(peg)
          .contains(".where({ (s) => s.length < 10 }, message: 'too large')");
      check(peg).contains('.cast<int>()');
      check(peg).contains('.castList<String>()');
      check(peg).contains('.constant { true }');
      check(peg).contains('.callCC { (c, ctx) => c(ctx) }');

      final fromPeg = parsePeg(peg);
      check(fromPeg.copyWith(startRule: imported.startRule))
          .equals(imported.copyWith(diagnostics: const []));

      final fromJson = decodeGrammarJson(encodeGrammarJson(fromPeg));
      check(fromJson).equals(fromPeg);

      final compiled = compileGrammar(fromJson);
      check(compiled.isSafeToRun).isTrue;
      check(runPlayground(compiled, '12 + 34').succeeded).isTrue;

      final optimized = optimizeGrammar(compiled);
      final exportedDart = exportDartGrammar(optimized.optimizedModel);
      check(exportedDart)
          .contains('class FullCalcDefinition extends GrammarDefinition<int>');
      check(exportedDart).contains("import 'dart:math' as math;");
      check(exportedDart).contains('int combineTwo(');
      check(exportedDart).contains('final int bias = 1;');
      check(exportedDart).contains('/// Top-level calculator grammar.');
      check(exportedDart).contains('.map2(combineTwo)');
      check(exportedDart).contains('.map3((a, _, b) => a + b)');
      check(parseDart(exportedDart).declarations).isNotEmpty;

      final reimported = importDartGrammar(exportedDart);
      check(reimported.name).equals('FullCalcDefinition');
      check(reimported.ruleByName('start')!.type).equals('int');
    });

    test('preserves optionalWith, epsilonWith, neg, keyword where, and polymorphic token types', () {
      const source = r'''
class EdgeDefinition extends GrammarDefinition<String> {
  static const _kw = {'if', 'else'};

  @override
  Parser<String> start() => [
    ref0(ident),
    ref0(emptyVal),
    ref0(negated),
  ].toChoiceParser();

  Parser<String> ident() =>
      letter().plusString().where((s) => !_kw.contains(s));

  Parser<String> emptyVal() => [
    digit().plusString().optionalWith('0'),
    epsilonWith('none'),
  ].toChoiceParser();

  Parser<String> negated() => string('end').neg();

  Parser<Token<T>> tok<T>(Object input) => switch (input) {
    final Parser<T> p => p.token().trim(),
    final String s => tok(s.toParser()),
    _ => throw ArgumentError.value(input),
  };
}
''';
      final model = importDartGrammar(source);
      final peg = printPeg(model);
      final reparsed = parsePeg(peg, name: model.name);
      check(reparsed.copyWith(startRule: model.startRule))
          .equals(model.copyWith(diagnostics: const []));

      final exported = exportDartGrammar(reparsed);
      check(exported).contains(".optionalWith('0')");
      check(exported).contains("epsilon().constant('none')");
      check(exported).contains("any().skip(before: string('end').not())");
      check(exported).contains('.skip(before: ');
      check(exported).contains('Parser<Token<T>> tok<T>(Parser<T> input)');
    });

    test('prefers concrete doc comments over abstract stubs and infers non-null optionalWith type', () {
      const source = '''
import 'package:petitparser/petitparser.dart';

abstract class BaseDef extends GrammarDefinition<Object?> {
  /// Abstract stub doc comment.
  Parser<String> item();
}

class ConcreteDef extends BaseDef {
  @override
  Parser<Object?> start() => ref0(item).end();

  /// Concrete rule doc comment.
  @override
  Parser<String> item() => digit().plusString().optionalWith('0');
}
''';
      final model = importDartGrammarFiles([source]);
      final item = model.ruleByName('item')!;
      check(item.docComment).equals('Concrete rule doc comment.');
      check(item.type).equals('String');
    });

    test('reports error on invalid Dart syntax or empty class', () {
      final bad = importDartGrammar('class {{{');
      check(bad.rules).isEmpty;
      check(bad.diagnostics.first.severity).equals(DiagnosticSeverity.error);

      final empty = importDartGrammar('class Empty {}');
      check(empty.rules).isEmpty;
      check(empty.diagnostics.first.severity).equals(DiagnosticSeverity.error);
    });
  });

  group('PetitParserExamples out-of-the-box Dart import', () {
    final cases = <(String, List<String>, String, int)>[
      (
        'BibTeX',
        ['lib/src/bibtex/definition.dart'],
        '@article{knuth84, author = "Knuth", title = {TeX}}',
        0,
      ),
      (
        'BibTeX LaTeX decoder',
        ['lib/src/bibtex/normalize.dart'],
        r'D\"{o}derlein -- \emph{TeX} &mdash;',
        0,
      ),
      (
        'JSON (standalone)',
        ['lib/src/json/definition.dart'],
        '{"a": [1, true, null, "hi"]}',
        1,
      ),
      (
        'JSON (with encoding)',
        ['lib/src/json/encoding.dart', 'lib/src/json/definition.dart'],
        r'{"a": [1, true, null, "hi\n"]}',
        0,
      ),
      ('Lisp', ['lib/src/lisp/parser.dart'], '(define (square x) (* x x))', 0),
      ('Math', ['lib/src/math/parser.dart'], '3 * (x + 2) ^ -2', 0),
      (
        'Pascal',
        ['lib/src/pascal/parser.dart'],
        'program Hello; begin x := 1 + 2 end.',
        0,
      ),
      (
        'Prolog',
        ['lib/src/prolog/parser.dart'],
        'parent(tom, bob). ancestor(X, Y) :- parent(X, Y).',
        0,
      ),
      (
        'RegExp (standalone)',
        ['lib/src/regexp/parser.dart'],
        'a(b|c)*[0-9]+',
        1,
      ),
      (
        'RegExp (with escape)',
        ['lib/src/regexp/escape.dart', 'lib/src/regexp/parser.dart'],
        r'a(b|c)*\d+',
        0,
      ),
      (
        'Smalltalk',
        ['lib/src/smalltalk/parser.dart'],
        'factorial ^ self <= 1 ifTrue: [1] ifFalse: [self * (self - 1) factorial]',
        0,
      ),
      ('Tabular', ['lib/src/tabular/definition.dart'], 'a,b,c\n1,"two",3', 0),
      (
        'URI',
        ['lib/src/uri/uri.dart'],
        'https://user:pass@example.com:8080/path?a=1#frag',
        0,
      ),
      (
        'URI authority',
        ['lib/src/uri/authority.dart'],
        'user:pass@example.com:8080',
        0,
      ),
      ('URI query', ['lib/src/uri/query.dart'], 'a=1&b=2&c', 0),
      (
        'GEDCOM',
        ['lib/src/gedcom/grammar.dart'],
        '0 HEAD\n1 GEDC\n0 TRLR\n',
        0,
      ),
      (
        'GEDCOM date',
        ['lib/src/gedcom/date.dart'],
        'BET 10 DEC 1815 AND 27 NOV 1852',
        0,
      ),
      (
        'GEDCOM name',
        ['lib/src/gedcom/name.dart'],
        'Augusta Ada /Byron/ Countess',
        0,
      ),
      (
        'Workbench PEG',
        ['lib/src/workbench/peg/peg_grammar.dart'],
        'start = digit+ eof',
        0,
      ),
      (
        'Workbench ABNF',
        ['lib/src/workbench/abnf_importer.dart'],
        'rule = 1*DIGIT / %x41-5A\n',
        0,
      ),
      (
        'Workbench ANTLR4',
        ['lib/src/workbench/antlr_importer.dart'],
        "grammar Demo; expr : INT '+' INT ; INT : [0-9]+ ;",
        0,
      ),
      (
        'Markdown',
        [
          'lib/src/markdown/grammar.dart',
          'lib/src/markdown/grammar/lexical.dart',
          'lib/src/markdown/grammar/inlines.dart',
          'lib/src/markdown/grammar/blocks.dart',
        ],
        '# Hello\n\nSome **bold** text.\n',
        0,
      ),
      (
        'Dart',
        [
          'lib/src/dart/grammar.dart',
          'lib/src/dart/grammar/lexical.dart',
          'lib/src/dart/grammar/types.dart',
          'lib/src/dart/grammar/patterns.dart',
          'lib/src/dart/grammar/expressions.dart',
          'lib/src/dart/grammar/statements.dart',
          'lib/src/dart/grammar/declarations.dart',
        ],
        'int add(int a, int b) => a + b;',
        0,
      ),
      (
        'Python',
        [
          'lib/src/python/grammar.dart',
          'lib/src/python/grammar/lexical.dart',
          'lib/src/python/grammar/patterns.dart',
          'lib/src/python/grammar/expressions.dart',
          'lib/src/python/grammar/declarations.dart',
          'lib/src/python/grammar/statements.dart',
        ],
        'x = 1 + 2\n',
        0,
      ),
    ];

    for (final (label, paths, sample, maxWarnings) in cases) {
      test('imports, PEG-round-trips, parses, and exports $label', () {
        final src = paths.map((p) => File(p).readAsStringSync()).join('\n\n');
        final model = importDartGrammar(src);
        check(model.rules).isNotEmpty;
        check(
          model.diagnostics.where(
            (d) => d.severity == DiagnosticSeverity.error,
          ),
        ).isEmpty;
        check(
          model.diagnostics
              .where((d) => d.severity == DiagnosticSeverity.warning)
              .length,
        ).isLessOrEqual(maxWarnings);

        final peg = printPeg(model);
        final reparsed = parsePeg(peg, name: model.name);
        check(
          reparsed.copyWith(startRule: model.startRule),
          because:
              '$label must round-trip through PEG without structural drift',
        ).equals(model.copyWith(diagnostics: const []));
        final compiled = compileGrammar(reparsed);
        check(
          compiled.diagnostics.where(
            (d) => d.severity == DiagnosticSeverity.error,
          ),
        ).isEmpty;
        check(compiled.isSafeToRun).isTrue;

        final pg = runPlayground(
          compiled,
          sample,
          collectTrace: false,
          collectProfile: false,
          collectBacktrack: false,
          collectProgress: false,
        );
        check(
          pg.succeeded,
          because: '$label failed to parse "$sample": ${pg.failureMessage}',
        ).isTrue;

        final exported = exportDartGrammar(reparsed);
        check(parseDart(exported).declarations).isNotEmpty;
      }, testOn: 'vm');
    }

    test('imports range starting at caret with ignoreCase without negating the class', () {
      const dartSrc = r'''
class RangeCaretDef extends GrammarDefinition<Object?> {
  @override
  Parser<Object?> start() => range('^', 'z', ignoreCase: true);
}
''';
      final model = importDartGrammar(dartSrc);
      final compiled = compileGrammar(model);
      check(compiled.diagnostics).isEmpty;
      check(runPlayground(compiled, '^').succeeded).isTrue;
      check(runPlayground(compiled, 'a').succeeded).isTrue;
      check(runPlayground(compiled, 'A').succeeded).isTrue;
      check(runPlayground(compiled, 'Z').succeeded).isTrue;
      check(runPlayground(compiled, '0').succeeded).isFalse;
    });

    test('decodes raw, triple-quoted, escaped, and interpolated literals', () {
      const dartSrc = r'''
class LiteralsDef extends GrammarDefinition<Object?> {
  static const _prefix = 'hi';
  static const _raw = r'\n\t';
  static const _esc = '\x41\u0042\u{1F600}\n\r\t\b\f\v\$';
  static const _tri = """ab
cd""";
  @override
  Parser<Object?> start() =>
      string('$_prefix!') &
      string(_raw) &
      string(_esc) &
      string(_tri) &
      char(String.fromCharCode(0x0A)) &
      digit().repeat(1, 3);
}
''';
      final model = importDartGrammar(dartSrc);
      check(model.ruleByName('start')).isNotNull();
      final seq = model.ruleByName('start')!.expression as SequenceExpr;
      check((seq.children[0] as StringLiteralExpr).value).equals('hi!');
      check((seq.children[1] as StringLiteralExpr).value).equals(r'\n\t');
      check((seq.children[2] as StringLiteralExpr).value)
          .equals('AB\u{1F600}\n\r\t\b\f\v\$');
      check((seq.children[3] as StringLiteralExpr).value).equals('ab\ncd');
      check((seq.children[4] as StringLiteralExpr).value).equals('\n');
    });

    test(
      'infers types across cast, pick, permute, separated, and optional',
      () {
        const dartSrc = r'''
class TypesDef extends GrammarDefinition<Object?> {
  Parser<int> num() => digit().plus().flatten().map(int.parse);
  Parser<Object?> casted() => ref0(num).cast<num>();
  Parser<Object?> castedList() => ref0(num).plus().castList<int>();
  Parser<Object?> picked() => (char('(') & ref0(num) & char(')')).pick(1);
  Parser<Object?> permuted() => (char('a') & char('b')).permute([1, 0]);
  Parser<Object?> sep() => ref0(num).plusSeparated(char(','));
  Parser<Object?> opt() => ref0(num).optional();
  Parser<Object?> look() => char('x').and();
  Parser<Object?> start() =>
      ref0(casted) / ref0(castedList) / ref0(picked) / ref0(permuted) /
      ref0(sep) / ref0(opt) / ref0(look);
}
''';
        final model = importDartGrammar(dartSrc);
        check(model.ruleByName('num')?.type).equals('int');
        check(model.ruleByName('casted')?.type).isNull;
        check(model.ruleByName('picked')?.type).isNull;
        check(model.ruleByName('sep')?.type).isNull;
        check(model.ruleByName('casted')?.expression).isA<ActionExpr>();
        check(model.ruleByName('castedList')?.expression).isA<ActionExpr>();
        check(model.ruleByName('picked')?.expression).isA<PickExpr>();
        check(model.ruleByName('permuted')?.expression).isA<PermuteExpr>();
        check(model.ruleByName('sep')?.expression).isA<SeparatedExpr>();
        check(model.ruleByName('opt')?.expression).isA<OptionalExpr>();
        check(model.ruleByName('look')?.expression).isA<LookaheadExpr>();
      },
    );
  });
}
