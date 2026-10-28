import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/text/text_style_builder.dart';

/// How text of `text-combine-upright: all` is set across in the room of one
/// em: the font's narrower forms of its glyphs are tried in turn, half,
/// third and quarter width, and the first that brings the text to within
/// a tenth of an em of the room is taken; text that none does is squeezed
/// to it.
typedef CombinedFit = ({
  List<ui.FontFeature>? features,
  double width,
  double thickness,
});

/// Works out the [CombinedFit] of combined text.
final class CombinedText {
  CombinedText(this._builder);

  final TextStyleBuilder _builder;

  final Map<ComputedStyle, Map<String, CombinedFit>> _fits = HashMap.identity();

  static const List<List<ui.FontFeature>> _narrower = [
    [ui.FontFeature.enable('hwid')],
    [ui.FontFeature.enable('twid')],
    [ui.FontFeature.enable('qwid')],
  ];

  /// How far past an em the box of combined text may reach, which is as
  /// thick across the line as the text is wide, up to this.
  static const double _margin = 1.1;

  /// Forgets what was worked out, when fonts changed.
  void clear() => _fits.clear();

  /// The fit of [text] in [style]: the features of the form it is set in,
  /// its width in that form, and the thickness of its box across the line.
  CombinedFit fit(ComputedStyle style, String text) {
    final known = _fits[style] ??= {};
    return known[text] ??= _work(style, text);
  }

  CombinedFit _work(ComputedStyle style, String text) {
    final em = style.fontSize;
    var features = const <ui.FontFeature>[];
    var width = _widthOf(style, text, null);
    if (width > em) {
      for (final variant in _narrower) {
        final narrowed = _widthOf(style, text, variant);
        if (narrowed > em * _margin) continue;
        features = variant;
        width = narrowed;
        break;
      }
    }
    // Chrome keeps boxes to sixty-fourths of a pixel.
    final thickness = (math.min(width, em * _margin) * 64).round() / 64;
    return (
      features: switch (features.isEmpty) {
        true => null,
        false => features,
      },
      width: width,
      thickness: thickness,
    );
  }

  double _widthOf(
    ComputedStyle style,
    String text,
    List<ui.FontFeature>? features,
  ) {
    final paragraph =
        (ui.ParagraphBuilder(
                ui.ParagraphStyle(textDirection: ui.TextDirection.ltr),
              )
              ..pushStyle(
                _builder.textStyle(
                  style,
                  decorated: false,
                  fontFeatures: features,
                ),
              )
              ..addText(text))
            .build()
          ..layout(const ui.ParagraphConstraints(width: double.infinity));
    final width = paragraph.maxIntrinsicWidth;
    paragraph.dispose();
    return width;
  }
}
