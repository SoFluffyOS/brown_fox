import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An inline split around a block it holds has the boxes of its pieces: an
// empty one on the line before the block, the block's own box, and an
// empty one after. An empty inline in it before the block, as Font
// Awesome's icon `<i>` in the Algolia link of its search, makes no line of
// its own, and Chrome's boxes for the link are the same; here the link
// took the box of the block it stands in, padding and all.
void main() {
  test('an empty inline before a block keeps its inline split around the '
      'block', () {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0;font:10px/20px Ahem}'
      '.w{padding-top:10px;width:180px}</style>'
      '<div class="w"><a id="a" href="#"><i></i><div id="d">x</div></a></div>'
      '<div class="w"><a id="b" href="#"><div id="e">x</div></a></div>',
    );
    final rects = ClientRects(doc.layout);
    List<ui.Rect> sized(String id) => [
      for (final rect in rects.of(doc.byId(id)))
        if (rect.width != 0 && rect.height != 0) rect,
    ];
    expect(sized('a'), [doc.layout.borderBoxInDocument(doc.byId('d'))]);
    expect(sized('b'), [doc.layout.borderBoxInDocument(doc.byId('e'))]);
  });
}
