import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An absolutely positioned child of a flex container without insets stands
// where the container's only item would, by justify-content and
// align-items, in a container that reads from the right as well: there the
// start of a row, and the start of a column's cross axis, is the right
// edge. Chrome centres the visually hidden label text of arwiki's menu
// buttons in them; it stood at their top right corner.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a flex container read from the right aligns an absolute child', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem" dir="rtl">'
      '<div id="x" style="display:flex;justify-content:center;'
      'align-items:center;width:30px;height:30px;border:1px solid;'
      'position:relative">'
      '<span id="a" style="position:absolute;width:1px;height:1px;'
      'margin:-1px"></span></div>'
      '<div id="y" style="display:flex;justify-content:flex-end;'
      'width:100px;height:20px;position:relative">'
      '<span id="b" style="position:absolute;width:10px;height:10px">'
      '</span></div>'
      '<div id="z" style="display:flex;flex-direction:column;width:100px;'
      'height:20px;position:relative">'
      '<span id="c" style="position:absolute;width:10px;height:10px">'
      '</span></div>',
    );
    final x = doc.rect('x');
    final y = doc.rect('y');
    final z = doc.rect('z');
    // Centred: 1px border, then (30 - (1 - 2)) / 2 to the margin box,
    // whose -1px margin puts the box 1px before it.
    expect(doc.rect('a'), [x[0] + 15.5, 15.5, 1, 1]);
    // flex-end of a row read from the right is its left edge.
    expect(doc.rect('b'), [y[0], 32, 10, 10]);
    // The cross axis of a column starts at the right edge.
    expect(doc.rect('c'), [z[0] + 90, 52, 10, 10]);
  });
}
