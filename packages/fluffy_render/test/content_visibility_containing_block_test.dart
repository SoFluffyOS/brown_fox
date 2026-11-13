import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

ui.Rect _bounds(FluffyDocument page, String id) => ClientRects(
  page.layout,
).of(page.byId(id)).reduce((all, rect) => all.expandToInclude(rect));

/// `content-visibility: auto` and `hidden` contain the layout of their box,
/// which makes it the containing block of the fixed and absolute boxes
/// inside it, as in Chrome (probes t941, t944, t962); `visible` does not,
/// nor does either on an inline box that wraps text.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String page(String visibility) =>
      '<div style="height:500px"></div><div style="margin-left:50px;'
      'width:200px;height:100px;padding:5px;border:3px solid;'
      'content-visibility:$visibility"><div id="f" style="position:fixed;'
      'left:10px;top:10px;width:30px;height:20px"></div><div id="a" '
      'style="position:absolute;right:0;bottom:0;width:30px;height:20px">'
      '</div></div>';

  for (final visibility in ['auto', 'hidden']) {
    test('$visibility holds the out-of-flow boxes inside it', () {
      final laid = layoutHtml(
        page(visibility),
        css: 'body { margin: 0 }',
        width: 800,
        height: 600,
      );
      final fixed = _bounds(laid, 'f');
      expect(fixed.left, closeTo(63, 0.01));
      expect(fixed.top, closeTo(513, 0.01));
      final placed = _bounds(laid, 'a');
      expect(placed.right, closeTo(263, 0.01));
      expect(placed.bottom, closeTo(613, 0.01));
    });
  }

  test('visible does not, nor does auto on an inline box', () {
    final visible = layoutHtml(
      page('visible'),
      css: 'body { margin: 0 }',
      width: 800,
      height: 600,
    );
    expect(_bounds(visible, 'f').topLeft, const ui.Offset(10, 10));
    final inline = layoutHtml(
      '<div style="height:500px"></div><span style="content-visibility:auto">'
      'text<span id="f" style="position:fixed;left:10px;top:10px;width:30px;'
      'height:20px"></span></span>',
      css: 'body { margin: 0 }',
      width: 800,
      height: 600,
    );
    expect(_bounds(inline, 'f').topLeft, const ui.Offset(10, 10));
  });
}
