import 'package:checks/checks.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('validateProductionName', () {
    test('accepts valid identifiers and rejects invalid or reserved ones', () {
      check(validateProductionName('expr')).isNull;
      check(validateProductionName('_rule-1')).isNull;
      check(validateProductionName('')).isNotNull();
      check(validateProductionName('123rule')).isNotNull();
      check(validateProductionName('a b')).isNotNull();
      check(validateProductionName('digit')).isNotNull();
      check(validateProductionName('eof')).isNotNull();
      check(validateProductionName('position')).isNotNull();
    });
  });

  group('renameProduction', () {
    test('renames rule declaration, references, and startRule while respecting parameter shadowing', () {
      final model = parsePeg('''
start = expr eof
expr = term ('+' term)*
wrap(term) = '(' term ')' / expr
term = digit+
''', name: 'Test').copyWith(startRule: 'start');

      final renamed = renameProduction(model, 'term', 'factor');
      check(renamed.ruleByName('term')).isNull;
      check(renamed.ruleByName('factor')).isNotNull();

      final exprPeg = printPegRule(renamed.ruleByName('expr')!);
      check(exprPeg).equals("expr = factor ('+' factor)*");

      // Inside wrap(term), parameter `term` must NOT be renamed to `factor`.
      final wrapPeg = printPegRule(renamed.ruleByName('wrap')!);
      check(wrapPeg).equals("wrap(term) = '(' term ')' / expr");

      // Renaming start updates startRule too.
      final renamedStart = renameProduction(renamed, 'start', 'entry');
      check(renamedStart.startRule).equals('entry');
      check(renamedStart.effectiveStartRule).equals('entry');
    });

    test('rejects unknown, invalid, reserved, or colliding names', () {
      final model = parsePeg('''
start = expr
expr = digit+
''');
      check(() => renameProduction(model, 'missing', 'x'))
          .throws<ArgumentError>();
      check(() => renameProduction(model, 'expr', '')).throws<ArgumentError>();
      check(() => renameProduction(model, 'expr', '1bad'))
          .throws<ArgumentError>();
      check(() => renameProduction(model, 'expr', 'digit'))
          .throws<ArgumentError>();
      check(() => renameProduction(model, 'expr', 'start'))
          .throws<ArgumentError>();
      check(renameProduction(model, 'expr', 'expr')).equals(model);
    });
  });

  group('renameProductionInPeg', () {
    test('preserves comments, formatting, strings, dot-modifiers, and parameter shadowing', () {
      const source = '''
// Keep term comment untouched
/* Block comment mentioning term */
start = term.trim(ws) 'term' [term] eof
wrap(term) = '(' term ')'
term = digit+.label('term')
ws = [ \\t]+
''';
      final updated = renameProductionInPeg(source, 'term', 'atom');
      check(updated).equals('''
// Keep term comment untouched
/* Block comment mentioning term */
start = atom.trim(ws) 'term' [term] eof
wrap(term) = '(' term ')'
atom = digit+.label('term')
ws = [ \\t]+
''');
    });

    test('preserves headers, members, types, actions, comments, and portable combinators', () {
      final model = parsePeg(r'''
// Doc
grammar MetaDef(dart)
header {
  import 'dart:math';
}
member {
  int x = 1;
}

start: int = (/* cmt */ term.pick(0).permute(0).map { int.parse }) eof

term<T>: T = digit+.flatten()
''');
      final renamed = renameProduction(model, 'term', 'num');
      check(renamed.definitionName).equals(model.definitionName);
      check(renamed.headers).deepEquals(model.headers);
      check(renamed.members).deepEquals(model.members);
      check(renamed.docComment).equals('Doc');
      check(renamed.ruleByName('num')!.generic).equals('T');
      check(renamed.ruleByName('num')!.type).equals('T');
      final startPeg = printPegRule(renamed.ruleByName('start')!);
      check(startPeg).contains('/* cmt */ num.pick(0).permute(0).map');

      final inlined = inlineProduction(renamed, 'num');
      check(inlined.ruleByName('num')).isNull;
      check(inlined.definitionName).equals(model.definitionName);
      check(printPegRule(inlined.ruleByName('start')!))
          .contains('digit+.flatten()');
    });

    test('handles named modifier argument labels without renaming them', () {
      const source = '''
start = before.skip(before: '(', after: ')')
before = digit+
''';
      final updated = renameProductionInPeg(source, 'before', 'num');
      check(updated).equals('''
start = num.skip(before: '(', after: ')')
num = digit+
''');
    });

    test('ignores code blocks and respects typed parameter shadowing', () {
      const source = '''
member {
  int term() => 1;
}
start = term.map { (x) => term(x) }
wrap(term: int): int = '(' term ')'
term = digit+
''';
      final updated = renameProductionInPeg(source, 'term', 'num');
      check(updated).equals('''
member {
  int term() => 1;
}
start = num.map { (x) => term(x) }
wrap(term: int): int = '(' term ')'
num = digit+
''');
    });

    test('respects shadowing with multiline typed headers', () {
      const src = '''
start = term
wrap(
  /* keep */ term: Map<String, int>,
): int = '(' term ')'
term = digit+
''';
      final updated = renameProductionInPeg(src, 'term', 'num');
      check(updated).equals('''
start = num
wrap(
  /* keep */ term: Map<String, int>,
): int = '(' term ')'
num = digit+
''');
    });

    test('renames references to rules that shadow built-in terminal names', () {
      const src = r'''
start = newline '+' newline
newline = '\r\n' / '\n'
''';
      check(renameProductionInPeg(src, 'newline', 'eol')).equals(r'''
start = eol '+' eol
eol = '\r\n' / '\n'
''');

      // Delegating rule `newline = newline` preserves the built-in body.
      const delegating = '''
start = newline
newline = newline
''';
      check(renameProductionInPeg(delegating, 'newline', 'eol')).equals('''
start = eol
eol = newline
''');
    });
  });

  group('inlineProduction', () {
    test('inlines non-recursive rule and removes its declaration', () {
      final model = parsePeg('''
start = sign num eof
sign = '+' / '-'
num = digit+
''');
      final inlined = inlineProduction(model, 'sign');
      check(inlined.ruleByName('sign')).isNull;
      check(inlined.rules).length.equals(2);
      final compiled = compileGrammar(inlined);
      check(runPlayground(compiled, '+42').succeeded).isTrue;
      check(runPlayground(compiled, '-7').succeeded).isTrue;
    });

    test('rejects recursive, parameterized, and missing rules', () {
      final model = parsePeg('''
start = expr eof
expr = '(' expr ')' / wrap(digit)
wrap(x) = '[' x ']'
''');
      check(() => inlineProduction(model, 'expr')).throws<ArgumentError>();
      check(() => inlineProduction(model, 'wrap')).throws<ArgumentError>();
      check(() => inlineProduction(model, 'missing')).throws<ArgumentError>();
    });

    test(
      'skips inlining when caller parameter would capture free reference',
      () {
        final model = parsePeg('''
start = bar(digit) eof
p = 'P'
foo = p
bar(p) = foo p
''');
        final inlined = inlineProduction(model, 'foo');
        // `foo` must remain declared and un-inlined inside `bar(p)`.
        check(inlined.ruleByName('foo')).isNotNull();
        final compiled = compileGrammar(inlined);
        check(runPlayground(compiled, 'P5').succeeded).isTrue;
      },
    );
  });

  group('removeUnusedProductions and sortProductions', () {
    test('removes unreachable rules and sorts keeping start first', () {
      final model = parsePeg('''
start = zeta alpha eof
zeta = 'z'
dead = 'x'
alpha = 'a'
''');
      final pruned = removeUnusedProductions(model);
      check(pruned.rules.map((r) => r.name).toList())
          .deepEquals(['start', 'zeta', 'alpha']);

      final sorted = sortProductions(pruned);
      check(sorted.rules.map((r) => r.name).toList())
          .deepEquals(['start', 'alpha', 'zeta']);
    });
  });

  group('extractProductionInPeg', () {
    test('extracts a valid sub-expression into a new rule', () {
      const src = "start = digit+ ('.' digit+)? eof\n";
      const sub = "('.' digit+)?";
      final start = src.indexOf(sub);
      final end = start + sub.length;
      final updated = extractProductionInPeg(src, start, end, 'fraction');
      check(updated).contains('start = digit+ fraction eof');
      check(updated).contains("fraction = ('.' digit+)?");
      final compiled = compileGrammar(parsePeg(updated));
      check(runPlayground(compiled, '12.34').succeeded).isTrue;
      check(runPlayground(compiled, '12').succeeded).isTrue;
    });

    test('forwards referenced formal parameters from enclosing rule', () {
      const src = '''
wrap(a, b) = '[' a ',' b ']'
start = wrap(digit, letter) eof
''';
      const sub = "a ',' b";
      final start = src.indexOf(sub);
      final end = start + sub.length;
      final updated = extractProductionInPeg(src, start, end, 'pair');
      check(updated).contains("wrap(a, b) = '[' pair(a, b) ']'");
      check(updated).contains("pair(a, b) = a ',' b");
      final compiled = compileGrammar(parsePeg(updated));
      check(runPlayground(compiled, '[1,a]').succeeded).isTrue;
    });

    test(
      'rejects invalid names, duplicates, headers, and malformed selections',
      () {
        const src = "start = 'a' 'b' eof\nother = 'x'\n";
        check(() => extractProductionInPeg(src, 8, 11, '123bad'))
            .throws<ArgumentError>();
        check(() => extractProductionInPeg(src, 8, 11, 'other'))
            .throws<ArgumentError>();
        check(() => extractProductionInPeg(src, 0, 5, 'extracted'))
            .throws<ArgumentError>();
        check(() => extractProductionInPeg(src, 8, 10, 'extracted'))
            .throws<ArgumentError>();
        check(() => extractProductionInPeg(src, 0, 0, 'extracted'))
            .throws<ArgumentError>();
      },
    );

    test('preserves next rule doc comments on extraction', () {
      const src = '''start = 'a' 'b' eof

// Documentation for next rule.
next = 'x'
''';
      const sub = "'a' 'b'";
      final start = src.indexOf(sub);
      final updated = extractProductionInPeg(
        src,
        start,
        start + sub.length,
        'pair',
      );
      check(updated).contains(
        "start = pair eof\n\npair = 'a' 'b'\n\n// Documentation for next rule.\nnext = 'x'",
      );
    });

    test('rejects selections that cross operator precedence boundaries', () {
      const choiceSrc = "start = 'a' / 'b' 'c' eof\n";
      const badChoice = "'a' / 'b'";
      final cStart = choiceSrc.indexOf(badChoice);
      check(
        () => extractProductionInPeg(
          choiceSrc,
          cStart,
          cStart + badChoice.length,
          'bad',
        ),
      ).throws<ArgumentError>();

      const repeatSrc = 'start = digit letter+ eof\n';
      const badRepeat = 'digit letter';
      final rStart = repeatSrc.indexOf(badRepeat);
      check(
        () => extractProductionInPeg(
          repeatSrc,
          rStart,
          rStart + badRepeat.length,
          'bad',
        ),
      ).throws<ArgumentError>();
    });
  });
}
