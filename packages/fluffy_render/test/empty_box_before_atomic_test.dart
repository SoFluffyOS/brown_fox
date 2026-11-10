import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An empty inline box with edges, then an image: the image may start the
// next line, as Chrome breaks there. The start edge of the empty box was
// still taken as the last thing written when the image came, and the
// break before it was kept, so the word before moved down with the box.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an image after an empty box with edges may start the next line', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div style="width:200px">aa <span id="w">xxxxxxxxxxxxx</span>'
      '<span style="margin:0 20px"></span>'
      '<b id="b" style="display:inline-block;width:30px;height:10px"></b>'
      '</div>',
    );
    final rects = ClientRects(doc.layout);
    // "aa xxxxxxxxxxxxx" and the empty box are 200 wide: the word stays,
    // the image goes to the next line.
    expect(rects.of(doc.byId('w')).single.top, 0);
    expect(rects.of(doc.byId('b')).single.left, closeTo(0, 0.01));
  });
}
