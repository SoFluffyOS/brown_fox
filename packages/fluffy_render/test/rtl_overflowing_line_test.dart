import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

ui.Rect _bounds(FluffyDocument page, String id) => ClientRects(
  page.layout,
).of(page.byId(id)).reduce((all, rect) => all.expandToInclude(rect));

/// A line too wide for its block starts at the block's start edge and
/// overflows past its end, as in Chrome: in a block that reads from the
/// right, it ends at the right edge and sticks out to the left, whatever
/// `text-align` says (probe t982). Ahem letters are 10px wide on 10px lines.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const block = 'font:10px/10px Ahem;width:100px;margin-left:100px';

  test('a nowrap line of an rtl block overflows to the left', () {
    for (final align in ['', 'text-align:left', 'text-align:center']) {
      final page = layoutHtml(
        '<div dir="rtl" style="$block;white-space:nowrap;$align">'
        '<span id="s">XXXXX XXXXXXXXX</span></div>',
        css: 'body { margin: 0 }',
      );
      final span = _bounds(page, 's');
      expect(span.left, closeTo(50, 0.01), reason: align);
      expect(span.right, closeTo(200, 0.01), reason: align);
    }
  });

  test('as do a long word and a wide inline block', () {
    final page = layoutHtml(
      '<div dir="rtl" style="$block"><span id="w">XXXXXXXXXXXX</span></div>'
      '<div dir="rtl" style="$block;white-space:nowrap"><span id="b" '
      'style="display:inline-block;width:130px;height:10px"></span></div>',
      css: 'body { margin: 0 }',
    );
    expect(_bounds(page, 'w').left, closeTo(80, 0.01));
    expect(_bounds(page, 'b').left, closeTo(70, 0.01));
  });

  test('a line of an ltr block still overflows to the right', () {
    final page = layoutHtml(
      '<div style="$block;white-space:nowrap;text-align:right">'
      '<span id="s">XXXXX XXXXXXXXX</span></div>',
      css: 'body { margin: 0 }',
    );
    expect(_bounds(page, 's').left, closeTo(100, 0.01));
  });
}
