import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('the text-decoration shorthand sets the style and the thickness', () {
    final doc = StyledDocument(
      '<p id="a" style="text-decoration:underline wavy red 3px"></p>'
      '<p id="b" style="text-decoration:underline dotted;'
      'text-decoration:overline"></p>',
    );
    final a = doc.styleOfId('a');
    expect(a.decorationLine, DecorationLine.underline);
    expect(a.keywordOf(Prop.textDecorationStyle), Kw.wavy);
    expect(a.pxOf(Prop.textDecorationThickness), 3);
    expect(a.numberOf(Prop.textDecorationColor).toInt(), 0xFFFF0000);
    final b = doc.styleOfId('b');
    expect(b.keywordOf(Prop.textDecorationStyle), Kw.solid);
    expect(b.keywordOf(Prop.textDecorationThickness), Kw.auto);
  });

  test('decoration longhands are read and the underline ones inherit', () {
    final doc = StyledDocument(
      '<div id="p" style="text-underline-offset:0.5em;font-size:20px;'
      'text-underline-position:under;text-decoration-skip-ink:none;'
      'text-decoration-thickness:from-font;text-decoration-style:double;'
      'box-decoration-break:clone">'
      '<span id="c" style="text-decoration-thickness:20%"></span>'
      '<span id="w" style="-webkit-box-decoration-break:clone"></span></div>',
    );
    final p = doc.styleOfId('p');
    expect(p.pxOf(Prop.textUnderlineOffset), 10);
    expect(p.keywordOf(Prop.textDecorationThickness), Kw.fromFont);
    expect(p.keywordOf(Prop.textDecorationStyle), Kw.doubleLine);
    expect(p.keywordOf(Prop.boxDecorationBreak), Kw.clone);
    final c = doc.styleOfId('c');
    expect(c.pxOf(Prop.textUnderlineOffset), 10);
    expect(c.keywordOf(Prop.textUnderlinePosition), Kw.under);
    expect(c.keywordOf(Prop.textDecorationSkipInk), Kw.none);
    expect(c.percentOf(Prop.textDecorationThickness), 20);
    expect(c.keywordOf(Prop.textDecorationStyle), Kw.solid);
    expect(c.keywordOf(Prop.boxDecorationBreak), Kw.slice);
    expect(doc.styleOfId('w').keywordOf(Prop.boxDecorationBreak), Kw.clone);
  });
}
