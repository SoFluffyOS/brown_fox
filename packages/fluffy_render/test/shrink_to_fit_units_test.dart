import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Boxes that shrink to fit their text are as wide as it in sixty-fourths
/// of a pixel, as Chrome keeps them, not rounded up to whole pixels. Ahem
/// draws every glyph a font size wide, so three glyphs at 10.5px are 31.5.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const text = 'font-size:10.5px';

  test('an inline block is as wide as its text', () {
    final document = layoutHtml(
      '<div><span id="a" style="display:inline-block;$text">aaa</span>'
      '<span id="b" style="display:inline-block;$text">b</span></div>',
    );
    expect(document.boxOf('a').width, 31.5);
    expect(document.boxOf('b').x, 31.5);
  });

  test('a float, a positioned box and a flex item are as wide as their '
      'text', () {
    final document = layoutHtml(
      '<div style="position:relative">'
      '<div id="f" style="float:left;$text">aaa</div>'
      '<div id="p" style="position:absolute;top:20px;$text">aaa a</div>'
      '</div>'
      '<div style="display:flex;margin-top:40px">'
      '<div id="i" style="$text">aaa</div><div id="j">b</div></div>',
    );
    expect(document.boxOf('f').width, 31.5);
    expect(document.boxOf('p').width, 52.5);
    expect(document.boxOf('i').width, 31.5);
    // The float stands beside the flex container, as in Chrome: the block
    // holding it collapses through, so it stands below the margin of the
    // container.
    expect(document.boxOf('j').x - document.boxOf('i').x, 31.5);
  });

  test('text in a box as wide as its text stays on one line', () {
    final document = layoutHtml(
      '<span id="a" style="display:inline-block;font-size:10.3px">'
      'aa bb cc</span>',
    );
    // The text engine keeps Ahem's advance at 10.3px in sixty-fourths too.
    expect(document.boxOf('a').width, closeTo(82.4, 0.05));
    expect(document.boxOf('a').height, 10);
  });
}
