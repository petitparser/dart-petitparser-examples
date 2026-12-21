/// Built-in starter grammar and example presets for the Grammar Workbench.
const newStarterGrammar = '''// New grammar
start = expr eof
expr = digit+
''';

const exprPreset = '''// Arithmetic expressions with precedence
start = expr eof
expr = term (('+' / '-') term)*
term = factor (('*' / '/') factor)*
factor = '-'.trim() factor / primary
primary = '('.trim() expr ')'.trim() / number
number = (digit+ ('.' digit+)?).flatten().trim()
''';

const jsonDartPreset = r'''
class JsonDefinition extends GrammarDefinition<Object?> {
  @override
  Parser<Object?> start() => ref0(value).end();

  Parser<Object?> value() => [
    ref0(object),
    ref0(array),
    ref0(stringToken),
    ref0(numberToken),
    ref0(trueToken),
    ref0(falseToken),
    ref0(nullToken),
  ].toChoiceParser();

  Parser<Map<String, Object?>> object() => ref0(objectElements)
      .skip(before: char('{').trim(), after: char('}').trim());
  Parser<Map<String, Object?>> objectElements() => ref0(objectElement)
      .starSeparated(char(',').trim())
      .map((list) => Map.fromEntries(list.elements));
  Parser<MapEntry<String, Object?>> objectElement() => seq3(
    ref0(stringToken),
    char(':').trim(),
    ref0(value),
  ).map3((key, _, value) => MapEntry(key, value));

  Parser<List<Object?>> array() => ref0(arrayElements)
      .skip(before: char('[').trim(), after: char(']').trim());
  Parser<List<Object?>> arrayElements() =>
      ref0(value).starSeparated(char(',').trim()).map((list) => list.elements);

  Parser<bool> trueToken() => string('true').trim().map((_) => true);
  Parser<bool> falseToken() => string('false').trim().map((_) => false);
  Parser<Object?> nullToken() => string('null').trim().map((_) => null);

  Parser<String> stringToken() => ref0(characterPrimitive)
      .star()
      .skip(before: char('"'), after: char('"'))
      .trim()
      .map((chars) => chars.join());
  Parser<String> characterPrimitive() => [
    ref0(characterNormal),
    ref0(characterEscape),
    ref0(characterUnicode),
  ].toChoiceParser();
  Parser<String> characterNormal() => pattern('^"\\');
  Parser<String> characterEscape() =>
      seq2(char('\\'), anyOf('"\\/bfnrt')).flatten();
  Parser<String> characterUnicode() =>
      seq2(string('\\u'), pattern('0-9A-Fa-f').timesString(4)).flatten();

  Parser<num> numberToken() => ref0(numberPrimitive)
      .flatten(message: 'number expected')
      .trim()
      .map(num.parse);
  Parser<void> numberPrimitive() => [
    char('-').optional(),
    [char('0'), digit().plus()].toChoiceParser(),
    [char('.'), digit().plus()].toSequenceParser().optional(),
    [anyOf('eE'), anyOf('-+').optional(), digit().plus()]
        .toSequenceParser()
        .optional(),
  ].toSequenceParser();
}
''';

const mathDartPreset = r'''
final mathParser = () {
  final builder = ExpressionBuilder<num>();
  builder
    ..primitive(
      seq3(
        digit().plus(),
        seq2(char('.'), digit().plus()).optional(),
        seq3(pattern('eE'), anyOf('+-').optional(), digit().plus()).optional(),
      ).flatten(message: 'number expected').trim().map(num.parse),
    )
    ..primitive(
      seq2(
        seq2(letter(), word().starString()).flatten().trim(),
        builder.loopback
            .starSeparated(char(',').trim())
            .skip(before: char('(').trim(), after: char(')').trim())
            .optional(),
      ).map2<num>((name, args) => 0),
    );
  builder.wrapper(char('(').trim(), char(')').trim(), (_, value, _) => value);
  builder.group().right(char('^').trim(), (a, _, b) => a);
  builder.group()
    ..prefix(char('+').trim(), (_, a) => a)
    ..prefix(char('-').trim(), (_, a) => -a);
  builder.group()
    ..left(char('*').trim(), (a, _, b) => a * b)
    ..left(char('/').trim(), (a, _, b) => a / b);
  builder.group()
    ..left(char('+').trim(), (a, _, b) => a + b)
    ..left(char('-').trim(), (a, _, b) => a - b);
  return builder.build().end();
}();
''';

const abnfDatePreset = '''; RFC 3339 Internet Date/Time (ABNF)
date-time       = full-date "T" full-time
full-date       = date-fullyear "-" date-month "-" date-mday
date-fullyear   = 4DIGIT
date-month      = 2DIGIT
date-mday       = 2DIGIT
full-time       = partial-time time-offset
partial-time    = time-hour ":" time-minute ":" time-second [time-secfrac]
time-hour       = 2DIGIT
time-minute     = 2DIGIT
time-second     = 2DIGIT
time-secfrac    = "." 1*DIGIT
time-offset     = "Z" / time-numoffset
time-numoffset  = ("+" / "-") time-hour ":" time-minute
''';

const antlrExprPreset =
    '''// ANTLR4 left-recursive expression grammar — inspect Cycles & Linter!
grammar Calc;

prog : expr EOF ;
expr : expr ('*' | '/') expr # MulDiv
     | expr ('+' | '-') expr # AddSub
     | INT                   # Int
     | '(' expr ')'          # Parens
     ;
INT  : [0-9]+ ;
WS   : [ \\t\\r\\n]+ -> skip ;
''';

const uriPreset = r'''// Simplified RFC 3986 URI grammar
start = (scheme ':')? ('//' authority)? path ('?' query)? ('#' fragment)? eof
scheme = letter [a-zA-Z0-9+.-]*
authority = (userinfo '@')? host (':' port)?
userinfo = [a-zA-Z0-9._~:%-]+
host = [a-zA-Z0-9.-]+
port = digit+
path = [a-zA-Z0-9._~:@!$&'()*+,;=/-]*
query = [a-zA-Z0-9._~:@!$&'()*+,;=/?-]*
fragment = [a-zA-Z0-9._~:@!$&'()*+,;=/?-]*
''';

const csvPreset = '''// RFC 4180 style CSV grammar
start = row % newline eof
row = field % ','
field = quoted / unquoted
quoted = '"' ( '""' / [^"] )* '"'
unquoted = [^,\\r\\n]*
''';

const sexpPreset = '''// S-Expressions
start = expr eof
expr = (list / atom).trim()
list = '(' expr* ')'
atom = number / string_lit / symbol
number = ('-'? digit+).flatten()
string_lit = ('"' ('\\\\' any / [^"\\\\])* '"').flatten()
symbol = [a-zA-Z_+\\-*/<>=!?]+.flatten()
''';

const leftRecPreset =
    '''// Intentional left recursion — inspect Cycles & Linter!
start = expr eof
expr = expr '+' term / term
term = digit+
''';

const presetSamples = <String, String>{
  'expr': '1 + 2 * (3 - 4)',
  'json': '{"name": "PetitParser", "year": 2010, "dynamic": true, "tags": ["peg", "dart"]}',
  'math': '3 * (x + 2) ^ -2',
  'abnf-date': '2026-12-20T14:32:09.25Z',
  'antlr-expr': '1+2*3',
  'uri': 'https://user@example.com:8080/grammars/peg?mode=live#railroad',
  'csv': 'language,year,style\nDart,2011,"multi-paradigm"\nSmalltalk,1980,OO',
  'sexp': '(define (square x) (* x x))',
  'leftrec': '1+2+3',
};
