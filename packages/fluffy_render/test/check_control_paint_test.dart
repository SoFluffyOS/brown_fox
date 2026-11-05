import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Checkboxes and radio buttons drawn as Chrome on Linux draws them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Pixels> draw(String controls, {String css = ''}) async {
    final document = layoutHtml(
      '<!DOCTYPE html><style>input{position:absolute;margin:0;top:10px}'
      '$css</style>$controls',
      width: 100,
      height: 40,
    );
    return renderPixels(document, width: 100, height: 40);
  }

  test(
    'a checked checkbox is filled with the accent and a mark in the '
    'field colour, a disabled one in grey, an unchecked one bordered',
    () async {
      final pixels = await draw(
        '<input type="checkbox" checked style="left:10px">'
        '<input type="checkbox" checked disabled style="left:30px">'
        '<input type="checkbox" style="left:50px">',
      );
      // Its corner is inside the 2px rounding; a pixel in is accent.
      expect(pixels.at(11, 11), 0xFF0075FF);
      expect(pixels.at(31, 11), 0xFFD1D1D1);
      expect(pixels.at(50, 16), 0xFF767676);
      expect(pixels.at(56, 16), 0xFFFFFFFF);
    },
  );

  test('accent-color fills a checked checkbox, with a dark mark on a light '
      'accent, and a dark scheme its own colours', () async {
    final pixels = await draw(
      '<input type="checkbox" checked style="left:10px;accent-color:#ff0">'
      '<input type="checkbox" checked style="left:30px;color-scheme:dark">'
      '<input type="radio" checked style="left:50px;accent-color:#c00">',
    );
    expect(pixels.at(11, 11), 0xFFFFFF00);
    // The mark's elbow, 0.4 across and 0.7 down.
    expect(pixels.at(10 + 5, 10 + 9) & 0xFFFFFF, lessThan(0x404040));
    expect(pixels.at(31, 11), 0xFF99C8FF);
    // The dot of a checked radio button fills its middle.
    expect(pixels.at(56, 16), 0xFFCC0000);
  });
}
