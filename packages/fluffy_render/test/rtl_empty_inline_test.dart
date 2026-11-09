import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An empty inline before text stands where that text starts in the order
// it is read: the right edge of a first letter that reads from the right,
// the left edge of one that reads from the left, as Chrome puts it. It
// stood at the left edge of the letter whatever its direction, a letter's
// width into right-to-left text (arwiki's section anchors, the empty
// <span id> at the start of each heading).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an empty inline before right-to-left text stands at its right', () {
    final doc = layoutHtml(
      '<div style="width:200px;direction:rtl">'
      '<span id="e"></span><span id="t">אאא בבב</span></div>'
      '<div style="width:200px;direction:rtl">'
      '<span id="f"></span><span id="u">abc</span></div>',
    );
    final rects = ClientRects(doc.layout);
    final hebrew = rects.of(doc.byId('t')).single;
    final empty = rects.of(doc.byId('e')).single;
    expect(empty.width, 0);
    expect(empty.left, closeTo(hebrew.right, 0.01));
    final latin = rects.of(doc.byId('u')).single;
    final before = rects.of(doc.byId('f')).single;
    expect(before.left, closeTo(latin.left, 0.01));
  });
}
