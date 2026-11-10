import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An empty inline between two blocks, with no line of its own, is a point
// where its empty line would start, below the block before it, also in a
// block whose other inline content makes lines elsewhere: the lines of the
// block were taken to hold it, and it fell back to the block's top corner
// (sqlite.org's <a name="sponsors"> between a paragraph and a <div> of a
// body that holds text of its own, 400px above where Chrome has it).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an empty inline between blocks stands below the block before', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<span>text</span><div>block</div>'
      '<p id="p" style="margin:0">para</p><a id="a"></a><div>block</div>',
    );
    final rects = ClientRects(doc.layout);
    final a = rects.of(doc.byId('a')).single;
    final p = rects.of(doc.byId('p')).single;
    expect(a.top, closeTo(p.bottom, 0.01));
    expect(a.left, 0);
    expect(a.width, 0);
    expect(a.height, 0);
  });
}
