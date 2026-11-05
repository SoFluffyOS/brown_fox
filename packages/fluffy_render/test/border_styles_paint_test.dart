import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const _box = 'margin:0;width:80px;height:50px';

/// The runs of [color] along row [y] from [left] up to [right].
int _runs(Pixels pixels, int y, int left, int right, int color) {
  var runs = 0;
  var inRun = false;
  for (var x = left; x < right; x++) {
    final ink = pixels.at(x, y) == color;
    if (ink && !inRun) runs++;
    inRun = ink;
  }
  return runs;
}

void main() {
  test('a dashed side lays whole dashes from corner to corner, the gaps '
      'stretched to fit, as Chrome does', () async {
    final doc = layoutHtml(
      '<div style="$_box;border:1px dashed black"></div>'
      '<div style="$_box;border:5px dashed black"></div>',
    );
    final pixels = await renderPixels(doc, width: 120, height: 120);
    // 82px: 17 dashes of 3 with gaps of 1.94; 90px: 6 dashes of 10 with
    // gaps of 6.
    expect(_runs(pixels, 0, 0, 82, 0xFF000000), 17);
    expect(_runs(pixels, 54, 0, 90, 0xFF000000), 6);
    expect(pixels.at(9, 54), 0xFF000000);
    expect(pixels.at(12, 54), 0xFFFFFFFF);
  });

  test(
    'dotted sides are square dots up to 3px and round ones past that',
    () async {
      final doc = layoutHtml(
        '<div style="$_box;border:6px dotted black"></div>',
      );
      final pixels = await renderPixels(doc, width: 120, height: 80);
      // The first dot is a circle in the corner: its middle inked, its
      // corner not.
      expect(pixels.at(3, 3), 0xFF000000);
      expect(pixels.at(0, 0) & 0xFF, greaterThan(0xC0));
    },
  );

  test(
    'inset, outset, groove and ridge shade their sides as Chrome does',
    () async {
      final doc = layoutHtml(
        '<div style="$_box;border:6px inset black"></div>'
        '<div style="$_box;border:8px groove #c00"></div>'
        '<div style="$_box;border:6px outset white"></div>',
      );
      final pixels = await renderPixels(doc, width: 120, height: 220);
      expect(pixels.at(40, 2), 0xFF545454);
      expect(pixels.at(40, 59), 0xFFA8A8A8);
      // Groove: the outer half sunk, the inner half raised.
      expect(pixels.at(48, 63), 0xFF780000);
      expect(pixels.at(48, 68), 0xFFFF0000);
      expect(pixels.at(48, 62 + 66 - 2), 0xFFFF0000);
      expect(pixels.at(40, 130 + 2), 0xFFFFFFFF);
      expect(pixels.at(40, 128 + 59), 0xFFABABAB);
    },
  );

  test('a double border is two whole-pixel stripes', () async {
    final doc = layoutHtml('<div style="$_box;border:6px double black"></div>');
    final pixels = await renderPixels(doc, width: 120, height: 80);
    expect(
      [for (var y = 0; y < 6; y++) pixels.at(40, y) == 0xFF000000],
      [
        true,
        true,
        false,
        false,
        true,
        true,
      ],
    );
  });

  test('a dashed outline is dashed', () async {
    final doc = layoutHtml(
      '<div style="$_box;margin:10px;outline:2px dashed black"></div>',
    );
    final pixels = await renderPixels(doc, width: 120, height: 80);
    expect(_runs(pixels, 8, 8, 92, 0xFF000000), greaterThan(5));
  });
}
