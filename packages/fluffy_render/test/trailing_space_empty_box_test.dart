import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A space before an empty inline box at the end of a line is trimmed with
// the line's other trailing spaces, and the box stands where the space
// would have started; in the middle of a line the box stands after the
// space (headless Chrome; fontawesome.com's menu toggles, an icon, a space
// and an empty span, were a space wider).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  double leftOf(FluffyDocument doc, String id) =>
      ClientRects(doc.layout).of(doc.byId(id)).first.left;

  test('a space before an empty box at the end of a line takes no room', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div id="a" style="float:left"><a>X <span id="e"></span></a></div>'
      '<div id="b" style="float:left;clear:left"><a>X '
      '<span style="position:absolute">s</span> <span></span>\n</a></div>'
      '<div id="c" style="float:left;clear:left"><a>X <span> </span></a>'
      '</div></body>',
    );
    expect(doc.boxOf('a').width, 10);
    expect(doc.boxOf('b').width, 10);
    expect(doc.boxOf('c').width, 10);
    expect(leftOf(doc, 'e'), closeTo(10, 0.01));
  });

  test('in the middle of a line an empty box stands after the space', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div id="a" style="float:left">X <span id="e"></span>Y</div>'
      '</body>',
    );
    expect(doc.boxOf('a').width, 30);
    expect(leftOf(doc, 'e'), closeTo(20, 0.01));
  });

  test('a box holding only empty boxes is empty too', () {
    // landing's ticker: a label, a space and a box of empty spans.
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div id="a" style="float:left">X <span id="e"><span></span>'
      '<span><span></span></span></span></div></body>',
    );
    expect(doc.boxOf('a').width, 10);
    expect(leftOf(doc, 'e'), closeTo(10, 0.01));
  });
}
