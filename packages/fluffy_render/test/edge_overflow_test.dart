import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

ui.Rect _bounds(FluffyDocument page, String id) => ClientRects(
  page.layout,
).of(page.byId(id)).reduce((all, rect) => all.expandToInclude(rect));

/// The start edge of an inline box, or a `text-indent`, stays on the line
/// of the word it stands before even when the two together are wider than
/// the line, which they then overflow, as in Chrome (probes t1001 b / d,
/// t1005). Ahem letters and spaces are 10px wide on 10px lines;
/// the block is 100px wide.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const block = 'font:10px/10px Ahem;width:100px';

  FluffyDocument page(String html) =>
      layoutHtml(html, css: 'body { margin: 0 }');

  test('padding before a word that fits alone', () {
    final laid = page(
      '<div id="d" style="$block"><span id="a" style="padding-left:30px">'
      'XXXXXXXX</span> <span id="x">X</span></div>',
    );
    expect(laid.boxOf('d').height, closeTo(20, 0.01));
    expect(_bounds(laid, 'a').width, closeTo(110, 0.01));
    expect(_bounds(laid, 'x').top, closeTo(10, 0.01));
  });

  test('margin, border and padding after a first word', () {
    final laid = page(
      '<div id="d" style="$block">XX <span id="a" style="margin-left:10px;'
      'border-left:5px solid;padding:0 15px">XXXXXXXX</span> X</div>',
    );
    // XX on the first line, the box from its margin on the second.
    expect(laid.boxOf('d').height, closeTo(30, 0.01));
    final a = _bounds(laid, 'a');
    expect(a.top, closeTo(10, 0.01));
    expect(a.left, closeTo(10, 0.01));
    expect(a.width, closeTo(115, 0.01));
  });

  test('text-indent before a word wider than the line', () {
    final laid = page(
      '<div id="d" style="$block;text-indent:30px"><span id="a">'
      'XXXXXXXXXXXX</span> X X X X</div>',
    );
    expect(laid.boxOf('d').height, closeTo(20, 0.01));
    expect(_bounds(laid, 'a').left, closeTo(30, 0.01));
    expect(_bounds(laid, 'a').top, closeTo(0, 0.01));
  });
}
