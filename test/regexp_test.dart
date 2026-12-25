import 'package:petitparser/petitparser.dart';
import 'package:petitparser/reflection.dart';
import 'package:petitparser_examples/regexp.dart';
import 'package:test/scaffolding.dart';

import 'utils/checks.dart';

extension NodeChecks on Subject<Node> {
  void isEqualToNode(Node expected) {
    equals(expected);
    has('hashCode', (n) => n.hashCode).equals(expected.hashCode);
    has('toString', (n) => n.toString()).equals(expected.toString());
  }
}

void expectedEqual(Node actual, Node expected) {
  check(actual).isEqualToNode(expected);
}

void main() {
  group('parser', () {
    final la = LiteralNode('a');
    final lb = LiteralNode('b');
    final lc = LiteralNode('c');
    final ld = LiteralNode('d');
    test('empty', () {
      expectedEqual(Node.fromString(r''), const EmptyNode());
      expectedEqual(Node.fromString(r'()'), const EmptyNode());
      expectedEqual(Node.fromString(r'(())'), const EmptyNode());
    });
    test('dot', () {
      expectedEqual(Node.fromString(r'.'), const DotNode());
      expectedEqual(Node.fromString(r'(.)'), const DotNode());
      expectedEqual(Node.fromString(r'((.))'), const DotNode());
    });
    test('literal', () {
      expectedEqual(Node.fromString(r'a'), la);
      expectedEqual(Node.fromString(r'(b)'), lb);
      expectedEqual(Node.fromString(r'((c))'), lc);
      expectedEqual(Node.fromString(r'(((d)))'), ld);
    });
    test('escape literals', () {
      expectedEqual(Node.fromString(r'\t'), LiteralNode('\t'));
      expectedEqual(Node.fromString(r'\n'), LiteralNode('\n'));
      expectedEqual(Node.fromString(r'\r'), LiteralNode('\r'));
      expectedEqual(Node.fromString(r'\f'), LiteralNode('\f'));
      expectedEqual(Node.fromString(r'\e'), LiteralNode('\x1b'));
    });
    test('escape classes', () {
      check(Node.fromString(r'\s')).isA<AlternationNode>();
      check(Node.fromString(r'\S')).isA<ComplementNode>();
      check(Node.fromString(r'\d')).isA<RangeNode>();
      check(Node.fromString(r'\D')).isA<ComplementNode>();
      check(Node.fromString(r'\w')).isA<AlternationNode>();
      check(Node.fromString(r'\W')).isA<ComplementNode>();
    });
    test('escape other', () {
      expectedEqual(Node.fromString(r'\.'), LiteralNode('.'));
      expectedEqual(Node.fromString(r'\\'), LiteralNode('\\'));
      expectedEqual(Node.fromString(r'\.'), LiteralNode('.'));
      expectedEqual(Node.fromString(r'\['), LiteralNode('['));
      expectedEqual(Node.fromString(r'\]'), LiteralNode(']'));
      expectedEqual(Node.fromString(r'\('), LiteralNode('('));
      expectedEqual(Node.fromString(r'\)'), LiteralNode(')'));
      expectedEqual(Node.fromString(r'\!'), LiteralNode('!'));
      expectedEqual(Node.fromString(r'\?'), LiteralNode('?'));
      expectedEqual(Node.fromString(r'\+'), LiteralNode('+'));
      expectedEqual(Node.fromString(r'\*'), LiteralNode('*'));
      expectedEqual(Node.fromString(r'\|'), LiteralNode('|'));
      expectedEqual(Node.fromString(r'\&'), LiteralNode('&'));
      expectedEqual(Node.fromString(r'\^'), LiteralNode('^'));
      expectedEqual(Node.fromString(r'\0'), LiteralNode('0'));
      expectedEqual(Node.fromString(r'\$'), LiteralNode('\$'));
      expectedEqual(Node.fromString(r'\a'), LiteralNode('a'));
      expectedEqual(Node.fromString(r'\z'), LiteralNode('z'));
    });
    test('start anchors', () {
      expectedEqual(Node.fromString(r'^'), const StartAnchorNode());
      expectedEqual(Node.fromString(r'(^)'), const StartAnchorNode());
    });
    test('end anchors', () {
      expectedEqual(Node.fromString(r'$'), const EndAnchorNode());
      expectedEqual(Node.fromString(r'($)'), const EndAnchorNode());
    });
    test('character classes', () {
      expectedEqual(Node.fromString(r'[a]'), la);
      expectedEqual(Node.fromString(r'[ab]'), AlternationNode(la, lb));
      expectedEqual(
        Node.fromString(r'[abc]'),
        AlternationNode(AlternationNode(la, lb), lc),
      );
      expectedEqual(Node.fromString(r'[a-c]'), RangeNode('a', 'c'));
      expectedEqual(Node.fromString(r'[\t-z]'), RangeNode('\t', 'z'));
      expectedEqual(Node.fromString(r'[^a]'), ComplementNode(la));
      expectedEqual(
        Node.fromString(r'[^ab]'),
        ComplementNode(AlternationNode(la, lb)),
      );
      expectedEqual(
        Node.fromString(r'[^abc]'),
        ComplementNode(AlternationNode(AlternationNode(la, lb), lc)),
      );
      expectedEqual(
        Node.fromString(r'[^a-c]'),
        ComplementNode(RangeNode('a', 'c')),
      );
      expectedEqual(Node.fromString(r'[\s]'), Node.fromString(r'\s'));
      expectedEqual(Node.fromString(r'[\d]'), Node.fromString(r'\d'));
      expectedEqual(Node.fromString(r'[\w]'), Node.fromString(r'\w'));
      expectedEqual(
        Node.fromString(r'[^/\s]'),
        ComplementNode(
          AlternationNode(LiteralNode('/'), Node.fromString(r'\s')),
        ),
      );
    });
    test('url pattern stops at whitespace', () {
      final nfa = Nfa.fromString(r'https?://[^/\s]+');
      final matches = nfa
          .allMatches('Visit https://dart.dev and http://example.org')
          .map((m) => m.group(0))
          .toList();
      check(matches).deepEquals(['https://dart.dev', 'http://example.org']);
    });
    test('invalid range throws ArgumentError', () {
      check(() => RangeNode('z', 'a')).throws<ArgumentError>();
      check(() => Node.fromString(r'[z-a]')).throws<ArgumentError>();
    });
    test('concatenation', () {
      expectedEqual(Node.fromString(r'ab'), ConcatenationNode(la, lb));
      expectedEqual(
        Node.fromString(r'abc'),
        ConcatenationNode(ConcatenationNode(la, lb), lc),
      );
    });
    test('alternation', () {
      expectedEqual(Node.fromString(r'a|b'), AlternationNode(la, lb));
      expectedEqual(
        Node.fromString(r'a|b|c'),
        AlternationNode(AlternationNode(la, lb), lc),
      );
    });
    test('intersection', () {
      expectedEqual(Node.fromString(r'a&b'), IntersectionNode(la, lb));
      expectedEqual(
        Node.fromString(r'a&b&c'),
        IntersectionNode(IntersectionNode(la, lb), lc),
      );
    });
    test('complement', () {
      expectedEqual(Node.fromString(r'!a'), ComplementNode(la));
    });
    test('optional', () {
      expectedEqual(Node.fromString(r'a?'), QuantificationNode(la, 0, 1));
    });
    test('star', () {
      expectedEqual(Node.fromString(r'a*'), QuantificationNode(la, 0, null));
    });
    test('plus', () {
      expectedEqual(Node.fromString(r'a+'), QuantificationNode(la, 1, null));
    });
    test('repeat 0 times', () {
      expectedEqual(Node.fromString(r'a{0}'), QuantificationNode(la, 0, 0));
    });
    test('repeat n times', () {
      expectedEqual(Node.fromString(r'a{1}'), QuantificationNode(la, 1, 1));
      expectedEqual(Node.fromString(r'a{23}'), QuantificationNode(la, 23, 23));
    });
    test('repeat n or more times', () {
      expectedEqual(Node.fromString(r'a{4,}'), QuantificationNode(la, 4, null));
      expectedEqual(
        Node.fromString(r'a{56,}'),
        QuantificationNode(la, 56, null),
      );
    });
    test('repeat up to n times', () {
      expectedEqual(Node.fromString(r'a{,7}'), QuantificationNode(la, 0, 7));
      expectedEqual(Node.fromString(r'a{,89}'), QuantificationNode(la, 0, 89));
    });
    test('repeat at lest n and at most m times', () {
      expectedEqual(Node.fromString(r'a{1,2}'), QuantificationNode(la, 1, 2));
      expectedEqual(
        Node.fromString(r'a{34,567}'),
        QuantificationNode(la, 34, 567),
      );
    });
    test('repeat invalid', () {
      check(() => Node.fromString('a{3,2}')).throws<RangeError>();
      check(() => QuantificationNode(la, -1)).throws<RangeError>();
      check(() => QuantificationNode(la, 5, 2)).throws<RangeError>();
      check(QuantificationNode(la, 1, 2).toString())
          .equals('QuantificationNode(LiteralNode(a), 1, 2)');
    });
    test('concat and or', () {
      expectedEqual(
        Node.fromString(r'ab|cd'),
        AlternationNode(ConcatenationNode(la, lb), ConcatenationNode(lc, ld)),
      );
      expectedEqual(
        Node.fromString(r'a(b|c)d'),
        ConcatenationNode(ConcatenationNode(la, AlternationNode(lb, lc)), ld),
      );
    });
    test('concat and repeat', () {
      expectedEqual(
        Node.fromString(r'ab+'),
        ConcatenationNode(la, QuantificationNode(lb, 1)),
      );
      expectedEqual(
        Node.fromString(r'(ab)+'),
        QuantificationNode(ConcatenationNode(la, lb), 1),
      );
    });
  });
  group('NFA', () {
    for (final testData in tests) {
      test('"${testData.pattern}" (${testData.expects.length})', () {
        if (testData.expects.isEmpty) {
          check(() => Node.fromString(testData.pattern).toNfa())
              .throws<Exception>();
          return;
        }
        final pattern = Nfa.fromString(testData.pattern);
        for (final expectData in testData.expects) {
          check(
            because:
                '"${testData.pattern}" '
                '${expectData.match ? 'matches' : 'does not match'} '
                '"${expectData.input}"',
            pattern.tryMatch(expectData.input, 0, expectData.input.length) ==
                expectData.input.length,
          ).equals(expectData.match);
        }
      });
    }
    test('unsupported', () {
      check(() => Node.fromString(r'a&b').toNfa()).throws<UnsupportedError>();
    });
    test('zero-quantification matches empty string and rejects non-empty', () {
      final nfa = Nfa.fromString(r'^a{0}$');
      check(nfa.tryMatch('', 0, 0)).equals(0);
      check(nfa.tryMatch('a', 0, 1)).equals(-1);

      final unanchored = Nfa.fromString('a{0}');
      check(unanchored.tryMatch('', 0, 0) == 0).isTrue;
      check(unanchored.tryMatch('a', 0, 1) == 1).isFalse;
    });
  });
  group('pattern', () {
    final pattern = Node.fromString(r'a+').toNfa();
    test('matchAsPrefix', () {
      final match = pattern.matchAsPrefix('aaa')!;
      check(match.pattern).equals(pattern);
      check(match.input).equals('aaa');
      check(match.start).equals(0);
      check(match.end).equals(3);
      check(match.groupCount).equals(0);
      check(match.group(0)).equals('aaa');
      check(match[0]).equals('aaa');
      check(match.groups([0, 1])).deepEquals(['aaa', null]);
    });
    test('matchAsPrefix with non-matching input', () {
      final noMatch = pattern.matchAsPrefix('baaa');
      check(noMatch).isNull;
    });
    test('matchAsPrefix with start index', () {
      final match = pattern.matchAsPrefix('baaa', 1)!;
      check(match.pattern).equals(pattern);
      check(match.input).equals('baaa');
      check(match.start).equals(1);
      check(match.end).equals(4);
      check(match.group(0)).equals('aaa');
    });
    test('allMatches', () {
      check(pattern.allMatches('').map((each) => each[0])).deepEquals([]);
      check(pattern.allMatches('a').map((each) => each[0])).deepEquals(['a']);
      check(pattern.allMatches('aa').map((each) => each[0])).deepEquals(['aa']);
      check(pattern.allMatches('aaa').map((each) => each[0]))
          .deepEquals(['aaa']);
      check(pattern.allMatches('baab').map((each) => each[0]))
          .deepEquals(['aa']);
      check(pattern.allMatches('babaab').map((each) => each[0]))
          .deepEquals(['a', 'aa']);
    });
    test('allMatches with start index', () {
      check(pattern.allMatches('babaab', 2).map((each) => each[0]))
          .deepEquals(['aa']);
      check(pattern.allMatches('babaab', 3).map((each) => each[0]))
          .deepEquals(['aa']);
      check(pattern.allMatches('babaab', 4).map((each) => each[0]))
          .deepEquals(['a']);
    });
    test('allMatches with zero-length matches', () {
      final starPattern = Node.fromString(r'a*').toNfa();
      check(starPattern.allMatches('').map((each) => each[0])).deepEquals(['']);
      check(starPattern.allMatches('b').map((each) => each[0]))
          .deepEquals(['', '']);
      check(starPattern.allMatches('baab').map((each) => each[0]))
          .deepEquals(['', 'aa', '', '']);
    });
    test('anchors matchAsPrefix', () {
      final startAnchor = Node.fromString(r'^a').toNfa();
      check(startAnchor.allMatches('a').map((each) => each[0]))
          .deepEquals(['a']);
      check(startAnchor.allMatches('ba').map((each) => each[0])).deepEquals([]);
      check(startAnchor.allMatches('ab').map((each) => each[0]))
          .deepEquals(['a']);
    });
    test('anchors allMatches', () {
      final endAnchor = Node.fromString(r'a$').toNfa();
      check(endAnchor.allMatches('a').map((each) => each[0])).deepEquals(['a']);
      check(endAnchor.allMatches('ba').map((each) => each[0]))
          .deepEquals(['a']);
      check(endAnchor.allMatches('ab').map((each) => each[0])).deepEquals([]);
      check(endAnchor.allMatches('babaa').map((each) => each[0]))
          .deepEquals(['a']);
    });
    test('RegexpMatch direct instantiation and typing', () {
      final nfa = Nfa.fromString('test');
      check(nfa).isA<RegexpPattern>();
      check(nfa).isA<Pattern>();

      final match = RegexpMatch(nfa, 'test string', 0, 4);
      check(match).isA<RegexpMatch>();
      check(match).isA<Match>();
      check(match.pattern).identicalTo(nfa);
      check(match.input).equals('test string');
      check(match.start).equals(0);
      check(match.end).equals(4);
      check(match.groupCount).equals(0);
      check(match.group(0)).equals('test');
      check(match[0]).equals('test');
      check(match.group(1)).isNull;
      check(match[1]).isNull;
      check(match.groups([0, 1])).deepEquals(['test', null]);
    });
    test('boundary behaviors and range checks', () {
      final RegexpPattern pattern = Nfa.fromString('abc');
      check(() => pattern.matchAsPrefix('abc', -1)).throws<RangeError>();
      check(() => pattern.matchAsPrefix('abc', 5)).throws<RangeError>();
      check(pattern.matchAsPrefix('abc', 3)).isNull;

      final RegexpPattern emptyPattern = Nfa.fromString('');
      final emptyMatch = emptyPattern.matchAsPrefix('abc', 3);
      check(emptyMatch).isNotNull();
      check(emptyMatch!.start).equals(3);
      check(emptyMatch.end).equals(3);
    });
  });
  group('regexpParser failures & malformed input', () {
    test('unclosed parenthesis', () {
      check(regexpParser).isFailure('(');
      check(regexpParser).isFailure('(a');
      check(regexpParser).isFailure('a(b');
      check(regexpParser).isFailure('a(b(c)');
      check(regexpParser).isFailure('((a)');
      check(() => Node.fromString('(')).throws<ParserException>();
      check(() => Node.fromString('(abc')).throws<ParserException>();
    });

    test('unexpected closing parenthesis', () {
      check(regexpParser).isFailure(')');
      check(regexpParser).isFailure('a)');
      check(regexpParser).isFailure('a)b');
      check(regexpParser).isFailure('((a)))');
      check(() => Node.fromString(')')).throws<ParserException>();
      check(() => Node.fromString('a)b')).throws<ParserException>();
    });

    test('character class sub-parser failures', () {
      final charClassParser = RegexpParserDefinition()
          .buildFrom(RegexpParserDefinition().charClass())
          .end();
      check(charClassParser).isFailure('[');
      check(charClassParser).isFailure('[a');
      check(charClassParser).isFailure('[a-z');
      check(charClassParser).isFailure('[^abc');
      check(charClassParser).isFailure('[]');
      check(charClassParser).isFailure('[^]');
    });

    test('escape sub-parser trailing slash failure', () {
      final escapeParser = RegexpParserDefinition()
          .buildFrom(RegexpParserDefinition().escape())
          .end();
      check(escapeParser).isFailure(r'\');
    });

    test('range sub-parser failures', () {
      final rangeParser = RegexpParserDefinition()
          .buildFrom(RegexpParserDefinition().range())
          .end();
      check(rangeParser).isFailure('{');
      check(rangeParser).isFailure('{1');
      check(rangeParser).isFailure('{1,');
      check(rangeParser).isFailure('{1,2');
      check(rangeParser).isFailure('{,5');
      check(rangeParser).isFailure('{abc}');
    });

    test('semantic range validation errors', () {
      check(() => Node.fromString('a{3,2}')).throws<RangeError>();
      check(() => Node.fromString('a{10,5}')).throws<RangeError>();
      check(() => Node.fromString(r'[z-a]')).throws<ArgumentError>();
      check(() => Node.fromString(r'[9-0]')).throws<ArgumentError>();
    });

    test('complement over epsilon NFAs', () {
      final alt = ComplementNode(
        AlternationNode(LiteralNode('a'), LiteralNode('b')),
      ).toNfa();
      check(alt.matchAsPrefix('c')?.group(0)).equals('c');
      check(alt.matchAsPrefix('a')).isNull;

      final opt = ComplementNode(QuantificationNode(LiteralNode('a'), 0, 1))
          .toNfa();
      check(opt.matchAsPrefix('b')?.group(0)).equals('b');
      check(opt.matchAsPrefix('a')).isNull;

      final concat = ComplementNode(
        ConcatenationNode(LiteralNode('a'), LiteralNode('b')),
      ).toNfa();
      check(concat.matchAsPrefix('a')?.group(0)).equals('a');
    });
  });
  test('linter', () {
    check(linter(regexpParser)).isEmpty;
  });
}

class Test {
  const new(this.pattern, [this.expects = const []]);

  final String pattern;
  final List<Expect> expects;
}

class Expect {
  const new(this.input, this.match);

  final String input;
  final bool match;
}

const tests = [
  Test(r'^$', [Expect('', true), Expect('a', false)]),
  // Basics
  Test(r'', [Expect('', true), Expect('a', false), Expect('ab', false)]),
  Test(r'.', [
    Expect('', false),
    Expect('a', true),
    Expect('b', true),
    Expect('aaa', false),
  ]),
  Test(r'\d+', [
    Expect('123', true),
    Expect('0', true),
    Expect('', false),
    Expect('abc', false),
  ]),
  Test(r'\s+', [
    Expect(' ', true),
    Expect('\t\n ', true),
    Expect('', false),
    Expect('a', false),
  ]),
  Test(r'\w+', [
    Expect('abc_123', true),
    Expect('ABC', true),
    Expect('', false),
    Expect('!', false),
  ]),
  Test(r'[a-z]+', [
    Expect('abc', true),
    Expect('xyz', true),
    Expect('A', false),
    Expect('1', false),
  ]),
  Test(r'[^0-9]+', [
    Expect('abc', true),
    Expect(' ', true),
    Expect('1', false),
    Expect('a1', false),
  ]),
  Test(r'\t', [Expect('\t', true)]),
  Test(r'\n', [Expect('\n', true)]),
  Test(r'\r', [Expect('\r', true)]),
  Test(r'\f', [Expect('\f', true)]),
  Test(r'\e', [Expect('\x1b', true)]),
  Test(r'a', [Expect('', false), Expect('aaa', false)]),
  Test(r'ab', [
    Expect('ab', true),
    Expect('', false),
    Expect('a', false),
    Expect('ax', false),
    Expect('xa', false),
    Expect('xb', false),
    Expect('abx', false),
    Expect('ba', false),
  ]),
  Test(r'a|b', [Expect('a', true), Expect('b', true), Expect('d', false)]),
  Test(r'a?', [
    Expect('', true),
    Expect('a', true),
    Expect('aa', false),
    Expect('aaa', false),
    Expect('aba', false),
    Expect('b', false),
  ]),
  Test(r'a*', [
    Expect('', true),
    Expect('aaaa', true),
    Expect('aa', true),
    Expect('aba', false),
  ]),
  Test(r'a+', [
    Expect('', false),
    Expect('a', true),
    Expect('aa', true),
    Expect('aaa', true),
    Expect('aba', false),
    Expect('b', false),
  ]),
  // Arbitrary ranges
  Test(r'a{3}', [
    Expect('', false),
    Expect('a', false),
    Expect('aa', false),
    Expect('aaa', true),
    Expect('aaaa', false),
  ]),
  Test(r'a{2,}', [
    Expect('', false),
    Expect('a', false),
    Expect('aa', true),
    Expect('aaa', true),
    Expect('aaaa', true),
  ]),
  Test(r'a{1,3}', [
    Expect('', false),
    Expect('a', true),
    Expect('aa', true),
    Expect('aaa', true),
    Expect('aaaa', false),
  ]),
  Test(r'a{,2}', [
    Expect('', true),
    Expect('a', true),
    Expect('aa', true),
    Expect('aaa', false),
  ]),
  // Anchors
  Test(r'^a', [Expect('a', true), Expect('ab', false), Expect('ba', false)]),
  Test(r'a$', [Expect('a', true), Expect('ba', false), Expect('ab', false)]),
  Test(r'^a$', [
    Expect('a', true),
    Expect('ab', false),
    Expect('ba', false),
    Expect('bab', false),
    Expect('aa', false),
  ]),
  // https://regex-generate.github.io/regenerate/
  Test(r'(b(ab*a)*b|a)*', [
    Expect('a', true),
    Expect('aa', true),
    Expect('bb', true),
    Expect('aaa', true),
    Expect('abb', true),
    Expect('bbaa', true),
    Expect('bbbb', true),
    Expect('abbaa', true),
    Expect('bbabb', true),
    Expect('baabaa', true),
    Expect('baabbb', true),
    Expect('abbbaab', true),
    Expect('baababb', true),
    Expect('bababaa', true),
    Expect('bababbb', true),
    Expect('bbabbaa', true),
    Expect('aaaabbaa', true),
    Expect('abaabaaa', true),
    Expect('abbbbabb', true),
    Expect('b', false),
    Expect('ab', false),
    Expect('ba', false),
    Expect('aab', false),
    Expect('aba', false),
    Expect('bbab', false),
    Expect('baaaa', false),
    Expect('babba', false),
    Expect('aaabbb', false),
    Expect('aababa', false),
    Expect('aabbba', false),
    Expect('abbaba', false),
    Expect('baabab', false),
    Expect('babaab', false),
    Expect('bababb', false),
    Expect('babbaa', false),
    Expect('babbba', false),
    Expect('aaaabaa', false),
    Expect('aabaaab', false),
    Expect('aabbbaa', false),
  ]),
  Test(r'(ab*)*', [
    Expect('a', true),
    Expect('aa', true),
    Expect('ab', true),
    Expect('aaa', true),
    Expect('aab', true),
    Expect('aba', true),
    Expect('aaaa', true),
    Expect('abaa', true),
    Expect('abba', true),
    Expect('aaaab', true),
    Expect('aabaa', true),
    Expect('aabba', true),
    Expect('abaab', true),
    Expect('abbab', true),
    Expect('abbba', true),
    Expect('abbbb', true),
    Expect('aaaaaa', true),
    Expect('aaabaa', true),
    Expect('aabbaa', true),
    Expect('b', false),
    Expect('ba', false),
    Expect('bb', false),
    Expect('baa', false),
    Expect('bab', false),
    Expect('baab', false),
    Expect('babab', false),
    Expect('babbb', false),
    Expect('bbbbb', false),
    Expect('baabba', false),
    Expect('baabbb', false),
    Expect('babbba', false),
    Expect('bbbaba', false),
    Expect('bbbabb', false),
    Expect('bbbbbb', false),
    Expect('baaabab', false),
    Expect('baababa', false),
    Expect('bababaa', false),
    Expect('babbaab', false),
    Expect('babbbbb', false),
  ]),
  Test(r'(b*ab*ab*a)*b*', [
    Expect('b', true),
    Expect('bb', true),
    Expect('aaa', true),
    Expect('bbb', true),
    Expect('bbbb', true),
    Expect('bbaaa', true),
    Expect('abbaba', true),
    Expect('abbbaa', true),
    Expect('babaab', true),
    Expect('bbaaba', true),
    Expect('aaabbbb', true),
    Expect('aababbb', true),
    Expect('aabbbba', true),
    Expect('ababbba', true),
    Expect('baababb', true),
    Expect('babbbaa', true),
    Expect('bbbaaab', true),
    Expect('bbbabaa', true),
    Expect('aabbbbba', true),
    Expect('a', false),
    Expect('aa', false),
    Expect('ab', false),
    Expect('ba', false),
    Expect('aab', false),
    Expect('aba', false),
    Expect('baab', false),
    Expect('aabbb', false),
    Expect('ababb', false),
    Expect('bbaab', false),
    Expect('bbbba', false),
    Expect('aabaab', false),
    Expect('aabbaa', false),
    Expect('abaaab', false),
    Expect('abbabb', false),
    Expect('baaaab', false),
    Expect('bbaaaa', false),
    Expect('aaaabba', false),
    Expect('aababab', false),
    Expect('aabbbbb', false),
  ]),
  // https://github.com/xysun/regex/blob/master/testing.py
  Test(r'(ab|a)(bc|c)', [Expect('abc', true), Expect('acb', false)]),
  Test(r'(ab)c|abc', [Expect('abc', true), Expect('ab', false)]),
  Test(r'(a*)(b?)(b+)', [Expect('aaabbbb', true), Expect('aaaa', false)]),
  Test(r'((a|a)|a)', [Expect('a', true), Expect('aa', false)]),
  Test(r'(a*)(a|aa)', [Expect('aaaa', true), Expect('b', false)]),
  Test(r'a(b)|c(d)|a(e)f', [Expect('aef', true), Expect('adf', false)]),
  Test(r'(a|b)c|a(b|c)', [Expect('ac', true), Expect('acc', false)]),
  Test(r'(a|b)c|a(b|c)', [Expect('ab', true), Expect('acc', false)]),
  Test(r'(a|b)*c|(a|ab)*c', [Expect('abc', true), Expect('bbbcabbbc', false)]),
  Test(r'a?(ab|ba)ab', [Expect('abab', true), Expect('aaabab', false)]),
  Test(r'(aa|aaa)*|(a|aaaaa)', [Expect('aa', true)]),
  Test(r'(a)(b)(c)', [Expect('abc', true)]),
  Test(r'((((((((((x))))))))))', [Expect('x', true)]),
  Test(r'((((((((((x))))))))))*', [Expect('xx', true)]),
  Test(r'a?(ab|ba)*', [Expect('ababababababababababababababababa', true)]),
  Test(r'a*a*a*a*a*b', [Expect('aaaaaaaab', true)]),
  Test(r'abc', [Expect('abc', true)]),
  Test(r'ab*c', [Expect('abc', true)]),
  Test(r'ab*bc', [Expect('abbc', true)]),
  Test(r'ab*bc', [Expect('abbbbc', true)]),
  Test(r'ab+bc', [Expect('abbc', true)]),
  Test(r'ab+bc', [Expect('abbbbc', true)]),
  Test(r'ab?bc', [Expect('abbc', true)]),
  Test(r'ab?bc', [Expect('abc', true)]),
  Test(r'ab|cd', [Expect('ab', true)]),
  Test(r'(a)b(c)', [Expect('abc', true)]),
  Test(r'a*', [Expect('aaa', true)]),
  Test(r'(a+|b)*', [Expect('ab', true)]),
  Test(r'(a+|b)+', [Expect('ab', true)]),
  Test(r'a|b|c|d|e', [Expect('e', true)]),
  Test(r'(a|b|c|d|e)f', [Expect('ef', true)]),
  Test(r'abcd*efg', [Expect('abcdefg', true)]),
  Test(r'(ab|ab*)bc', [Expect('abc', true)]),
  Test(r'(ab|a)b*c', [Expect('abc', true)]),
  Test(r'((a)(b)c)(d)', [Expect('abcd', true)]),
  Test(r'(a|ab)(c|bcd)', [Expect('abcd', true)]),
  Test(r'(a|ab)(bcd|c)', [Expect('abcd', true)]),
  Test(r'(ab|a)(c|bcd)', [Expect('abcd', true)]),
  Test(r'(ab|a)(bcd|c)', [Expect('abcd', true)]),
  Test(r'((a|ab)(c|bcd))(d*)', [Expect('abcd', true)]),
  Test(r'((a|ab)(bcd|c))(d*)', [Expect('abcd', true)]),
  Test(r'((ab|a)(c|bcd))(d*)', [Expect('abcd', true)]),
  Test(r'((ab|a)(bcd|c))(d*)', [Expect('abcd', true)]),
  Test(r'(a|ab)((c|bcd)(d*))', [Expect('abcd', true)]),
  Test(r'(a|ab)((bcd|c)(d*))', [Expect('abcd', true)]),
  Test(r'(ab|a)((c|bcd)(d*))', [Expect('abcd', true)]),
  Test(r'(ab|a)((bcd|c)(d*))', [Expect('abcd', true)]),
  Test(r'(a*)(b|abc)', [Expect('abc', true)]),
  Test(r'(a*)(abc|b)', [Expect('abc', true)]),
  Test(r'((a*)(b|abc))(c*)', [Expect('abc', true)]),
  Test(r'((a*)(abc|b))(c*)', [Expect('abc', true)]),
  Test(r'(a*)((b|abc))(c*)', [Expect('abc', true)]),
  Test(r'(a*)((abc|b)(c*))', [Expect('abc', true)]),
  Test(r'(a*)(b|abc)', [Expect('abc', true)]),
  Test(r'(a*)(abc|b)', [Expect('abc', true)]),
  Test(r'((a*)(b|abc))(c*)', [Expect('abc', true)]),
  Test(r'((a*)(abc|b))(c*)', [Expect('abc', true)]),
  Test(r'(a*)((b|abc)(c*))', [Expect('abc', true)]),
  Test(r'(a*)((abc|b)(c*))', [Expect('abc', true)]),
  Test(r'(a|ab)', [Expect('ab', true)]),
  Test(r'(ab|a)', [Expect('ab', true)]),
  Test(r'(a|ab)(b*)', [Expect('ab', true)]),
  Test(r'(ab|a)(b*)', [Expect('ab', true)]),
];
