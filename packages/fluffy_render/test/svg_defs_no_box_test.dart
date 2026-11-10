import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart' hide HitTester;

// What a `<defs>`, `<symbol>`, `<clipPath>` or another element that draws
// nothing itself holds is not shown where it stands, and has no box, as
// Chrome measures it: a rect inside a `<defs>` group inside a `<g>` was
// measured as drawn (the line probe's svg sprite).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('what a defs holds has no box', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<svg width="100" height="100"><defs><rect id="a" width="5" height="3"/>'
      '<g id="b"><circle id="c" cx="5" cy="5" r="4"/></g></defs>'
      '<clipPath id="k"><rect id="d" width="9" height="9"/></clipPath>'
      '<rect id="e" x="10" y="20" width="5" height="3"/></svg>'
      '<svg width="0" height="0"><defs><rect id="f" width="5" height="3"/>'
      '</defs></svg>',
    );
    final rects = ClientRects(doc.layout);
    for (final id in ['a', 'b', 'c', 'd', 'f']) {
      expect(rects.of(doc.byId(id)), isEmpty, reason: id);
    }
    final shown = rects.of(doc.byId('e')).single;
    expect([shown.left, shown.top, shown.width, shown.height], [10, 20, 5, 3]);
  });
}
