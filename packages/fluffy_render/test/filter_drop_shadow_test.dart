import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Pixels> render(String html, {int scale = 1}) {
  final doc = layoutHtml(html, width: 200, height: 100);
  return renderPixels(doc, width: 200, height: 100, scale: scale);
}

String box(String filter, {String extra = ''}) =>
    '<div style="margin:30px;width:40px;height:20px;background:#00f;'
    'filter:$filter;$extra"></div>';

const int red = 0xFFFF0000;
const int blue = 0xFF0000FF;
const int white = 0xFFFFFFFF;

void main() {
  group('filter: drop-shadow()', () {
    test('casts the shape of the box, moved, under it', () async {
      final px = await render(box('drop-shadow(10px 10px red)'));
      expect(px.at(40, 40), blue);
      expect(px.at(75, 55), red);
      expect(px.at(35, 55), white);
    });

    test(
      'functions apply in order, each to what the ones before made',
      () async {
        final px = await render(
          box('drop-shadow(5px 5px 0 red) drop-shadow(5px 5px 0 blue)'),
        );
        expect(px.at(72, 42), red);
        expect(px.at(77, 47), blue);
        final gray = await render(
          box('drop-shadow(10px 10px red) grayscale(1)'),
        );
        final shadow = gray.at(75, 55);
        expect((shadow >> 16) & 0xFF, shadow & 0xFF);
        expect(shadow, isNot(white));
      },
    );

    for (final scale in const [1, 2]) {
      test('blurs with its radius as the standard deviation, as a box '
          'shadow twice as blurred does, at device scale $scale', () async {
        final filtered = await render(
          box('drop-shadow(0 0 10px #000)'),
          scale: scale,
        );
        final shadowed = await render(
          '<div style="margin:30px;width:40px;height:20px;background:#00f;'
          'box-shadow:0 0 20px #000"></div>',
          scale: scale,
        );
        for (final x in [72, 76, 84]) {
          expect(
            filtered.at(x * scale, 40 * scale) & 0xFF,
            closeTo(shadowed.at(x * scale, 40 * scale) & 0xFF, 4),
            reason: 'at $x',
          );
        }
      });
    }

    test('a spread makes the filter invalid', () async {
      final px = await render(box('drop-shadow(10px 10px 0 2px red)'));
      expect(px.at(75, 55), white);
      expect(px.at(40, 40), blue);
    });

    test('takes the color of the element when it names none', () async {
      final px = await render(
        box('drop-shadow(10px 10px)', extra: 'color:#f00'),
      );
      expect(px.at(75, 55), red);
    });
  });
}
