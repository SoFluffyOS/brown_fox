import 'dart:ui' as ui;

/// The ascent, descent and line gap of a font, in ems.
typedef FontEms = ({double ascent, double descent, double gap});

/// How tall a line of text with `line-height: normal` is. The text engine
/// rounds the whole of ascent, descent and gap to one number of pixels;
/// browsers round each of the three first, which differs for some sizes, and
/// over a page that is the difference between lines landing where they do in
/// a browser and drifting off by a pixel per line.
final class LineSpacing {
  final Map<String, FontEms> _fonts = {};

  /// Forgets what was measured, for when fonts changed.
  void clear() => _fonts.clear();

  /// The multiplier of the font size that gives a browser's line height for
  /// [family] at [fontSize], or `null` when the text engine's own is the same.
  double? browserMultiplier(String? family, double fontSize) {
    if (fontSize < 1) return null;
    final ems = emsOf(family);
    final engine = _round((ems.ascent + ems.descent + ems.gap) * fontSize);
    final browser =
        _round(ems.ascent * fontSize) +
        _round(ems.descent * fontSize) +
        _round(ems.gap * fontSize);
    if (engine == browser || browser <= 0) return null;
    return browser / fontSize;
  }

  /// The ascent, descent and line gap of [family], in ems.
  FontEms emsOf(String? family) => _fonts[family ?? ''] ??= _measure(family);

  static double _round(double value) => (value + 0.5).floorToDouble();

  FontEms _measure(String? family) {
    const size = 1000.0;
    ui.Paragraph paragraph(ui.StrutStyle? strut) {
      final built =
          (ui.ParagraphBuilder(
                  ui.ParagraphStyle(
                    fontSize: size,
                    fontFamily: family,
                    strutStyle: strut,
                  ),
                )
                ..pushStyle(ui.TextStyle(fontSize: size, fontFamily: family))
                ..addText('Hx'))
              .build();
      return built..layout(const ui.ParagraphConstraints(width: 10000));
    }

    final whole = paragraph(null);
    final lineHeight = whole.height;
    final ascent = whole.computeLineMetrics().first.ascent;
    whole.dispose();
    // A strut without leading is ascent plus descent, with no line gap.
    final bare = paragraph(
      ui.StrutStyle(
        fontFamily: family,
        fontSize: size,
        leading: 0,
        forceStrutHeight: true,
      ),
    );
    final withoutGap = bare.height;
    bare.dispose();
    final gap = (lineHeight - withoutGap).clamp(0.0, lineHeight);
    final trueAscent = ascent - gap / 2;
    return (
      ascent: trueAscent / size,
      descent: (withoutGap - trueAscent) / size,
      gap: gap / size,
    );
  }
}
