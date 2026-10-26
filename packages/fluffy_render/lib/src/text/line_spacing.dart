import 'dart:ui' as ui;

/// The ascent, descent and line gap of a font, in ems.
typedef FontEms = ({double ascent, double descent, double gap});

/// Reads the vertical metrics of fonts from the text engine, unrounded, so
/// they can be rounded the way browsers round them.
final class LineSpacing {
  final Map<String, FontEms> _fonts = {};

  /// Forgets what was measured, for when fonts changed.
  void clear() => _fonts.clear();

  /// The ascent, descent and line gap of [family], in ems.
  FontEms emsOf(String? family) => _fonts[family ?? ''] ??= _measure(family);

  static const double _size = 1000;

  static ui.Paragraph _paragraph(String? family, {double? height}) {
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(fontSize: _size, fontFamily: family),
          )
          ..pushStyle(
            ui.TextStyle(
              fontSize: _size,
              fontFamily: family,
              height: height,
              leadingDistribution: ui.TextLeadingDistribution.even,
            ),
          )
          ..addText('Hx');
    return builder.build()
      ..layout(const ui.ParagraphConstraints(width: double.infinity));
  }

  /// With a line height set, the tight box of a glyph spans the font's own
  /// ascent and descent around the baseline; without one, a line spans them
  /// and the line gap too.
  static FontEms _measure(String? family) {
    final sized = _paragraph(family, height: 1);
    final baseline = sized.getLineMetricsAt(0)?.baseline ?? 0;
    final boxes = sized.getBoxesForRange(0, 1);
    sized.dispose();
    final natural = _paragraph(family);
    final line = natural.getLineMetricsAt(0);
    natural.dispose();
    if (boxes.isEmpty || line == null) {
      return (ascent: 0.8, descent: 0.2, gap: 0);
    }
    final ascent = (baseline - boxes.first.top) / _size;
    final descent = (boxes.first.bottom - baseline) / _size;
    final whole = (line.ascent + line.descent) / _size;
    return (
      ascent: ascent,
      descent: descent,
      gap: (whole - ascent - descent).clamp(0.0, whole),
    );
  }
}
