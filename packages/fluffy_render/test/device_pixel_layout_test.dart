import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Chrome lays a page out in the pixels of the screen: on one of two pixels
/// to the CSS pixel it rounds fonts and keeps lengths there, so lines, sub-
/// and superscripts and text fields fall on half pixels. Ahem reaches 0.8em
/// above the baseline and 0.2em below, with no line gap.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument atScale(String html, double scale, {String css = ''}) {
    final document = layoutHtml(html, css: css);
    document.layout.deviceScale = scale;
    document.pump(400, 600);
    return document;
  }

  test("a line's normal height is the font's ascent and descent rounded in "
      "the screen's pixels", () {
    const html = '<div id="a" style="font-size:13.5px">x</div>';
    // 10.8 and 2.7 round to 11 and 3; at twice the size 21.6 and 5.4 round
    // to 22 and 5, a pixel of which goes below to keep the descent whole.
    expect(atScale(html, 1).boxOf('a').height, closeTo(14, 0.001));
    expect(atScale(html, 2).boxOf('a').height, closeTo(13.5, 0.001));
    // Back at scale 1 the page is laid out as before.
    final document = atScale(html, 2);
    document.layout.deviceScale = 1;
    document.pump(400, 600);
    expect(document.boxOf('a').height, closeTo(14, 0.001));
  });

  test('a subscript drops a fifth of its parent font and one pixel of the '
      'screen', () {
    const html =
        '<div style="font-size:20px;line-height:40px">x<span id="s" '
        'style="vertical-align:sub">y</span></div><div id="q" '
        'style="font-size:20px;line-height:40px">x<span id="p" '
        'style="vertical-align:super">z</span></div>';
    final one = atScale(html, 1);
    final two = atScale(html, 2);
    // Down 5 at scale 1, 4.5 at scale 2, which the line grows by.
    expect(two.boxOf('s').y - one.boxOf('s').y, closeTo(-0.5, 0.001));
    expect(one.boxOf('q').y, closeTo(45, 0.001));
    expect(two.boxOf('q').y, closeTo(44.5, 0.001));
    // Up 20 / 3 + 1 cut to a sixty-fourth at scale 1, 20 / 3 + 0.5 cut to
    // a hundred and twenty-eighth at scale 2, which the line grows by.
    expect(one.boxOf('q').height, closeTo(40 + 490 / 64, 0.0001));
    expect(two.boxOf('q').height, closeTo(40 + 917 / 128, 0.0001));
  });

  test("a text field's width counts its average character in the screen's "
      'pixels', () {
    const html = '<input id="f" style="font-size:13.333px;padding:0;border:0">';
    // A font with no widths of its own is taken to have Liberation Sans's:
    // its average, 7.73, counts as 8 at 13.333px, and with the widest,
    // 24.6 rounded, beyond one the field is 20 * 8 + 25 - 8 = 177 wide.
    // At twice the size the average 15.46 counts as it is and the widest
    // is 49: 20 * 15.46 + 49 - 15.46 = 342.67, rounded up to 343 pixels
    // of the screen.
    expect(atScale(html, 1).boxOf('f').width, closeTo(177, 0.001));
    expect(atScale(html, 2).boxOf('f').width, closeTo(171.5, 0.001));
  });
}
