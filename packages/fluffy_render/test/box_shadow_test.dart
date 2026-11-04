import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Pixels> render(String html, {int width = 200, int height = 100}) {
  final doc = layoutHtml(
    html,
    width: width.toDouble(),
    height: height.toDouble(),
  );
  return renderPixels(doc, width: width, height: height);
}

const int red = 0xFFFF0000;
const int blue = 0xFF0000FF;
const int white = 0xFFFFFFFF;

void main() {
  group('box-shadow', () {
    test('a spread keeps square corners square', () async {
      final px = await render(
        '<div style="margin:30px;width:40px;height:20px;background:#fff;'
        'box-shadow:0 0 0 10px #f00"></div>',
      );
      expect(px.at(20, 20), red);
      expect(px.at(79, 59), red);
    });

    test('a spread past a small radius rounds it by less than the spread, '
        'as CSS asks', () async {
      // Radius 5 with a spread of 20 is 5 + 20 * (1 + (5 / 20 - 1)^3),
      // about 16.6, where adding the spread would give 25.
      final px = await render(
        '<div style="margin:40px;width:40px;height:20px;background:#fff;'
        'border-radius:5px;box-shadow:0 0 0 20px #f00"></div>',
      );
      expect(px.at(26, 26), red);
      expect(px.at(22, 22), white);
    });

    test('lengths in em follow the font size of the element', () async {
      final px = await render(
        '<div style="margin:30px;width:40px;height:20px;background:#fff;'
        'font-size:20px;box-shadow:.5em .5em #f00"></div>',
      );
      expect(px.at(79, 59), red);
      expect(px.at(81, 61), white);
    });

    test('a shadow with no color takes the color of each element', () async {
      final px = await render(
        '<div style="margin:20px;width:40px;height:20px;background:#fff;'
        'color:#f00;box-shadow:0 0 0 5px"></div>'
        '<div style="margin:20px;width:40px;height:20px;background:#fff;'
        'color:#00f;box-shadow:0 0 0 5px"></div>',
      );
      expect(px.at(17, 30), red);
      expect(px.at(17, 70), blue);
    });

    test('an inset shadow is drawn inside the padding box, not under the '
        'border', () async {
      final px = await render(
        '<div style="margin:20px;width:60px;height:40px;background:#fff;'
        'border:10px solid #0f0;box-shadow:inset 8px 8px #00f"></div>',
      );
      expect(px.at(33, 50), blue);
      expect(px.at(60, 50), white);
      expect(px.at(25, 50), 0xFF00FF00);
    });

    test('a box drawn in a layer of its own keeps its shadow, and so does '
        'one inside such a box', () async {
      final px = await render(
        '<div style="margin:20px;width:40px;height:20px;background:#fff;'
        'opacity:.5;box-shadow:10px 10px #000"></div>'
        '<div style="margin:20px;opacity:.5;width:40px">'
        '<div style="width:40px;height:20px;background:#fff;'
        'box-shadow:10px 10px #000"></div></div>'
        '<div style="position:absolute;left:120px;top:20px;width:40px;'
        'height:20px;background:#fff;mix-blend-mode:multiply;'
        'box-shadow:10px 10px #f00"></div>',
      );
      expect(px.at(65, 45) & 0xFF, closeTo(0x80, 2));
      expect(px.at(65, 85) & 0xFF, closeTo(0x80, 2));
      expect(px.at(165, 45), red);
    });

    test('an inline box broken over lines casts the shadow of the whole box, '
        'each line showing its stretch of it', () async {
      final px = await render(
        '<div style="width:100px;font-size:20px;line-height:40px">'
        '<span style="box-shadow:5px 5px #f00">XX XX XX</span></div>',
      );
      // Below the first line and the second.
      expect(px.at(50, 32), red);
      expect(px.at(20, 72), red);
      expect(px.at(60, 72), white);
      // Not past the end of the first line, where the box goes on; and at
      // the start of the second, where it came from.
      expect(px.at(102, 20), isNot(red));
      expect(px.at(2, 72), red);
    });
  });
}
