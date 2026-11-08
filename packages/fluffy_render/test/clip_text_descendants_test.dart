import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A box that clips its background to its text clips it to the shapes of
// all the text in it, a descendant's included, whatever color that text is
// drawn in, as Chrome cuts the background out with the text before it
// draws the content over it: text with a transparent fill in an inline
// block shows the background through it, and text with a color of its own
// is drawn in that color over it. Open Props' hero heading holds its words
// in inline blocks that way.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<int> centreOf(String child) async {
    final doc = layoutHtml(
      '<div style="background:linear-gradient(#0000ff,#0000ff);'
      '-webkit-background-clip:text;-webkit-text-fill-color:transparent;'
      'font-size:40px;line-height:40px">$child</div>',
      css: 'body { margin: 0 }',
      width: 100,
      height: 80,
    );
    final box = doc.boxOf('s');
    final px = await renderPixels(doc, width: 100, height: 80);
    // The middle of the first glyph, a 40px square in the test font.
    return px.at((box.x + 20).round(), (box.y + 20).round());
  }

  test('a transparent inline block shows the background', () async {
    expect(
      await centreOf('<span id="s" style="display:inline-block">X</span>'),
      0xFF0000FF,
    );
  });

  test('a transparent inline box shows the background', () async {
    expect(await centreOf('<span id="s">X</span>'), 0xFF0000FF);
  });

  test('a transparent block shows the background', () async {
    expect(await centreOf('<div id="s">X</div>'), 0xFF0000FF);
  });

  test('an inline box with a fill of its own is drawn in it', () async {
    expect(
      await centreOf(
        '<span id="s" style="-webkit-text-fill-color:#ff0000">X</span>',
      ),
      0xFFFF0000,
    );
  });

  test('an inline block with a fill of its own is drawn in it', () async {
    expect(
      await centreOf(
        '<span id="s" style="display:inline-block;'
        '-webkit-text-fill-color:#ff0000">X</span>',
      ),
      0xFFFF0000,
    );
  });
}
