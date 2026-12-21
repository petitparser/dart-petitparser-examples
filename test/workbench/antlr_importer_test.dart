import 'package:checks/checks.dart';
import 'package:petitparser/reflection.dart';
import 'package:petitparser_examples/workbench.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('AntlrGrammarDefinition', () {
    test('has zero linter issues', () {
      check(linter(AntlrGrammarDefinition().build())).isEmpty;
    });
  });

  group('importAntlrGrammar', () {
    test('imports ANTLR4 grammar and surfaces direct left recursion in Cycles & Linter', () {
      const g4 = '''
grammar Calc;

options { language = Java; }
@members { int x = 0; }

prog : expr EOF ;
expr
  : left=expr op=('*' | '/') right=expr # MulDiv
  | left=expr op=('+' | '-') right=expr # AddSub
  | INT                                 # Int
  | '(' expr ')'                        # Parens
  ;

INT : [0-9]+ ;
WS  : [ \\t\\r\\n]+ -> skip ;
''';
      final model = importAntlrGrammar(g4);
      check(model.name).equals('Calc');
      check(model.ruleByName('prog')).isNotNull();
      check(model.ruleByName('expr')).isNotNull();
      check(model.ruleByName('INT')).isNotNull();
      check(model.diagnostics.any((d) => d.severity == DiagnosticSeverity.info))
          .isTrue;

      final dg = buildDependencyGraph(model);
      check(dg.cycleRules).contains('expr');

      final compiled = compileGrammar(model);
      final exprAnalysis = compiled.analyzeRule('expr');
      check(exprAnalysis).isNotNull();
      check(exprAnalysis!.cycleSet).isNotEmpty;
      check(compiled.isSafeToRun).isFalse;
      check(compiled.lintIssues.any((i) => i.type == LinterType.error)).isTrue;
    });

    test(
      'imports PEG-safe ANTLR4 grammar with ranges, negation, and fragments',
      () {
        const g4 = r'''
lexer grammar Tokens;

fragment DIGIT : '0'..'9' ;
IDENT  : [a-zA-Z_] [a-zA-Z0-9_]* ;
STRING : '"' (~["\r\n])* '"' ;
NUMBER : DIGIT+ ('.' DIGIT+)? ;
LINE   : '//' .*? '\n' ;
''';
        final model = importAntlrGrammar(g4);
        check(model.name).equals('Tokens');
        final compiled = compileGrammar(model, startRule: 'STRING');
        check(compiled.isSafeToRun).isTrue;
        check(runPlayground(compiled, '"hello"').succeeded).isTrue;

        final numCompiled = compileGrammar(model, startRule: 'NUMBER');
        check(runPlayground(numCompiled, '3.14').succeeded).isTrue;

        // First non-fragment rule should be selected as startRule (not DIGIT).
        check(model.effectiveStartRule).equals('IDENT');

        // Lazy repeater `.*? '\n'` must stop at '\n', not consume to EOF.
        final lineCompiled = compileGrammar(model, startRule: 'LINE');
        check(runPlayground(lineCompiled, '// hello world\n').succeeded).isTrue;
      },
    );

    test('handles lexer rule refs followed by charsets, block comments, and element options', () {
      const g4 = r'''
grammar LexerEdge;

expr
  : <assoc=right> expr '^' expr
  | ID
  ;
fragment LETTER : [a-zA-Z_] ;
ID      : LETTER [a-zA-Z0-9_]* ;
COMMENT : '/*' .*? '*/' -> skip ;
CARET   : [^] ;
''';
      final model = importAntlrGrammar(g4);
      check(
        model.diagnostics.where((d) => d.severity == DiagnosticSeverity.error),
      ).isEmpty;
      check(model.ruleByName('expr')).isNotNull();
      check(model.ruleByName('ID')).isNotNull();

      final idCompiled = compileGrammar(model, startRule: 'ID');
      check(idCompiled.isSafeToRun).isTrue;
      check(runPlayground(idCompiled, 'foo_123').succeeded).isTrue;
      check(runPlayground(idCompiled, 'foo_123').matchedPosition).equals(7);

      final commentCompiled = compileGrammar(model, startRule: 'COMMENT');
      check(runPlayground(commentCompiled, '/* a * b */').succeeded).isTrue;

      final caretCompiled = compileGrammar(model, startRule: 'CARET');
      check(runPlayground(caretCompiled, '^').succeeded).isTrue;
      check(runPlayground(caretCompiled, 'a').succeeded).isFalse;
    });

    test('reports error on invalid ANTLR4 syntax', () {
      final bad = importAntlrGrammar('grammar ;;;');
      check(bad.rules).isEmpty;
      check(bad.diagnostics.first.severity).equals(DiagnosticSeverity.error);
    });

    test('handles spaced char ranges, comments in braces, and out-of-range \\u{...}', () {
      const g4 = r'''
grammar EdgeCases;
@members {
  // closing brace in line comment }
  /* closing brace in block comment } */
  int x = 1;
}
start : RANGE BAD_UNI ;
RANGE : 'a' .. 'z' ;
BAD_UNI : '\u{999999}' ;
''';
      final model = importAntlrGrammar(g4);
      check(
        model.diagnostics.where((d) => d.severity == DiagnosticSeverity.error),
      ).isEmpty;
      final rangeCompiled = compileGrammar(model, startRule: 'RANGE');
      check(runPlayground(rangeCompiled, 'm').succeeded).isTrue;
      check(runPlayground(rangeCompiled, '5').succeeded).isFalse;
    });
  });
}
