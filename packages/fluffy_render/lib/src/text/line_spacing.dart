import 'dart:ui' as ui;

/// The ascent, descent and line gap of a font, in ems.
typedef FontEms = ({double ascent, double descent, double gap});

/// Reads the vertical metrics of fonts from the text engine, unrounded, so
/// they can be rounded the way browsers round them.
final class LineSpacing {
  final Map<String, FontEms> _fonts = {};

  /// Forgets what was measured, for when fonts changed.
  void clear() {
    _fonts.clear();
    _drawn.clear();
  }

  /// The ascent, descent and line gap of [family], in ems.
  FontEms emsOf(String? family) =>
      _fonts[family ?? ''] ??= _measure(family, const [], 'Hx');

  final Map<(String, int), FontEms> _drawn = {};

  /// The ascent, descent and line gap, in ems, of the font that draws
  /// [sample], the first character of a group whose characters one font
  /// draws, when [family] and then [fallbacks] are asked for it in turn:
  /// [family] itself or the fallback the text engine picks. Kept per family
  /// list and [group].
  FontEms emsDrawing(
    String? family,
    List<String> fallbacks,
    int group,
    String sample,
  ) {
    final key = ('${family ?? ''}|${fallbacks.join('|')}', group);
    return _drawn[key] ??= _measure(family, fallbacks, sample);
  }

  static const double _size = 1000;

  static ui.Paragraph _paragraph(
    String? family,
    List<String> fallbacks,
    String text, {
    double? height,
  }) {
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(fontSize: _size, fontFamily: family),
          )
          ..pushStyle(
            ui.TextStyle(
              fontSize: _size,
              fontFamily: family,
              fontFamilyFallback: fallbacks,
              height: height,
              leadingDistribution: ui.TextLeadingDistribution.even,
            ),
          )
          ..addText(text);
    return builder.build()
      ..layout(const ui.ParagraphConstraints(width: double.infinity));
  }

  /// With a line height set, the tight box of a glyph spans the font's own
  /// ascent and descent around the baseline; without one, a line spans them
  /// and the line gap too.
  static FontEms _measure(
    String? family,
    List<String> fallbacks,
    String text,
  ) {
    final sized = _paragraph(family, fallbacks, text, height: 1);
    final baseline = sized.getLineMetricsAt(0)?.baseline ?? 0;
    final first = switch (text.codeUnitAt(0) & 0xFC00 == 0xD800) {
      true => 2,
      false => 1,
    };
    final boxes = sized.getBoxesForRange(0, first);
    sized.dispose();
    final natural = _paragraph(family, fallbacks, text);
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
