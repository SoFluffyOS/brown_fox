import 'dart:ui' show Rect;

import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A flex scroller whose items start from its bottom or right, a reversed
/// main axis or `wrap-reverse` lines, scrolls back up or left over what
/// overflows on that side, as Chrome scrolls a chat log built with
/// `column-reverse` (probes t1168, t1171). The scroller is 200x60 inside a
/// 2px border and 3px padding; its items are 80x40.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const three = '<div></div><div></div><div></div>';

  Rect range(String style, {String items = three}) {
    final page = layoutHtml(
      '<div id="s" style="display:flex;width:200px;height:60px;'
      'border:2px solid;padding:3px;overflow:auto;$style">$items</div>',
      css:
          'body { margin: 0 } #s > div { flex: none; width: 80px; '
          'height: 40px }',
    );
    return page.layout.scrollRange(page.byId('s'));
  }

  test('column-reverse scrolls up over the first items', () {
    // The content ends 2 + 3 + 60 = 65 down; three items of 40 above it
    // start at -55, the top padding past them: 2 + 55 + 3 up.
    final reach = range('flex-direction:column-reverse');
    expect(reach.top, -60);
    expect(reach.bottom, 0);
    expect(reach.left, 0);
    expect(reach.right, 0);
  });

  test('a relatively moved item reaches further up', () {
    final reach = range(
      'flex-direction:column-reverse',
      items:
          '<div></div><div></div><div style="position:relative;top:-10px">'
          '</div>',
    );
    // Its box stands at -65, past the padding beyond the flow at -58.
    expect(reach.top, -67);
  });

  test('row-reverse scrolls left, rtl row-reverse right', () {
    // 240 wide in 200: the third item's left at 5 + 200 - 240 = -35,
    // the left padding past it.
    final reversed = range('flex-direction:row-reverse');
    expect(reversed.left, -40);
    expect(reversed.right, 0);
    final rtl = range('flex-direction:row-reverse;direction:rtl');
    expect(rtl.left, 0);
    expect(rtl.right, 40);
  });

  test('wrap-reverse rows scroll up, wrap-reverse columns left', () {
    // Two lines of 40 in 60, the second above the first: its top at -15.
    final rows = range('flex-wrap:wrap-reverse');
    expect(rows.top, -20);
    expect(rows.bottom, 0);
    // A column each, from the right: 240 in 200.
    final columns = range(
      'flex-wrap:wrap-reverse;flex-direction:column-reverse;height:50px',
    );
    expect(columns.left, -40);
    expect(columns.top, 0);
  });

  test('a column ending at its bottom keeps its origin at the top', () {
    final reach = range('flex-direction:column;justify-content:flex-end');
    expect(reach.top, 0);
    expect(reach.bottom, 0);
  });

  test('a script scrolls a column-reverse log back', () {
    final page = layoutHtml(
      '<div id="s" style="display:flex;flex-direction:column-reverse;'
      'width:200px;height:60px;overflow:auto"><div style="flex:none;'
      'height:50px"></div><div style="flex:none;height:50px"></div></div>',
      css: 'body { margin: 0 }',
    );
    final scroller = page.byId('s');
    expect(page.layout.setScroll(scroller, 0, -1000), isTrue);
    expect(page.layout.scrollOf(scroller).dy, -40);
  });
}
