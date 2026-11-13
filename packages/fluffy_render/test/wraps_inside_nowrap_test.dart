import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

ui.Rect _bounds(FluffyDocument page, String id) => ClientRects(
  page.layout,
).of(page.byId(id)).reduce((all, rect) => all.expandToInclude(rect));

/// A span set back to a white-space that wraps inside a `nowrap` or `pre`
/// block wraps at its own spaces, and the block's own text stays on its
/// line, as in Chrome (probe t1000 a-g). Ahem letters and spaces are 10px
/// wide on 10px lines; the block is 100px wide.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const block = 'font:10px/10px Ahem;width:100px';

  FluffyDocument page(String html) =>
      layoutHtml(html, css: 'body { margin: 0 }');

  test('a normal span in a nowrap block wraps', () {
    final laid = page(
      '<div id="d" style="$block;white-space:nowrap"><span id="a" '
      'style="white-space:normal">XX XX XX XX XX</span></div>',
    );
    expect(laid.boxOf('d').height, closeTo(20, 0.01));
    expect(_bounds(laid, 'a').width, closeTo(80, 0.01));
  });

  test('pre-wrap in a pre block wraps too', () {
    final laid = page(
      '<div id="d" style="$block;white-space:pre"><span id="a" '
      'style="white-space:pre-wrap">XX XX XX XX XX</span></div>',
    );
    expect(laid.boxOf('d').height, closeTo(20, 0.01));
  });

  test("the block's own text around the span stays whole", () {
    final laid = page(
      '<div id="d" style="$block;white-space:nowrap">XXX XXX <span id="a" '
      'style="white-space:normal">XX XX XX</span> XX<span id="b">X</span>'
      '</div>',
    );
    expect(laid.boxOf('d').height, closeTo(20, 0.01));
    // `XX XX` and the block's ` XX` after the span wrap to the second line
    // together: the break before ` XX` is the nowrap block's.
    final b = _bounds(laid, 'b');
    expect(b.top, closeTo(10, 0.01));
    expect(b.left, closeTo(80, 0.01));
  });

  test('a space of the block right after the span may wrap', () {
    // Chrome wraps at a space that follows text that wraps with only the
    // ends of boxes between (t1004 a / e), not after a no-wrap box opened
    // (t1004 g).
    final after = page(
      '<div style="$block;white-space:nowrap"><span style="white-space:'
      'normal">XX XX XX</span> XXXX <span id="b">XXXX</span></div>',
    );
    expect(_bounds(after, 'b').top, closeTo(10, 0.01));
    expect(_bounds(after, 'b').left, closeTo(50, 0.01));
    final opened = page(
      '<div style="$block">XX XX XX<span style="white-space:nowrap"> XXXX '
      '<span id="b">X</span></span></div>',
    );
    expect(_bounds(opened, 'b').top, closeTo(10, 0.01));
    expect(_bounds(opened, 'b').left, closeTo(80, 0.01));
  });

  test("the rects of the block's text kept whole cover it", () {
    final laid = page(
      '<div style="$block;white-space:nowrap"><span id="t">X-X/X-X</span> '
      '<span id="n" style="white-space:normal">XX XX XX</span></div>',
    );
    final rects = ClientRects(laid.layout).of(laid.byId('t'));
    expect(rects, hasLength(1));
    expect(rects.single.width, closeTo(70, 0.01));
    expect(_bounds(laid, 'n').top, closeTo(0, 0.01));
    expect(_bounds(laid, 'n').bottom, closeTo(20, 0.01));
  });

  test('a nowrap block with nothing that wraps stays one line', () {
    final laid = page(
      '<div id="d" style="$block;white-space:nowrap"><span id="a">XX XX XX XX '
      'XX</span> <span style="white-space:normal;display:inline-block">X X'
      '</span></div>',
    );
    expect(laid.boxOf('d').height, closeTo(10, 0.01));
  });
}
