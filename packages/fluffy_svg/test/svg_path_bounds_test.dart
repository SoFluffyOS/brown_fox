import 'dart:ui' as ui;

import 'package:fluffy_svg/fluffy_svg.dart';
import 'package:flutter_test/flutter_test.dart';

/// A path is boxed by the extremes its curves reach, as Chrome boxes it,
/// not by the control points of its curves.
void main() {
  test('a cubic whose control point lies outside is boxed tight', () {
    final box = SvgPathBounds.of(
      'M9.52498 4.07859C-1.48758 3.78382 0.0765469 14 0.0765469 14'
      'C0.0765469 14 2.59211 8.19795 9.503 9.35407V13.1592L18 6.43266'
      'L9.52521 0L9.52498 4.07859Z',
    );
    expect(box, isNotNull);
    final found = box ?? ui.Rect.zero;
    expect(found.left, closeTo(0.0, 0.1));
    expect(found.right, 18);
    expect(found.top, 0);
    expect(found.bottom, 14);
  });

  test('a quadratic and an arc reach only as far as they bend', () {
    final quadratic = SvgPathBounds.of('M0 0Q10 20 20 0') ?? ui.Rect.zero;
    expect(quadratic.bottom, closeTo(10, 1e-9));
    final arc = SvgPathBounds.of('M0 10A10 10 0 0 1 20 10') ?? ui.Rect.zero;
    expect(arc.top, closeTo(0, 0.01));
    expect(arc.bottom, 10);
  });

  test('a move with nothing drawn from it adds nothing', () {
    final box = SvgPathBounds.of('M-50 -50M0 0L10 10') ?? ui.Rect.zero;
    expect(box, const ui.Rect.fromLTRB(0, 0, 10, 10));
    expect(SvgPathBounds.of('M5 5'), isNull);
  });
}
