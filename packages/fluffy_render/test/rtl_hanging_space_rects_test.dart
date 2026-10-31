import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Preserved spaces that hang at the end of a line reading from the right
// stand on its left, and Chrome lists their box first, from the left (line
// probe: hangedge h16, h17).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the hanging spaces of a right-to-left line come first', () {
    final doc = layoutHtml(
      '<div id="d" style="width: 75px; direction: rtl; '
      'white-space: pre-wrap">אאא בבב   '
      'גגג</div>',
    );
    final text = doc.arena.firstChildIdx[doc.byId('d')];
    final rects = ClientRects(doc.layout).textRects(text, 0, 14);
    expect(rects.length, greaterThan(2));
    expect(rects[0].top, rects[1].top);
    expect(rects[0].right, lessThanOrEqualTo(rects[1].left + 0.01));
  });
}
