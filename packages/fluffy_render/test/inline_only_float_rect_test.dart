import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An inline that holds nothing but a float makes an empty box on its line,
// past the float, as Chrome measures it: SQLite's logo link, an `<a>`
// around a floated picture, is a box of nothing at the picture's right.
// Here the link took the box of the block it stands in, the float's height
// and all.
void main() {
  test('an inline holding only a float is empty, past the float', () {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0;font:10px/20px Ahem}'
      '.f{float:left;width:200px;height:100px;margin:1px}</style>'
      '<div><a id="a" href="#"><span class="f"></span></a><div>x</div></div>',
    );
    final rects = ClientRects(doc.layout).of(doc.byId('a'));
    expect(rects, hasLength(1));
    expect(rects.single.left, 202);
    expect(rects.single.top, 0);
    expect(rects.single.width, 0);
    expect(rects.single.height, 0);
  });
}
