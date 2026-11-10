import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart' hide HitTester;

// An inline box with `position: relative` is moved by its offsets, and
// what it holds with it, its text and the inline blocks on its lines, as
// Chrome measures them; its line stays where it was (django's heading
// links, `position: relative; top: -0.17em`, measured 3px low).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a relatively positioned inline box is measured where it moves', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/20px Ahem">'
      '<div id="d">x<span id="s" style="position:relative;top:-6px;'
      'left:5px">x<span id="t" style="position:relative;top:2px">y</span>'
      '<i id="b" style="display:inline-block;width:10px;height:10px">'
      '</i></span></div>',
    );
    final rects = ClientRects(doc.layout);
    final span = rects.of(doc.byId('s')).single;
    final inner = rects.of(doc.byId('t')).single;
    final block = rects.of(doc.byId('b')).single;
    final line = rects.of(doc.byId('d')).single;
    // The line keeps its place and height.
    expect(line.top, 0);
    expect(line.height, 20);
    // Unmoved, the span would start at 10 and its text 5px down the line.
    expect(span.left, closeTo(15, 0.01));
    expect(span.top, closeTo(5 - 6, 0.01));
    // Moved with the span, and by its own offset too.
    expect(inner.left, closeTo(25, 0.01));
    expect(inner.top, closeTo(5 - 6 + 2, 0.01));
    // The inline block goes with the span: 30 across, its bottom on the
    // baseline at 13, 6 higher.
    expect(block.left, closeTo(35, 0.01));
    expect(block.top, closeTo(3 - 6, 0.01));
  });
}
