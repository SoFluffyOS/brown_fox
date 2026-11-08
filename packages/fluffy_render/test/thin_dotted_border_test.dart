import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Row [y] from [left], [length] pixels: `#` black, `.` white, `+` between.
String _row(Pixels pixels, int y, int left, int length) => [
  for (var x = left; x < left + length; x++)
    switch (pixels.at(x, y)) {
      0xFF000000 => '#',
      0xFFFFFFFF => '.',
      _ => '+',
    },
].join();

/// Column [x] from [top], [length] pixels, as [_row].
String _column(Pixels pixels, int x, int top, int length) => [
  for (var y = top; y < top + length; y++)
    switch (pixels.at(x, y)) {
      0xFF000000 => '#',
      0xFFFFFFFF => '.',
      _ => '+',
    },
].join();

/// Thin dotted sides, as Chrome draws them: square dots as long as the side
/// is thick, gaps as long, both whole pixels, a dot at each end, and the
/// pixels left over taken from or given to the first gap (and the last, or
/// the end dots) by the length of the side.
void main() {
  // The rows Chrome draws for a top border of each width and length.
  const chrome = {
    (1, 38): '##.#.#.#.#.#.#.#.#.#.#.#.#.#.#.#.#.#.#',
    (1, 39): '#.#.#.#.#.#.#.#.#.#.#.#.#.#.#.#.#.#.#.#',
    (2, 36): '##.##..##..##..##..##..##..##..##.##',
    (2, 37): '##.##..##..##..##..##..##..##..##..##',
    (2, 38): '##..##..##..##..##..##..##..##..##..##',
    (2, 39): '##...##..##..##..##..##..##..##..##..##',
    (3, 7): '#######',
    (3, 18): '####...###....####',
    (3, 37): '###..###...###...###...###...###..###',
    (3, 38): '###..###...###...###...###...###...###',
    (3, 40): '###....###...###...###...###...###...###',
    (3, 41): '###....###...###...###...###...###....###',
  };

  test('a thin dotted top border is dotted as Chrome dots it', () async {
    final html = StringBuffer();
    var top = 0;
    for (final (width, length) in chrome.keys) {
      html.write(
        '<div style="position:absolute;left:10px;top:${top}px;'
        'width:${length}px;height:0;border-top:${width}px dotted #000">'
        '</div>',
      );
      top += width + 2;
    }
    final pixels = await renderPixels(
      layoutHtml(html.toString()),
      width: 80,
      height: top,
    );
    top = 0;
    final rows = <String>[];
    for (final (width, length) in chrome.keys) {
      rows.add(_row(pixels, top, 10, length));
      top += width + 2;
    }
    expect(rows, chrome.values.toList());
  });

  test('a thin dotted left border is dotted top to bottom the same way, '
      'its end dots grown a pixel where the length is a multiple of six '
      'times 3px', () async {
    final pixels = await renderPixels(
      layoutHtml(
        '<div style="position:absolute;left:10px;top:5px;width:0;'
        'height:42px;border-left:3px dotted #000"></div>',
      ),
      width: 40,
      height: 60,
    );
    expect(
      _column(pixels, 11, 5, 42),
      '####...###...###...###...###...###....####',
    );
  });

  test('at device scale 2 a 1px dotted side is dotted as 2 device pixels '
      'are', () async {
    final pixels = await renderPixels(
      layoutHtml(
        '<div style="position:absolute;left:5px;top:5px;width:18px;'
        'height:0;border-top:1px dotted #000"></div>',
      ),
      width: 40,
      height: 20,
      scale: 2,
    );
    expect(_row(pixels, 10, 10, 36), chrome[(2, 36)]);
  });
}
