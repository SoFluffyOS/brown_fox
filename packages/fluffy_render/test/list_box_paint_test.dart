import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a select shown as a list box draws its options a row each, the '
      'selected one on grey, on a white field', () async {
    final document = layoutHtml(
      '<!DOCTYPE html><select id="s" size="3" style="position:absolute;'
      'left:0;top:0;margin:0;width:60px;height:62px;font:10px/10px Ahem">'
      '<option>a</option><option selected>b</option><option>c</option>'
      '</select><select style="position:absolute;left:70px;top:0;'
      'margin:0;width:20px"><option>d</option></select>',
      width: 100,
      height: 70,
    );
    final pixels = await renderPixels(document, width: 100, height: 70);
    // Rows of 13px inside the 1px border, whatever height the box has
    // (Ahem's 10px line is less than 1.2em, and a pixel of padding below):
    // the second is selected; its text starts 2px in, at the top of its
    // row; below the rows the field shows.
    expect(pixels.at(40, 10), 0xFFFFFFFF);
    expect(pixels.at(40, 20), 0xFFCECECE);
    expect(pixels.at(2, 20), 0xFFCECECE);
    expect(pixels.at(4, 18) & 0xFFFFFF, 0);
    expect(pixels.at(40, 31), 0xFFFFFFFF);
    expect(pixels.at(40, 51), 0xFFFFFFFF);
    expect(pixels.at(71, 2), 0xFFFFFFFF);
  });

  test("an option's text stands on its font's ascent below the top of its "
      'row, its padding below it', () async {
    final document = layoutHtml(
      '<!DOCTYPE html><select size="2" style="position:absolute;left:0;'
      'top:0;margin:0;font:10px Ahem"><option>a</option>'
      '<option>b</option></select>',
      width: 40,
      height: 40,
    );
    final pixels = await renderPixels(document, width: 40, height: 40);
    // Rows of 13 inside the 1px border: 1.2em, Ahem's 8 above the baseline
    // and 2 below at the top of it, and the pixel of padding under each
    // option.
    expect(pixels.at(5, 1) & 0xFFFFFF, 0);
    expect(pixels.at(5, 11), 0xFFFFFFFF);
    expect(pixels.at(5, 13), 0xFFFFFFFF);
    expect(pixels.at(5, 15) & 0xFFFFFF, 0);
  });
}
