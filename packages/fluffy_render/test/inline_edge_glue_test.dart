import 'dart:ui';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// The edge of an inline box, its margin, border and padding, stays with the
/// text it touches: a line breaks there only at a space, as Chrome has it
/// (checked with tool/line_probe.sh, page rtlboxes, rows e12 to e15).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<Rect> boxOf(String html) {
    final doc = layoutHtml(
      '<div style="width:100px;font:10px/10px Ahem">$html</div>',
    );
    return ClientRects(doc.layout).of(doc.byId('s'));
  }

  test('a start edge that does not fit goes down with its word', () {
    final box = boxOf('aaaaa <span id="s" style="padding-left:30px">bb</span>');
    expect(box.length, 1);
    expect(box.single.top, 10);
    expect(box.single.left, closeTo(0, 0.01));
    expect(box.single.right, closeTo(50, 0.01));
  });

  test('an end edge that does not fit goes down with its word', () {
    final box = boxOf(
      'aaa <span id="s" style="padding-right:30px">bbbb</span> c',
    );
    expect(box.length, 1);
    expect(box.single.top, 10);
    expect(box.single.left, closeTo(0, 0.01));
    expect(box.single.right, closeTo(70, 0.01));
  });

  test('an edge after a space may start a line', () {
    final box = boxOf(
      'aaaaaaaaa <span id="s" style="margin-left:30px">b</span>',
    );
    expect(box.single.top, 10);
    expect(box.single.left, closeTo(30, 0.01));
  });
}
