import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

ui.Rect _bounds(FluffyDocument page, String id) => ClientRects(
  page.layout,
).of(page.byId(id)).reduce((all, rect) => all.expandToInclude(rect));

/// A relative inline box holds the absolutely positioned boxes inside it in
/// the padding box its fragments make, as in Chrome, whether or not another
/// box on the page writes vertically (probes t983, t984). Ahem letters are
/// 10px wide on 10px lines.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const block = 'font:10px/10px Ahem;width:300px';
  const placed = 'position:absolute;width:5px;height:5px';

  for (final (name, extra) in [
    ('without', ''),
    ('with', '<div style="writing-mode:vertical-rl;height:50px">V</div>'),
  ]) {
    test('an inline holds its absolute boxes $name vertical writing', () {
      final page = layoutHtml(
        '<div style="$block">XX <span style="position:relative">XXX'
        '<span id="a" style="$placed;left:0;top:0"></span>'
        '<span id="b" style="$placed;right:0;bottom:0"></span></span> XX</div>'
        '$extra',
        css: 'body { margin: 0 20px }',
      );
      final start = _bounds(page, 'a');
      expect(start.left, closeTo(50, 0.01));
      expect(start.top, closeTo(0, 0.01));
      final end = _bounds(page, 'b');
      expect(end.right, closeTo(80, 0.01));
      expect(end.bottom, closeTo(10, 0.01));
    });
  }

  test('also in a block that reads from the right', () {
    final page = layoutHtml(
      '<div dir="rtl" style="$block">XX <span style="position:relative">XXX'
      '<span id="a" style="$placed;left:0;top:0"></span></span> XX</div>'
      '<div style="writing-mode:vertical-lr;height:50px">V</div>',
      css: 'body { margin: 0 20px }',
    );
    // The span reads XXX from x 260 to 290 in the 300px line from the right.
    final start = _bounds(page, 'a');
    expect(start.left, closeTo(260, 0.01));
    expect(start.top, closeTo(0, 0.01));
  });
}
