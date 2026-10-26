import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A list item whose marker sits outside and finds no line to stand on, as
/// when it holds only a rule, gives the marker a line of its own at its
/// top, as Chrome does. In 10px Ahem a line is 10 tall.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css = 'ul { margin: 0 } hr { margin: 0 }';

  test('an item holding only a block without lines is a line tall', () {
    final document = layoutHtml(
      '<ul><li id="a"><hr></li><li id="b"><div style="height:3px"></div>'
      '</li><li id="c" style="list-style:none"><hr></li><li id="d">x</li>'
      '</ul>',
      css: css,
    );
    expect(document.boxOf('a').height, 10);
    expect(document.boxOf('b').height, 10);
    expect(document.boxOf('c').height, 2);
    expect(document.boxOf('d').y, 22);
  });

  test('the marker of such an item is drawn on that line', () async {
    final document = layoutHtml(
      '<ul><li><hr style="visibility:hidden"></li></ul>',
      css: css,
      width: 60,
      height: 20,
    );
    final pixels = await renderPixels(document, width: 60, height: 20);
    // The disc stands left of the item's 40px padding.
    expect(pixels.inkIn(0, 0, 40, 10), greaterThan(0));
  });
}
