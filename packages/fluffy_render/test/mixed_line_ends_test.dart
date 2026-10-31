import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The space a line wraps at in text that reads against the paragraph stands
// at the end of the line, where it hangs, as the bidirectional rules and
// Chrome have it, not beside its own text taking room in the line (line
// probe: rtlboxes e14, hangedge h7 and h8).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  (int, int) extent(FluffyDocument doc, int node, int start, int end) {
    final rect = ClientRects(doc.layout).textRects(node, start, end).single;
    return (rect.left.round(), rect.right.round());
  }

  test('a left-to-right word ends a right-to-left line at its end', () {
    final doc = layoutHtml(
      '<div id="d" style="width: 95px; direction: rtl">'
      'אאא bbb ccc ddd</div>',
    );
    final text = doc.arena.firstChildIdx[doc.byId('d')];
    expect(extent(doc, text, 0, 3), (65, 95));
    expect(extent(doc, text, 4, 7), (25, 55));
  });

  test('a right-to-left word ends a left-to-right line at its end', () {
    final doc = layoutHtml(
      '<div id="d" style="width: 95px">'
      'aaa בבב גגג ddd</div>',
    );
    final text = doc.arena.firstChildIdx[doc.byId('d')];
    expect(extent(doc, text, 0, 3), (0, 30));
    expect(extent(doc, text, 4, 7), (40, 70));
  });
}
