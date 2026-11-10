import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A <br> in an inline that a block splits stands at the end of its own
// line, as one in an inline that holds no block does. The lines of such an
// inline are laid out with its children, not the inline itself, as items,
// so the break was looked for under the inline and not found, and the
// breaks all took a box of the inline's (paulgraham.com's last cell,
// <font><br><br><a>RSS</a> feed<br><br><hr></font>).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('breaks in an inline split by a block stand on their lines', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div><span><br id="a"><br id="b">x<br id="c"><br id="d"><hr>'
      '</span></div>',
    );
    final rects = ClientRects(doc.layout);
    ui.Rect box(String id) => rects.of(doc.byId(id)).single;
    expect(box('a').top, closeTo(0, 0.01));
    expect(box('b').top, closeTo(10, 0.01));
    expect(box('c').top, closeTo(20, 0.01));
    expect(box('c').left, closeTo(10, 0.01));
    expect(box('d').top, closeTo(30, 0.01));
    expect(box('d').left, closeTo(0, 0.01));
    for (final id in ['a', 'b', 'c', 'd']) {
      expect(box(id).width, closeTo(0, 0.01));
      expect(box(id).height, closeTo(10, 0.01));
    }
  });
}
