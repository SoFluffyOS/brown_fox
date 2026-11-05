import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const _red = 0xFFFF0000;
const _white = 0xFFFFFFFF;

/// The rows of column [x] from [top] up to [bottom] that are [color].
List<int> _rows(Pixels pixels, int x, int top, int bottom, int color) => [
  for (var y = top; y < bottom; y++)
    if (pixels.at(x, y) == color) y,
];

void main() {
  // Ahem: ascent 16 and descent 4 at 20px, a space 20px wide, so the
  // baseline of a line 20px tall stands at 16 and the space of `x x` from
  // 20 to 40 shows the lines alone.
  const block = 'margin:0;font:20px/1 Ahem;color:red';

  test(
    'an underline stands as Chrome sets it: a tenth of the font size '
    'thick, cut down to whole pixels, half that below the baseline',
    () async {
      final doc = layoutHtml(
        '<p style="$block;text-decoration:underline">x x</p>',
      );
      final pixels = await renderPixels(doc, width: 80, height: 30);
      expect(_rows(pixels, 30, 0, 30, _red), [17, 18]);
    },
  );

  test('overlines sit on the ascent and line-throughs a third of it above '
      'the baseline', () async {
    final doc = layoutHtml(
      '<p style="$block;padding-top:5px;text-decoration:overline">x x</p>'
      '<p style="$block;text-decoration:line-through">x x</p>',
    );
    final pixels = await renderPixels(doc, width: 80, height: 50);
    expect(_rows(pixels, 30, 0, 25, _red), [3, 4]);
    // Baseline 41: 41 - 16 / 3 - 1, rounded.
    expect(_rows(pixels, 30, 25, 50, _red), [35, 36]);
  });

  test('a box decorates the text of the boxes inside it in its own color, '
      'and the blocks in its flow, but not boxes laid in a line', () async {
    final doc = layoutHtml(
      '<p style="$block;text-decoration:underline">'
      '<span style="color:blue">x x</span>'
      '<span style="display:inline-block;color:blue">x x</span></p>'
      '<div style="$block;text-decoration:underline"><p style="margin:0;'
      'color:blue">x x</p></div>',
    );
    final pixels = await renderPixels(doc, width: 160, height: 50);
    expect(_rows(pixels, 30, 0, 20, _red), [17, 18]);
    expect(_rows(pixels, 90, 0, 20, _red), isEmpty);
    expect(_rows(pixels, 30, 20, 40, _red), [37, 38]);
  });

  test(
    'text-decoration-thickness and text-underline-offset move the line',
    () async {
      final doc = layoutHtml(
        '<p style="$block;text-decoration:underline;'
        'text-decoration-thickness:4px;text-underline-offset:0">x x</p>',
      );
      final pixels = await renderPixels(doc, width: 80, height: 30);
      expect(_rows(pixels, 30, 0, 30, _red), [16, 17, 18, 19]);
    },
  );

  test(
    'dashed lines break into dashes and wavy ones leave their line',
    () async {
      final doc = layoutHtml(
        '<p style="$block;text-decoration:underline dashed;'
        'text-decoration-thickness:1px"><span style="color:transparent">'
        'xxxxxx</span></p>'
        '<p style="$block;text-decoration:underline wavy">x&nbsp;&nbsp;'
        '&nbsp;x</p>',
      );
      final pixels = await renderPixels(doc, width: 140, height: 60);
      // The dashes stand 3px long, about 2px apart.
      final dashes = [
        for (var x = 0; x < 120; x++) (pixels.at(x, 17) & 0xFF) < 0x80,
      ];
      expect(dashes.contains(false), isTrue);
      expect(dashes.where((ink) => ink).length, greaterThan(60));
      final wave = _rows(pixels, 25, 36, 60, _white);
      expect(wave.length, lessThan(24));
    },
  );

  test('a wavy line-through waves about half a pixel below the top of a '
      'straight one, and starts at the left edge partway down a wave, as '
      'Chrome draws it', () async {
    // 30px Ahem: lines 3 pixels thick, waves 15 pixels long.
    const wavy =
        'margin:0;font:30px/1 Ahem;color:transparent;'
        'text-decoration:line-through red;text-decoration-skip-ink:none';
    final doc = layoutHtml(
      '<p style="$wavy">xxxxx</p>'
      '<p style="$wavy;text-decoration-style:wavy;margin-left:10px">xxxxx'
      '</p>',
    );
    final pixels = await renderPixels(doc, width: 200, height: 70);
    bool inked(int x, int y) => (pixels.at(x, y) & 0xFF) < 0xF0;
    final straight = [
      for (var y = 0; y < 30; y++)
        if (inked(60, y)) y,
    ];
    expect(straight, hasLength(3));
    final rows = [
      for (var y = 30; y < 70; y++)
        if ([for (var x = 40; x < 70; x++) x].any((x) => inked(x, y))) y - 30,
    ];
    final middle = (rows.first + rows.last + 1) / 2;
    expect(middle, closeTo(straight.first + 0.5, 0.25));
    // The first column holds the stroke of the wave before it, coming down
    // through the middle from above.
    final edge = [
      for (var y = 30; y < 70; y++)
        if (inked(10, y)) y - 30,
    ];
    expect(edge.first, lessThan(straight.first - 1));
  });

  test(
    'at twice the pixels the lines are worked out in screen pixels',
    () async {
      final doc = layoutHtml(
        '<p style="$block;text-decoration:underline">x x</p>',
      );
      final pixels = await renderPixels(doc, width: 80, height: 30, scale: 2);
      // A 40px font on the screen: 4 pixels thick, 2 below the baseline.
      expect(_rows(pixels, 60, 0, 60, _red), [34, 35, 36, 37]);
    },
  );

  test(
    'the underline of a box runs through raised and lowered text inside it '
    'at the box\'s own place',
    () async {
      final doc = layoutHtml(
        '<p style="margin:0;font:20px/40px Ahem;color:transparent;'
        'text-decoration:underline red;text-decoration-skip-ink:none">'
        'aa<sup>bb</sup><sub>cc</sub>dd</p>',
      );
      final pixels = await renderPixels(doc, width: 200, height: 50);
      final under = _rows(pixels, 10, 0, 50, _red);
      expect(under, isNotEmpty);
      expect(_rows(pixels, 50, 0, 50, _red), under);
      expect(_rows(pixels, 85, 0, 50, _red), under);
    },
  );

  test(
    'an underline breaks around a glyph it crosses as far as it is thick on '
    'each side, as Chrome breaks it',
    () async {
      // Ahem's glyphs reach the descent, so the 2px underline of 20px text
      // crosses them, and shows in the space between only 2px from each.
      final doc = layoutHtml(
        '<p style="margin:0;font:20px/1 Ahem;color:blue;'
        'text-decoration:underline red">p p</p>',
      );
      final pixels = await renderPixels(doc, width: 80, height: 30);
      final under = _rows(pixels, 30, 0, 30, _red);
      expect(under, isNotEmpty);
      expect(_rows(pixels, 21, 0, 30, _red), isEmpty);
      expect(_rows(pixels, 23, 0, 30, _red), under);
      expect(_rows(pixels, 38, 0, 30, _red), isEmpty);
    },
  );

  test(
    'at device scale 2 a line stands on the baseline Chrome lays out in '
    'device pixels, where a descent rounded down borrows from the ascent',
    () async {
      // Ahem at 26 device pixels: ascent 20.8 and descent 5.2 round to 21
      // and 5, and the descent borrows a pixel: 20 and 6. Half the 14
      // pixels of leading go above, so the baseline is at 27, half a CSS
      // pixel lower than at scale 1, and the 2px underline 2 below it.
      final doc = layoutHtml(
        '<p style="margin:0;font:13px/20px Ahem;color:transparent;'
        'text-decoration:underline red;text-decoration-skip-ink:none">'
        'xx</p>',
      );
      final pixels = await renderPixels(doc, width: 40, height: 30, scale: 2);
      expect(_rows(pixels, 10, 0, 60, _red), [29, 30]);
    },
  );

  test('the spaces that end a wrapped line hang undecorated, as Chrome '
      'leaves them', () async {
    final doc = layoutHtml(
      '<p style="$block;width:50px;text-decoration:underline">x x</p>',
    );
    final pixels = await renderPixels(doc, width: 80, height: 50);
    // x on the first line, the space hanging past it, x on the second.
    expect(_rows(pixels, 10, 0, 20, _red), contains(17));
    expect(_rows(pixels, 30, 0, 20, _red), isEmpty);
    expect(_rows(pixels, 10, 20, 40, _red), contains(37));
  });
}
