import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/text/font_resolver.dart';
import 'package:fluffy_render/src/text/text_style_builder.dart';
import 'package:fluffy_svg/fluffy_svg.dart';

/// SVG text set as the page's own text is: the same fonts, picked as Chrome
/// picks them.
final class SvgTextStyles implements SvgTextStyler {
  SvgTextStyles(this.builder);

  final TextStyleBuilder builder;

  @override
  ui.TextStyle textStyle(ComputedStyle style, {required int color}) =>
      builder.textStyle(style, colorOverride: color);

  @override
  void prepareText(String text, ComputedStyle style) =>
      builder.prepareText(text, style);

  @override
  double xHeight(ComputedStyle style) => builder.xHeight(style);

  /// The font's own ascent and descent, as Chrome's box of text spans
  /// them: the text styles carry the page's line height.
  @override
  ({double ascent, double descent})? fontExtent(ComputedStyle style) =>
      builder.boxes.contentArea(style);
}

/// The fonts of a [FontResolver] for standalone SVG pictures, one per
/// resolver so pictures parsed with it share the picture cache.
final class ResolverSvgFonts implements SvgFonts {
  ResolverSvgFonts._(this.fonts);

  final FontResolver fonts;

  static final Expando<ResolverSvgFonts> _made = Expando();

  @override
  SvgTextStyler stylerFor(AtomTable atoms) =>
      SvgTextStyles(TextStyleBuilder(atoms, fonts));
}

/// The SVG fonts of a resolver.
extension FontResolverSvg on FontResolver {
  /// SVG text set in this resolver's fonts.
  SvgFonts get svg => ResolverSvgFonts._made[this] ??= ResolverSvgFonts._(this);
}
