import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const css = 'input { padding: 0; border: 0; font-size: 20px }';

  test('a text input is as tall as its line-height when that is larger', () {
    final doc = layoutHtml(
      '<input id="a"><input id="b" style="line-height:40px">'
      '<input id="c" style="line-height:10px">',
      css: css,
    );
    expect(doc.boxOf('b').height, 40);
    expect(doc.boxOf('c').height, doc.boxOf('a').height);
  });

  test('a button takes exactly the line-height it is given', () {
    final doc = layoutHtml(
      '<input id="a" type="submit" value="x" style="line-height:40px">'
      '<input id="b" type="submit" value="x" style="line-height:10px">',
      css: css,
    );
    expect(doc.boxOf('a').height, 40);
    expect(doc.boxOf('b').height, 10);
  });

  test('a text input is a little wider than size times the average glyph', () {
    final doc = layoutHtml('<input id="a" size="10">', css: css);
    // Chrome's width for Liberation Sans, the font of its sans-serif.
    expect(doc.boxOf('a').width, closeTo((10 * 0.574 + 1.795) * 20, 0.01));
  });

  test('an input button is as wide as its label in its font', () {
    final doc = layoutHtml(
      '<input id="a" type="submit" value="abcd">'
      '<input id="b" type="reset">',
      css: css,
    );
    // Ahem draws every glyph a font size wide.
    expect(doc.boxOf('a').width, closeTo(80, 0.5));
    expect(doc.boxOf('b').width, closeTo(100, 0.5));
  });

  test('text beside a control sits on the baseline of the control text', () {
    final doc = layoutHtml(
      '<div id="d" style="font-size:20px"><input id="a" '
      'style="line-height:60px"> after</div>',
      css: css,
    );
    // Hanging off the bottom edge would add the descent below a 60px box.
    expect(doc.boxOf('d').height, closeTo(60, 0.5));
    expect(doc.boxOf('a').y, 0);
  });
}
