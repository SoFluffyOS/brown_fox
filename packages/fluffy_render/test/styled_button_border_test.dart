import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A button the page gives a background of its own is drawn by its CSS, not
// by the theme: its border is the user-agent sheet's, 2px outset in
// ButtonBorder, which is black (white in a dark scheme) in Chrome. Here
// the sheet's border colour is the grey Chrome's theme draws its own line
// in, so a styled button's outset border was shaded from that grey, 202
// and 33 where Chrome has 168 and 84 (distrowatch.com's Go buttons, on a
// cream background).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a styled button shades its sheet border from black', () async {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<input type="submit" value="" '
      'style="background:#fdffe3;width:50px;height:20px;display:block">'
      '<button style="background:#fdffe3;width:50px;height:20px;'
      'display:block"></button>',
    );
    final pixels = await renderPixels(doc, width: 80, height: 60);
    // Outset: the top and left sides lighter, the bottom and right darker.
    expect(pixels.at(25, 0), 0xFFA8A8A8);
    expect(pixels.at(25, 19), 0xFF545454);
    expect(pixels.at(25, 20), 0xFFA8A8A8);
    expect(pixels.at(25, 39), 0xFF545454);
  });
}
