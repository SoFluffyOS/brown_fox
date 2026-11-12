import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const _white = 0xFFFFFFFF;
const _red = 0xFFFF0000;
const _blue = 0xFF0000FF;
const _lime = 0xFF00FF00;

void main() {
  // Ahem, 10px a letter: the first line holds the left border, `xxx` and the
  // space after it, the second `xxx` and the right border.
  const p = '<p style="margin:0;width:60px;font:10px/20px Ahem;color:red">';
  const edges =
      'border-left:4px solid blue;border-right:4px solid lime;'
      'background:red';

  test(
    'a box broken over lines is sliced: its start on the first line, its '
    'end on the last, and the space its first line ends with left out',
    () async {
      final doc = layoutHtml('$p<span style="$edges">xxx xxx</span></p>');
      final pixels = await renderPixels(doc, width: 80, height: 50);
      expect(pixels.at(2, 10), _blue);
      expect(pixels.at(37, 10), _white);
      expect(pixels.at(2, 30), _red);
      expect(pixels.at(32, 30), _lime);
    },
  );

  test(
    'a cloned box draws its start and end on every line, where the line '
    'has room for them',
    () async {
      final doc = layoutHtml(
        '$p<span style="$edges;box-decoration-break:clone">xxx xxx</span></p>',
      );
      final pixels = await renderPixels(doc, width: 80, height: 50);
      expect(pixels.at(2, 10), _blue);
      expect(pixels.at(36, 10), _lime);
      expect(pixels.at(40, 10), _white);
      expect(pixels.at(2, 30), _blue);
      expect(pixels.at(36, 30), _lime);
      expect(pixels.at(40, 30), _white);
    },
  );

  test(
    'the end of a cloned box a line break ends does not count in its line',
    () async {
      // `xxx xx` and the start fill the first line; the end of the box
      // stands past it, as in Chrome, rather than breaking the line after
      // `xxx`.
      const narrow =
          '<p style="margin:0;width:64px;font:10px/20px Ahem;color:red">';
      final doc = layoutHtml(
        '$narrow<span style="$edges;box-decoration-break:clone">xxx xx xx'
        '</span></p>',
      );
      final pixels = await renderPixels(doc, width: 80, height: 50);
      expect(pixels.at(56, 10), _red);
      expect(pixels.at(66, 10), _lime);
      expect(pixels.at(70, 10), _white);
      expect(pixels.at(2, 30), _blue);
      expect(pixels.at(26, 30), _lime);
      expect(pixels.at(30, 30), _white);
    },
  );
}
