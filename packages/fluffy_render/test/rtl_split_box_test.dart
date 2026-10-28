import 'dart:ui';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// An inline box split over lines keeps its start edge on the first and its
/// end edge on the last, which are the right and the left side for a box
/// that reads from the right, as Chrome has it (checked with
/// tool/line_probe.sh, page rtlboxes, rows e11 to e18). Its margin is outside
/// its rects, its border and padding are in them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const edges =
      'margin:0 4px 0 9px;padding:0 3px 0 6px;border:solid;'
      'border-width:0 2px 0 5px';
  const words =
      'בבב גגג דדד '
      'ההה ווו זזז';
  const before = 'אאא';

  ({List<Rect> box, List<Rect> text}) split(String direction, String inner) {
    final doc = layoutHtml(
      '<div id="d" style="width:130px;font:10px/10px Ahem;'
      'direction:$direction">$before '
      '<span id="s" style="$edges">$inner</span> $before</div>',
    );
    final box = ClientRects(doc.layout).of(doc.byId('s'));
    final node = doc.arena.firstChildIdx[doc.byId('s')];
    final text = ClientRects(doc.layout).textRects(node, 0, inner.length);
    return (box: box, text: text);
  }

  test('a box that reads from the right starts on its right', () {
    final (:box, :text) = split('rtl', words);
    expect(box.length, greaterThan(2));
    expect(box.length, text.length);
    final last = box.length - 1;
    expect(box.first.left, closeTo(text.first.left, 0.01));
    expect(box.first.right, closeTo(text.first.right + 5, 0.01));
    expect(box.last.left, closeTo(text.last.left - 11, 0.01));
    expect(box.last.right, closeTo(text.last.right, 0.01));
    for (var index = 1; index < last; index++) {
      expect(box[index].left, closeTo(text[index].left, 0.01));
      expect(box[index].right, closeTo(text[index].right, 0.01));
    }
  });

  test('a box that reads from the left starts on its left', () {
    final (:box, :text) = split('ltr', 'aaa bbb ccc ddd eee fff ggg');
    expect(box.length, greaterThan(2));
    expect(box.first.left, closeTo(text.first.left - 11, 0.01));
    expect(box.first.right, closeTo(text.first.right, 0.01));
    expect(box.last.left, closeTo(text.last.left, 0.01));
    expect(box.last.right, closeTo(text.last.right + 5, 0.01));
  });

  test('one that stands on a line has both', () {
    final (:box, :text) = split('rtl', 'בב');
    expect(box.length, 1);
    expect(box.single.left, closeTo(text.single.left - 11, 0.01));
    expect(box.single.right, closeTo(text.single.right + 5, 0.01));
  });
}
