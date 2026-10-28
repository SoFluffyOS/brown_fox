import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// An inline box that reads from the right inside another, both split over
/// lines, keeps each box's edges at its own ends: the first fragment of the
/// outer box ends at its text and its own start edge, not at the edge of the
/// box inside it (checked with tool/line_probe.sh, page rtlboxes, row e16).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const edges =
      'margin:0 4px 0 9px;padding:0 3px 0 6px;border:solid;'
      'border-width:0 2px 0 5px';

  test('the outer box ends where its own text and edge do', () {
    final doc = layoutHtml(
      '<div id="d" style="width:130px;font:10px/10px Ahem;direction:rtl">'
      'אאא <b id="b" style="$edges">בבב '
      '<i id="i" style="$edges">גגג דדד ההה</i> ווו זזז</b> אאא</div>',
    );
    final rects = ClientRects(doc.layout);
    final outer = rects.of(doc.byId('b'));
    final inner = rects.of(doc.byId('i'));
    final text = doc.arena.firstChildIdx[doc.byId('b')];
    final words = rects.textRects(text, 0, 4);
    expect(outer.length, greaterThan(1));
    expect(inner.length, greaterThan(1));
    // The border and padding on the right of the start of the box.
    expect(outer.first.right, closeTo(words.first.right + 5, 0.01));
    // The inner box stands to the left of the words that come before it.
    expect(inner.first.right, lessThanOrEqualTo(words.first.left));
  });
}
