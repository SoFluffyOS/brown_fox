import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  test('perspective takes a length or none, not a percentage or a negative '
      'length, and is not inherited', () {
    final doc = StyledDocument(
      '<div id="a"><p id="b">x</p></div><div id="c"></div><div id="d"></div>'
      '<div id="e"></div>',
      extraCss:
          '#a { perspective: 2em; font-size: 10px } '
          '#c { perspective: 50% } '
          '#d { perspective: -5px } '
          '#e { perspective: 100px; perspective: none }',
    );
    final a = doc.styleOfId('a');
    expect(a.kindOf(Prop.perspective), ValueKind.length);
    expect(a.pxOf(Prop.perspective), 20);
    expect(doc.styleOfId('b').isNone(Prop.perspective), isTrue);
    expect(doc.styleOfId('c').isNone(Prop.perspective), isTrue);
    expect(doc.styleOfId('d').isNone(Prop.perspective), isTrue);
    expect(doc.styleOfId('e').isNone(Prop.perspective), isTrue);
    expect(doc.engine.uses3D, isTrue);
  });

  test('transform-style and backface-visibility are keywords', () {
    final doc = StyledDocument(
      '<div id="a"><p id="b">x</p></div><div id="c"></div>',
      extraCss:
          '#a { transform-style: preserve-3d; backface-visibility: hidden } '
          '#c { transform-style: bogus; backface-visibility: visible }',
    );
    final a = doc.styleOfId('a');
    expect(a.keywordOf(Prop.transformStyle), Kw.preserve3d);
    expect(a.keywordOf(Prop.backfaceVisibility), Kw.hidden);
    final b = doc.styleOfId('b');
    expect(b.keywordOf(Prop.transformStyle), Kw.flat);
    expect(b.keywordOf(Prop.backfaceVisibility), Kw.visible);
    expect(doc.styleOfId('c').keywordOf(Prop.transformStyle), Kw.flat);
  });

  test('a page without them is not marked as using 3D', () {
    final doc = StyledDocument(
      '<div id="a"></div>',
      extraCss: '#a { transform: rotateY(30deg) }',
    );
    expect(doc.engine.uses3D, isFalse);
  });
}
