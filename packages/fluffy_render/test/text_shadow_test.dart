import 'dart:math' as math;

import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Pixels> render(String html, {int scale = 1}) {
  final doc = layoutHtml(html, width: 200, height: 100);
  return renderPixels(doc, width: 200, height: 100, scale: scale);
}

/// The error function, to Abramowitz and Stegun's 7.1.26 (within 1.5e-7).
double erf(double x) {
  final sign = switch (x < 0) {
    true => -1.0,
    false => 1.0,
  };
  final a = x.abs();
  final t = 1 / (1 + 0.3275911 * a);
  final y =
      1 -
      (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t -
                      0.284496736) *
                  t +
              0.254829592) *
          t *
          math.exp(-a * a);
  return sign * y;
}

double phi(double x) => 0.5 * (1 + erf(x / math.sqrt2));

/// The box black ink covers in [px], as left, top, right, bottom.
(int, int, int, int) inkBox(Pixels px) {
  var left = px.width;
  var top = px.height;
  var right = 0;
  var bottom = 0;
  for (var y = 0; y < px.height; y++) {
    for (var x = 0; x < px.width; x++) {
      if (px.at(x, y) & 0xFF > 128) continue;
      left = math.min(left, x);
      top = math.min(top, y);
      right = math.max(right, x + 1);
      bottom = math.max(bottom, y + 1);
    }
  }
  return (left, top, right, bottom);
}

/// Blue of the pixel at [x], [y] when the box is blurred with [sigma].
int blurred((int, int, int, int) box, int x, int y, double sigma) {
  final (left, top, right, bottom) = box;
  final cx = x + 0.5;
  final cy = y + 0.5;
  final cover =
      (phi((right - cx) / sigma) - phi((left - cx) / sigma)) *
      (phi((bottom - cy) / sigma) - phi((top - cy) / sigma));
  return (255 * (1 - cover)).round();
}

void main() {
  group('text-shadow', () {
    for (final scale in const [1, 2]) {
      test('a blurred shadow has a standard deviation of half its radius, '
          'at device scale $scale', () async {
        const text =
            '<div style="padding:30px;font-size:20px;line-height:20px;'
            'color:transparent">XX</div>';
        final sharp = await render(
          text.replaceFirst(
            'transparent',
            'transparent;'
                'text-shadow:0 0 #000',
          ),
          scale: scale,
        );
        final box = inkBox(sharp);
        final soft = await render(
          text.replaceFirst(
            'transparent',
            'transparent;'
                'text-shadow:0 0 10px #000',
          ),
          scale: scale,
        );
        final (_, top, right, bottom) = box;
        final middle = (top + bottom) ~/ 2;
        for (final away in [2, 5, 10]) {
          final x = right + away * scale;
          expect(
            soft.at(x, middle) & 0xFF,
            closeTo(blurred(box, x, middle, 5.0 * scale), 6),
            reason: '$away px from the edge',
          );
        }
      });
    }

    test('decorations cast the shadow too', () async {
      // Between the two glyphs only the line under the spaces is drawn.
      final px = await render(
        '<div style="padding:30px;font-size:20px;line-height:30px;'
        'text-decoration:underline;text-shadow:0 8px #f00">'
        'X&nbsp;&nbsp;X</div>',
      );
      var red = 0;
      for (var y = 30; y < 90; y++) {
        for (var x = 55; x < 85; x++) {
          final color = px.at(x, y);
          final reddish = ((color >> 16) & 0xFF) > ((color >> 8) & 0xFF) + 60;
          if (reddish) red++;
        }
      }
      expect(red, greaterThan(15));
    });

    test('a shadow with no color takes the color of each element', () async {
      final px = await render(
        '<div style="padding:10px;font-size:20px;line-height:20px">'
        '<div style="color:#f00;text-shadow:30px 0">X</div>'
        '<div style="color:#00f;text-shadow:30px 0">X</div></div>',
      );
      expect(px.at(50, 20), 0xFFFF0000);
      expect(px.at(50, 40), 0xFF0000FF);
    });
  });
}
