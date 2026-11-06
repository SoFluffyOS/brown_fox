import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';

/// The lines `text-decoration` draws along a run of SVG text, as Chrome
/// draws them: rectangles filled and stroked with the paints of the element
/// that asks for them, as its glyphs would be, placed by the run's font.
abstract final class SvgTextDecorations {
  /// The lines drawn under the glyphs.
  static const int under = DecorationLine.underline | DecorationLine.overline;

  /// The outline of the lines [lines] asks for, of the kinds [kinds], along
  /// a run from [left] to [right] standing on [baseline], set in a font
  /// [fontSize] large rising [ascent] above its baseline, in the run's own
  /// space, which [matrix] maps to user space; `null` when it has none.
  static ui.Path? outline({
    required int lines,
    required int kinds,
    required double left,
    required double right,
    required double baseline,
    required double fontSize,
    required double ascent,
    required Float64List matrix,
  }) {
    final drawn = lines & kinds;
    if (drawn == 0 || right <= left) return null;
    // Chrome's lines are a tenth of the font size thick; an underline
    // stands half its thickness, rounded up, below the baseline, an
    // overline on the ascent, a line-through a third of the way up it.
    final thickness = fontSize / 10;
    final rounded = ascent.roundToDouble();
    final path = ui.Path();
    void band(double top) =>
        path.addRect(ui.Rect.fromLTRB(left, top, right, top + thickness));
    if (drawn & DecorationLine.underline != 0) {
      band(baseline + math.max(1, (thickness / 2).ceilToDouble()));
    }
    if (drawn & DecorationLine.overline != 0) {
      band(
        baseline - rounded - math.max(1, thickness.truncateToDouble()),
      );
    }
    if (drawn & DecorationLine.lineThrough != 0) {
      band(baseline - rounded / 3 - thickness / 2);
    }
    return path.transform(matrix);
  }
}

/// An affine map of the plane, built up as a canvas is moved, turned and
/// scaled, in the column-major 4 by 4 form `dart:ui` takes.
final class SvgAffine {
  SvgAffine.translation(double x, double y) : _e = x, _f = y;

  double _a = 1;
  double _b = 0;
  double _c = 0;
  double _d = 1;
  double _e;
  double _f;

  void translate(double x, double y) {
    _e += _a * x + _c * y;
    _f += _b * x + _d * y;
  }

  /// Turns by [radians], clockwise on the screen.
  void rotate(double radians) {
    final cos = math.cos(radians);
    final sin = math.sin(radians);
    final (a, b, c, d) = (_a, _b, _c, _d);
    _a = a * cos + c * sin;
    _b = b * cos + d * sin;
    _c = c * cos - a * sin;
    _d = d * cos - b * sin;
  }

  void scale(double x, double y) {
    _a *= x;
    _b *= x;
    _c *= y;
    _d *= y;
  }

  Float64List get storage => Float64List.fromList([
    _a, _b, 0, 0, //
    _c, _d, 0, 0, //
    0, 0, 1, 0, //
    _e, _f, 0, 1,
  ]);
}
