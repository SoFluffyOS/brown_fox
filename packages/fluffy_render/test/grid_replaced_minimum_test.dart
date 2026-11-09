import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A grid item's automatic minimum is its min-content width unless it is a
// scroll container. A canvas or picture clips its content (Chrome's
// user-agent sheet gives it `overflow: clip`, and `hidden` only clips it
// too) but never scrolls, so in Chrome a 300px canvas keeps its 1fr track
// 300px wide in a 200px grid and the next item starts at 300.
void main() {
  test('a replaced grid item keeps its min-content width as its minimum', () {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0}'
      '.g{display:grid;width:200px;grid-template-columns:1fr 1fr}'
      'canvas{height:20px}</style>'
      '<div class="g"><canvas width="300" height="20"></canvas>'
      '<div id="a">x</div></div>'
      '<div class="g"><canvas width="300" height="20" '
      'style="overflow:hidden"></canvas><div id="b">x</div></div>'
      '<div class="g" style="grid-template-columns:auto auto">'
      '<canvas width="300" height="20"></canvas><div id="c">x</div></div>',
    );
    double left(String id) => doc.layout.borderBoxInDocument(doc.byId(id)).left;
    expect(left('a'), 300);
    expect(left('b'), 300);
    expect(left('c'), 300);
  });
}
