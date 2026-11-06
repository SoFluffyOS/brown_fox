import 'dart:math' as math;
import 'dart:ui' as ui;

/// Where Chrome truncates the last line a line clamp keeps when its
/// ellipsis does not fit after it: after the last character that ends
/// within the line's width less the ellipsis, counted from where the line
/// starts, so an aligned line keeps the offset its whole text gave it and
/// its ellipsis may stand past the end of the box.
abstract final class EllipsisCut {
  /// How far past the room a character may end and still be kept.
  static const double _slack = 0.01;

  /// The x in [paragraph] the clamped line [line] is cut at for an ellipsis
  /// [ellipsisWidth] wide in a line box [lineWidth] wide, or `null` when the
  /// line and its ellipsis fit.
  static double? of(
    ui.Paragraph paragraph,
    int line,
    double lineWidth,
    double ellipsisWidth,
  ) {
    final metrics = paragraph.getLineMetricsAt(line);
    if (metrics == null) return null;
    final room = math.min(lineWidth, paragraph.width) - ellipsisWidth;
    if (metrics.width <= room + _slack) return null;
    final range = paragraph.getLineBoundary(
      paragraph.getPositionForOffset(ui.Offset(metrics.left, metrics.baseline)),
    );
    var kept = metrics.left;
    var offset = range.start;
    while (offset < range.end) {
      final glyph = paragraph.getGlyphInfoAt(offset);
      if (glyph == null) break;
      final right = glyph.graphemeClusterLayoutBounds.right;
      if (right - metrics.left > room + _slack) break;
      kept = right;
      offset = glyph.graphemeClusterCodeUnitRange.end;
    }
    return kept;
  }
}
