import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A <br> has the box Chrome gives it: no wider than a caret, where the line
// it ends stops, as tall as the text of the box it is in (line probe:
// floats f14b, rtlbreaks b22 to b24).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ui.Rect boxOf(FluffyDocument doc, String id) =>
      ClientRects(doc.layout).of(doc.byId(id)).single;

  test('a <br> stands where its line ends', () {
    final doc = layoutHtml(
      '<div style="width:200px;line-height:20px">aa bb<br id="b">cc</div>',
    );
    final box = boxOf(doc, 'b');
    expect([box.left, box.width, box.top, box.height].map((v) => v.round()), [
      50,
      0,
      5,
      10,
    ]);
  });

  test('a <br> in an inline box after a float stands where its line ends', () {
    final doc = layoutHtml(
      '<div style="width:200px"><span style="float:left;width:30px;'
      'height:30px"></span><b>aa<br id="b"></b>cc</div>',
    );
    final box = boxOf(doc, 'b');
    expect([box.left.round(), box.width.round()], [50, 0]);
  });

  test('a second <br> in a row stands on the empty line it ends', () {
    final doc = layoutHtml(
      '<div style="width:200px;line-height:20px">aa<br><br id="b">cc</div>',
    );
    final box = boxOf(doc, 'b');
    expect([box.left.round(), box.top.round()], [0, 25]);
  });
}
