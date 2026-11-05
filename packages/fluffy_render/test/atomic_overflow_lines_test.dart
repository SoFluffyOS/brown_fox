import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Inline blocks wider than their line overflow it each on a line of its
// own, and the boxes between them wrap at the line's width, as Chrome lays
// them out: the widest of them does not widen every line.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String box(String id, int width) =>
      '<span id="$id" style="display:inline-block;width:${width}px;'
      'height:10px"></span>';

  test('boxes after a box too wide for the line wrap at the line', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/1 Ahem">'
      '<div style="width:100px">${box('a', 150)}${box('b', 30)}'
      '${box('c', 30)}${box('d', 200)}</div>',
    );
    expect(doc.rect('a')[1], 0);
    expect(doc.rect('b').take(2), [0, doc.rect('c')[1]]);
    expect(doc.rect('b')[1], greaterThan(5));
    expect(doc.rect('c')[0], 30);
    expect(doc.rect('d')[0], 0);
    expect(doc.rect('d')[1], greaterThan(doc.rect('b')[1]));
  });
}
