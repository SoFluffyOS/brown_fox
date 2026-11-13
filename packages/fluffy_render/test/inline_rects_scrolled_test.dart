import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

ui.Rect _bounds(FluffyDocument page, String id) => ClientRects(
  page.layout,
).of(page.byId(id)).reduce((all, rect) => all.expandToInclude(rect));

/// The boxes of inline content move with the scroll of the box whose lines
/// hold it, as they do in a block inside that box (probe t931). Ahem
/// letters are 10px wide on 10px lines.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const scroller =
      'width:100px;height:50px;overflow:auto;font:10px/10px Ahem;'
      'white-space:nowrap';

  test('a span in the scroller\'s own lines moves with its scroll', () {
    final page = layoutHtml(
      '<div id="s" style="$scroller"><div style="height:60px"></div>'
      '<span id="a">XXXXXXXXXXXXXXXXXXXX</span> <b id="b">XX</b>'
      '<div style="height:200px"></div></div>',
    );
    final before = _bounds(page, 'a');
    final bold = _bounds(page, 'b');
    page.layout.setScroll(page.byId('s'), 50, 40);
    final after = _bounds(page, 'a');
    expect(after.left, before.left - 50);
    expect(after.top, before.top - 40);
    expect(_bounds(page, 'b').left, bold.left - 50);
  });

  test('as one in a block inside the scroller does', () {
    final page = layoutHtml(
      '<div id="s" style="$scroller"><div style="height:60px"></div>'
      '<div><span id="a">XXXXXXXXXXXXXXXXXXXX</span></div>'
      '<div style="height:200px"></div></div>',
    );
    final before = _bounds(page, 'a');
    page.layout.setScroll(page.byId('s'), 50, 40);
    final after = _bounds(page, 'a');
    expect(after.left, before.left - 50);
    expect(after.top, before.top - 40);
  });
}
