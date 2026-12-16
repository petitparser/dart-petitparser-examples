import 'package:petitparser_examples/gedcom.dart';
import 'package:test/scaffolding.dart';

import '../utils/checks.dart';

void main() {
  const highlighter = GedcomHighlighter();

  const source = '''
0 HEAD
1 CHAR UTF-8
0 @I1@ INDI
1 NAME Ada /Lovelace/
1 BIRT
2 DATE 10 DEC 1815
1 FAMS @F1@
1 _CUSTOM <tag> & "quote"
0 @F1@ FAM
1 WIFE @I1@
0 TRLR''';

  group('syntax highlighting', () {
    test('highlights levels, xrefs, tags, pointers, surnames, dates, and escapes HTML', () {
      final doc = parseGedcom(source);
      final html = highlighter.highlight(doc, source);

      check(html).contains('<span class="hl-level-0">0</span>');
      check(html).contains('<span class="hl-level">1</span>');
      check(html).contains('<span class="hl-xref" data-xref="I1">@I1@</span>');
      check(html).contains('<span class="hl-tag-record">INDI</span>');
      check(html).contains('<span class="hl-tag">NAME</span>');
      check(html).contains('<span class="hl-surname">/Lovelace/</span>');
      check(html).contains('<span class="hl-date">10 DEC 1815</span>');
      check(html)
          .contains('<span class="hl-pointer" data-xref="F1">@F1@</span>');
      check(html).contains('<span class="hl-tag-custom">_CUSTOM</span>');
      check(html).contains('&lt;tag&gt; &amp; &quot;quote&quot;');
    });

    test('highlights active record span when specified', () {
      final doc = parseGedcom(source);
      final ada = doc.individualById('I1')!;
      final html = highlighter.highlight(
        doc,
        source,
        activeStart: ada.start,
        activeStop: ada.stop,
      );
      check(html).contains('hl-active-record');
    });

    test('handles indented lines, plain names, suffixes, trailing text, and unclosed slashes', () {
      const tricky =
          '  0 @I1@ INDI\n  1 NAME Plain Name\n  1 NAME Ada /Byron/ Countess\n  1 NAME Ada /Lovelace\n\n';
      final doc = parseGedcom(tricky);
      final html = highlighter.highlight(doc, tricky);
      check(html).contains('<span class="hl-value">Plain Name</span>');
      check(html).contains(
        '<span class="hl-surname">/Byron/</span><span class="hl-value"> Countess</span>',
      );
      check(html).contains('<span class="hl-surname">/Lovelace</span>');

      // Record without explicit lineStop falls back to newline scan.
      final synthetic = GedcomDocument(
        records: [GedcomRecord(tag: 'HEAD', start: 0)],
      );
      check(highlighter.highlight(synthetic, '0 HEAD\n'))
          .contains('<span class="hl-tag-record">HEAD</span>');
    });

    test('handles empty input', () {
      check(highlighter.highlight(GedcomDocument(), '')).equals('');
    });
  });

  group('pointer click navigation', () {
    test('indexes pointer and xref spans for click navigation', () {
      final doc = parseGedcom(source);
      final spans = highlighter.pointerSpans(doc, source);
      check(spans).length.equals(4);

      final famsPtrOffset = source.indexOf('@F1@');
      final hit = highlighter.pointerAtOffset(doc, source, famsPtrOffset + 2);
      check(hit).isNotNull();
      check(hit!.targetId).equals('F1');
      check(hit.isDefinition).isFalse;

      final defOffset = source.indexOf('@I1@');
      final defHit = highlighter.pointerAtOffset(doc, source, defOffset + 1);
      check(defHit).isNotNull();
      check(defHit!.targetId).equals('I1');
      check(defHit.isDefinition).isTrue;

      check(highlighter.pointerAtOffset(doc, source, 0)).isNull;
    });

    test(
      'treats multiple spaces before @ID@ as a value rather than a pointer',
      () {
        const spaced = '0 @I1@ INDI\n0 @F1@ FAM\n1 HUSB   @I1@\n0 TRLR';
        final doc = parseGedcom(spaced);
        final spans = highlighter.pointerSpans(doc, spaced);
        check(spans.where((s) => !s.isDefinition)).isEmpty;
        check(highlighter.highlight(doc, spaced))
            .contains('<span class="hl-value">  @I1@</span>');
      },
    );
  });
}
