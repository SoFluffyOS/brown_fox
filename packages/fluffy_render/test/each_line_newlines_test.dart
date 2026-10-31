import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `text-indent: each-line` indents every line a preserved newline starts
// inside one text node, as after a <br> (line probe: textindent i21).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('each line after a preserved newline is indented', () {
    final doc = layoutHtml(
      '<div id="d" style="width:200px;text-indent:30px each-line;'
      'white-space:pre-wrap">aa bb\ncc\ndd</div>',
    );
    final text = doc.arena.firstChildIdx[doc.byId('d')];
    final rects = ClientRects(doc.layout).textRects(text, 0, 11);
    final lefts = [
      for (final rect in rects)
        if (rect.width > 0) rect.left.round(),
    ];
    expect(lefts, [30, 30, 30]);
    final last = ClientRects(doc.layout).textRects(text, 9, 11).single;
    expect([last.left.round(), last.right.round()], [30, 50]);
  });
}
