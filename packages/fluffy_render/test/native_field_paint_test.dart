import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Text fields with the user agent's border drawn as Chrome's theme draws
/// them: a 1px border round the field, whatever width the border takes.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a text field is a 1px border in the scheme colour round its field, '
      "and a disabled one takes the theme's colours", () async {
    final document = layoutHtml(
      '<!DOCTYPE html><style>input{position:absolute;left:0;margin:0;'
      'width:40px}</style><div style="color-scheme:dark">'
      '<input style="top:0"><input disabled style="top:30px"></div>'
      '<input disabled style="top:60px">',
      width: 80,
      height: 90,
    );
    final pixels = await renderPixels(document, width: 80, height: 90);
    // Halfway down the left edge: the border, then the field where the
    // second pixel of the user agent's 2px inset border was.
    expect([pixels.at(0, 8), pixels.at(1, 8)], [0xFF858585, 0xFF3B3B3B]);
    expect([pixels.at(0, 38), pixels.at(1, 38)], [0xFF626262, 0xFF3B3B3B]);
    expect([pixels.at(0, 68), pixels.at(1, 68)], [0xFFD1D1D1, 0xFFF8F8F8]);
  });

  test('a text field the page gives a border of its own keeps it', () async {
    final document = layoutHtml(
      '<!DOCTYPE html><input style="position:absolute;left:0;top:0;'
      'margin:0;width:40px;border:3px solid #f00">',
      width: 80,
      height: 40,
    );
    final pixels = await renderPixels(document, width: 80, height: 40);
    expect([pixels.at(0, 8), pixels.at(2, 8)], [0xFFFF0000, 0xFFFF0000]);
  });

  test('a dark button keeps the 1px border of its theme, its colour its '
      'face, with no light and dark edges', () async {
    final document = layoutHtml(
      '<!DOCTYPE html><div style="color-scheme:dark;background:#000;'
      'position:absolute;inset:0"><button style="position:absolute;left:0;'
      'top:0;margin:0;width:40px;height:20px"></button></div>',
      width: 60,
      height: 30,
    );
    final pixels = await renderPixels(document, width: 60, height: 30);
    // Down the left edge and along the top: the face's colour, in from the
    // rounded corners.
    expect([pixels.at(0, 10), pixels.at(1, 10)], [0xFF6B6B6B, 0xFF6B6B6B]);
    expect([pixels.at(20, 0), pixels.at(20, 1)], [0xFF6B6B6B, 0xFF6B6B6B]);
  });

  test("a disabled button takes the theme's colours: translucent in a light "
      'scheme, opaque in a dark one', () async {
    final document = layoutHtml(
      '<!DOCTYPE html><style>button{position:absolute;left:0;margin:0;'
      'width:40px;height:20px}</style><button disabled style="top:0">'
      '</button><div style="color-scheme:dark"><button disabled '
      'style="top:30px"></button></div>',
      width: 80,
      height: 60,
    );
    final pixels = await renderPixels(document, width: 80, height: 60);
    expect([pixels.at(0, 10), pixels.at(5, 10)], [0xFFD0D0D0, 0xFFEEEEEE]);
    expect([pixels.at(0, 40), pixels.at(5, 40)], [0xFF363636, 0xFF363636]);
  });

  test("a text field's corner is a step of whole pixels, drawn without "
      'antialiasing as by the theme', () async {
    final document = layoutHtml(
      '<!DOCTYPE html><input style="position:absolute;left:0;top:0;'
      'margin:0;width:40px">',
      width: 60,
      height: 30,
    );
    final pixels = await renderPixels(document, width: 60, height: 30);
    expect(
      [pixels.at(0, 0), pixels.at(1, 0), pixels.at(0, 1), pixels.at(1, 1)],
      [0xFFFFFFFF, 0xFF767676, 0xFF767676, 0xFFFFFFFF],
    );
  });
}
