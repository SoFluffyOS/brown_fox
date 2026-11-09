import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/text/font_resolver.dart';
import 'package:fluffy_render/src/text/system_fonts/system_fonts.dart';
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

  @override
  ({double ascent, double descent})? fontExtentAt(
    ComputedStyle style,
    double scale,
  ) => builder.boxes.contentAreaAt(style, scale);

  /// The faces the page's text would set [text] in: Chrome's face for
  /// characters the fonts of [style] lack, and over it the color emoji
  /// font for emoji.
  @override
  List<SvgFaceStretch> faces(String text, ComputedStyle style) {
    final hinted = builder.hintedFaces(text, style);
    final emoji = switch (builder.fonts.platform) {
      null => null,
      _ => EmojiPresentation.runsIn(text),
    };
    final emojiStyle = switch (emoji) {
      null => null,
      _ => builder.cachedEmojiStyle(style),
    };
    final emojiRuns = switch (emojiStyle) {
      null => const <(int, int)>[],
      _ => emoji ?? const <(int, int)>[],
    };
    if (hinted.isEmpty && emojiRuns.isEmpty) return const [];
    final cuts = <int>{
      for (final (start, end, _) in hinted) ...[start, end],
      for (final (start, end) in emojiRuns) ...[start, end],
    }.toList()..sort();
    final stretches = <SvgFaceStretch>[];
    for (var index = 0; index + 1 < cuts.length; index++) {
      final from = cuts[index];
      final to = cuts[index + 1];
      final inEmoji = emojiRuns.any((run) => run.$1 <= from && to <= run.$2);
      final faced = switch (emojiStyle) {
        final emojiFace? when inEmoji => emojiFace,
        _ => _facedAt(hinted, from, to, style),
      };
      if (faced == null) continue;
      stretches.add((start: from, end: to, style: faced));
    }
    return stretches;
  }

  ui.TextStyle? _facedAt(
    List<(int, int, String)> hinted,
    int from,
    int to,
    ComputedStyle style,
  ) {
    for (final (start, end, face) in hinted) {
      if (start <= from && to <= end) {
        return builder.cachedFacedStyle(style, face);
      }
    }
    return null;
  }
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
