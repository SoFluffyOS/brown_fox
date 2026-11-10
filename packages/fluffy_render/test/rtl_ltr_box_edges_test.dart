import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The margins of inline boxes that hold text read from the left stay
// beside that text in a paragraph read from the right, the left margin on
// the left, when the line wraps between the boxes, as Chrome keeps them.
// Written as neutral room, the first box's left margin went to the right
// end of the line, past the text read from the left, and the wrapped box
// took the margin of the box before it as well as its own.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('box edges stay with left-to-right text in a right-to-left line', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<style>span{margin:0 20px}</style>'
      '<div dir="rtl" style="width:300px;text-align:left">'
      '<span id="a">xxxxxxxx</span> <span id="b">xxxxxxxx</span> '
      '<span id="c">xx</span></div>',
    );
    final rects = ClientRects(doc.layout);
    double left(String id) => rects.of(doc.byId(id)).single.left;
    double top(String id) => rects.of(doc.byId(id)).single.top;
    expect(left('a'), closeTo(20, 0.01));
    expect(left('b'), closeTo(150, 0.01));
    expect(top('c'), closeTo(10, 0.01));
    expect(left('c'), closeTo(20, 0.01));
  });
}
