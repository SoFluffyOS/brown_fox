import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A multi-column container shares out the lines of its paragraphs, not
// only its children whole: a paragraph goes on at the top of the next
// column, a plain block's lines with it, as Chrome fragments them, with at
// least two lines of a paragraph left at the foot of a column and two taken
// on. Each line here is a 10 by 20 box and a break, so no font decides
// where the lines fall; the places are headless Chrome's. Inter's feature
// list, one paragraph of lines in columns 18em wide, is three columns there,
// not one.
void main() {
  const css =
      'body { margin: 0 } '
      '.c { font-size: 0; width: 200px; column-gap: 16px } '
      '.b { display: inline-block; width: 10px; height: 20px; '
      'vertical-align: top }';

  String lines(int count, String prefix) => [
    for (var index = 0; index < count; index++)
      '<span class="b" id="$prefix$index"></span><br>',
  ].join();

  (double, double) at(FluffyDocument doc, String id) {
    final box = doc.boxOf(id);
    return (box.x, box.y);
  }

  test('a paragraph of seven lines takes four lines and three', () {
    final doc = layoutHtml(
      '<div class="c" id="c" style="columns:2">${lines(7, 'a')}</div>',
      css: css,
    );
    expect(doc.boxOf('c').height, 80);
    expect(at(doc, 'a3'), (0, 60));
    expect(at(doc, 'a4'), (108, 0));
    expect(at(doc, 'a6'), (108, 40));
  });

  test("a plain block's lines go on in the next column and its box spans "
      'both', () {
    final doc = layoutHtml(
      '<div class="c" style="columns:2"><div id="w">${lines(6, 'b')}</div>'
      '</div>',
      css: css,
    );
    expect(at(doc, 'b2'), (0, 40));
    expect(at(doc, 'b3'), (108, 0));
    final wrapper = doc.boxOf('w');
    expect((wrapper.width, wrapper.height), (200, 60));
  });

  test('a paragraph leaves no single line at the foot of a column', () {
    final doc = layoutHtml(
      '<div class="c" id="c" style="columns:2">'
      '<div style="height:30px"></div>${lines(3, 'c')}</div>',
      css: css,
    );
    expect(doc.boxOf('c').height, 60);
    expect(at(doc, 'c0'), (108, 0));
    expect(at(doc, 'c2'), (108, 40));
  });
}
