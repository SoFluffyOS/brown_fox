import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A box whose content opens with an image, then text read the other way,
// takes no direction mark before its start edge: the image is neutral and
// takes the way of the block there, as in Chrome. Pinned by the first
// letter of the text after the image, the edge and the image went to the
// far side of that text, and the box came out 8px too wide (an icon and
// an Arabic name in a link of a left-to-right list, probe t473 u4).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an image opening a box stays on the side its block starts', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:16px/20px sans-serif">'
      '<div dir="ltr"><span id="a" style="margin:0 24px">'
      '<span style="margin-left:8px"><b id="b" '
      'style="display:inline-block;width:30px;height:10px"></b></span>'
      '<span id="t">אבג דהו</span></span></div>',
    );
    final rects = ClientRects(doc.layout);
    final box = rects.of(doc.byId('b')).single;
    final text = rects.of(doc.byId('t')).single;
    final link = rects.of(doc.byId('a')).single;
    expect(box.left, closeTo(24 + 8, 0.01));
    expect(text.left, closeTo(box.right, 0.01));
    expect(link.width, closeTo(8 + 30 + text.width, 0.01));
  });
}
