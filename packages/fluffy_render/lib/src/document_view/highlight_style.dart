import 'dart:ui' as ui;

/// How an [HtmlDocumentView] draws its highlight: the box model of the
/// element as an inspector does, or a quiet line indicator beside it.
sealed class HighlightStyle {
  const HighlightStyle();

  /// The element's margin, border, padding and content in separate tints,
  /// with a label naming it.
  const factory HighlightStyle.boxModel() = BoxModelHighlightStyle;

  /// A faint tint over the element, as wide as the page, and a thin bar in
  /// the gutter left of the page, as tall as the element.
  const factory HighlightStyle.indicator({
    required ui.Color barColor,
    required ui.Color tintColor,
    double barWidth,
    double gutter,
    double tintBleed,
  }) = LineIndicatorHighlightStyle;
}

/// The inspector's outline: see [HighlightStyle.boxModel].
final class BoxModelHighlightStyle extends HighlightStyle {
  const BoxModelHighlightStyle();

  @override
  bool operator ==(Object other) => other is BoxModelHighlightStyle;

  @override
  int get hashCode => (BoxModelHighlightStyle).hashCode;
}

/// A tint and a gutter bar: see [HighlightStyle.indicator].
final class LineIndicatorHighlightStyle extends HighlightStyle {
  const LineIndicatorHighlightStyle({
    required this.barColor,
    required this.tintColor,
    this.barWidth = 2,
    this.gutter = 12,
    this.tintBleed = 8,
  });

  final ui.Color barColor;
  final ui.Color tintColor;

  /// The bar's width.
  final double barWidth;

  /// How far the bar's left edge stands left of the page's.
  final double gutter;

  /// How far the tint reaches past the page on each side, so text is not
  /// flush with its edge.
  final double tintBleed;

  /// Draws the indicator for an element whose border box is [border], on a
  /// page [pageWidth] wide, in the page's coordinates.
  void paint(ui.Canvas canvas, ui.Rect border, double pageWidth) {
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        ui.Rect.fromLTRB(
          -tintBleed,
          border.top,
          pageWidth + tintBleed,
          border.bottom,
        ),
        const ui.Radius.circular(4),
      ),
      ui.Paint()..color = tintColor,
    );
    final radius = ui.Radius.circular(barWidth / 2);
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        ui.Rect.fromLTWH(
          -gutter,
          border.top,
          barWidth,
          border.height,
        ),
        radius,
      ),
      ui.Paint()..color = barColor,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LineIndicatorHighlightStyle &&
      other.barColor == barColor &&
      other.tintColor == tintColor &&
      other.barWidth == barWidth &&
      other.gutter == gutter &&
      other.tintBleed == tintBleed;

  @override
  int get hashCode =>
      Object.hash(barColor, tintColor, barWidth, gutter, tintBleed);
}
