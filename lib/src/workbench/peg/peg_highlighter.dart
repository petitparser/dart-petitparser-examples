import '../escaping.dart';
import 'peg_lexer.dart';

/// Highlights Workbench PEG/EBNF [source] as 1:1 character-preserving HTML.
///
/// Always emits the exact characters of [source] (HTML-escaped) so the output
/// stays aligned with a transparent `<textarea>` overlay even on incomplete or
/// syntactically invalid input. When [selectedRule] is provided, its rule
/// definition and references receive selection highlight classes. Optionally
/// accepts pre-lexed [tokens] from `lexPeg(source)` to avoid re-lexing.
String highlightPegHtml(
  String source, {
  String? selectedRule,
  List<PegToken>? tokens,
}) {
  final out = StringBuffer();
  final resolvedTokens = tokens ?? lexPeg(source);
  final declaredRules = <String>{
    for (final token in resolvedTokens)
      if (token.kind == PegTokenKind.ruleDef) token.text(source),
  };

  void emitSpan(String cssClass, int start, int end, {String? ruleAttr}) {
    out
      ..write('<span class="')
      ..write(cssClass)
      ..write('"');
    if (ruleAttr != null) {
      out
        ..write(' data-hl-rule="')
        ..write(escapeHtmlAttr(ruleAttr))
        ..write('"');
    }
    out
      ..write('>')
      ..write(escapeHtmlText(source.substring(start, end)))
      ..write('</span>');
  }

  for (final token in resolvedTokens) {
    switch (token.kind) {
      case PegTokenKind.whitespace || PegTokenKind.other:
        out.write(escapeHtmlText(source.substring(token.start, token.end)));
      case PegTokenKind.comment:
        emitSpan('hl-comment', token.start, token.end);
      case PegTokenKind.string:
        emitSpan('hl-string', token.start, token.end);
      case PegTokenKind.charClass:
        emitSpan('hl-class', token.start, token.end);
      case PegTokenKind.codeBlock:
        emitSpan('hl-code', token.start, token.end);
      case PegTokenKind.keyword:
        emitSpan('hl-keyword', token.start, token.end);
      case PegTokenKind.ruleDef:
        final word = token.text(source);
        final cls = word == selectedRule
            ? 'hl-rule hl-rule-selected'
            : 'hl-rule';
        emitSpan(cls, token.start, token.end, ruleAttr: word);
      case PegTokenKind.param:
        emitSpan('hl-param', token.start, token.end);
      case PegTokenKind.type:
        emitSpan('hl-type', token.start, token.end);
      case PegTokenKind.dotMember:
        emitSpan('hl-modifier', token.start, token.end);
      case PegTokenKind.builtin:
        final word = token.text(source);
        if (declaredRules.contains(word)) {
          final cls = selectedRule != null && word == selectedRule
              ? 'hl-ref hl-ref-selected'
              : 'hl-ref';
          emitSpan(cls, token.start, token.end, ruleAttr: word);
        } else {
          emitSpan('hl-builtin', token.start, token.end);
        }
      case PegTokenKind.namedArg || PegTokenKind.operator:
        emitSpan('hl-op', token.start, token.end);
      case PegTokenKind.ref:
        final word = token.text(source);
        final cls = selectedRule != null && word == selectedRule
            ? 'hl-ref hl-ref-selected'
            : 'hl-ref';
        emitSpan(cls, token.start, token.end, ruleAttr: word);
      case PegTokenKind.number:
        emitSpan('hl-number', token.start, token.end);
      case PegTokenKind.assign:
        emitSpan('hl-assign', token.start, token.end);
    }
  }

  return out.toString();
}
