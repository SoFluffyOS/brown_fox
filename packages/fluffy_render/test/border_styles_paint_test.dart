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

  test("a double border's stripes are whole pixels of the screen: 5px at "
      'scale 2 splits as 3, 4 and 3 of its pixels', () async {
    final doc = layoutHtml('<div style="$_box;border:5px double black"></div>');
    final pixels = await renderPixels(doc, width: 120, height: 80, scale: 2);
    expect(
      [for (var y = 0; y < 10; y++) pixels.at(80, y) == 0xFF000000],
      [true, true, true, false, false, false, false, true, true, true],
    );
  });

  test('a dashed outline is dashed', () async {
    final doc = layoutHtml(
      '<div style="$_box;margin:10px;outline:2px dashed black"></div>',
    );
    final pixels = await renderPixels(doc, width: 120, height: 80);
    expect(_runs(pixels, 8, 8, 92, 0xFF000000), greaterThan(5));
  });

  test(
    'a rounded dashed border starts its first dash where the top side '
    'leaves the top left corner',
    () async {
      final doc = layoutHtml(
        '<div style="$_box;border:2px dashed black;border-radius:10px"></div>',
      );
      final pixels = await renderPixels(doc, width: 120, height: 80);
      // The line through the middle leaves the corner at x 10, and its
      // dashes are 6 long.
      expect(pixels.at(11, 1), 0xFF000000);
      expect(pixels.at(15, 1), 0xFF000000);
      expect(pixels.at(18, 1), 0xFFFFFFFF);
    },
  );

  test(
    'dashes are shaped by the device pixels a side is thick: 2px at device '
    'scale 2 is dashed as 4 device pixels are',
    () async {
      final doc = layoutHtml(
        '<div style="margin:0;width:58px;height:20px;'
        'border:2px dashed black"></div>',
      );
      final pixels = await renderPixels(doc, width: 80, height: 40, scale: 2);
      // 124 device pixels: 11 dashes of 8 with gaps of 3.6.
      expect(pixels.at(5, 1), 0xFF000000);
      expect(pixels.at(9, 1), 0xFFFFFFFF);
      expect(_runs(pixels, 1, 0, 124, 0xFF000000), 11);
    },
  );

  test('a rounded border of sides of unequal widths draws the whole ring of '
      'its corners, the sides meeting on the line from the outer corner '
      'through the inner one, as Chrome clips them', () async {
    final doc = layoutHtml(
      '<div style="$_box;background:#0f0;border-style:solid;'
      'border-width:2px 12px;border-color:#000;border-radius:30px/20px">'
      '</div><div style="$_box;background:#0f0;border-style:solid;'
      'border-width:2px 20px;border-color:#000 #f00;border-radius:25px">'
      '</div>',
    );
    final pixels = await renderPixels(doc, width: 140, height: 120);
    // Past the inner rect's corner, between the outer and inner curves.
    expect(pixels.at(12, 4), 0xFF000000);
    // That part of a corner goes to the wide side, red, not the top.
    expect(pixels.at(18, 58), 0xFFFF0000);
    expect(pixels.at(22, 56), 0xFFFF0000);
  });
}
