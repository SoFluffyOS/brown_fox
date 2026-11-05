import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';

/// Turns the computed style of an SVG `<text>` into the `dart:ui` text style
/// its glyphs are shaped with. One styler serves one document.
abstract interface class SvgTextStyler {
  /// The text style of [style], drawn in [color] (ARGB).
  ui.TextStyle textStyle(ComputedStyle style, {required int color});

  /// Asks for the faces the characters of [text] in [style] need, before
  /// they are shaped. Fonts that arrive later are drawn on the next paint.
  void prepareText(String text, ComputedStyle style);

  /// The x-height of the font of [style], in pixels.
  double xHeight(ComputedStyle style);

  /// The ascent and descent of the font of [style], in pixels, which the
  /// box of text spans; `null` when the text engine's line, set with no
  /// line height, gives them.
  ({double ascent, double descent})? fontExtent(ComputedStyle style);
}

/// Where SVG text gets its fonts: picks the font of each family list. A
/// page passes the fonts its HTML text uses; a standalone picture uses
/// [SvgFonts.platform] unless the host gives others.
abstract interface class SvgFonts {
  /// The styler of a document whose names are atoms of [atoms].
  SvgTextStyler stylerFor(AtomTable atoms);

  /// Family names as the platform's text engine knows them.
  static const SvgFonts platform = PlatformSvgFonts();
}

/// Fonts by the names the CSS `font-family` list gives, generic families
/// mapped to [sansSerif], [serif] and [monospace], left to the platform's
/// text engine and its fallback.
final class PlatformSvgFonts implements SvgFonts {
  const PlatformSvgFonts({
    this.sansSerif = 'sans-serif',
    this.serif = 'serif',
    this.monospace = 'monospace',
  });

  final String sansSerif;
  final String serif;
  final String monospace;

  @override
  SvgTextStyler stylerFor(AtomTable atoms) => _PlatformStyler(atoms, this);
}

final class _PlatformStyler implements SvgTextStyler {
  _PlatformStyler(this.atoms, this.fonts);

  final AtomTable atoms;
  final PlatformSvgFonts fonts;
  final Map<int, List<String>> _families = {};

  @override
  void prepareText(String text, ComputedStyle style) {}

  @override
  double xHeight(ComputedStyle style) => style.fontSize * 0.53;

  @override
  ({double ascent, double descent})? fontExtent(ComputedStyle style) => null;

  @override
  ui.TextStyle textStyle(ComputedStyle style, {required int color}) {
    final families = _familiesOf(style.fontFamilyAtom);
    return ui.TextStyle(
      color: ui.Color(color),
      fontSize: style.fontSize,
      fontWeight: _weight(style.fontWeight),
      fontStyle: switch (style.isItalic) {
        true => ui.FontStyle.italic,
        false => ui.FontStyle.normal,
      },
      fontFamily: families.firstOrNull,
      fontFamilyFallback: families.skip(1).toList(),
      letterSpacing: style.letterSpacing,
      wordSpacing: style.wordSpacing,
    );
  }

  List<String> _familiesOf(int atom) {
    if (atom < 0) return [fonts.sansSerif];
    return _families[atom] ??= [
      for (final raw in atoms.resolve(atom).split(','))
        if (raw.trim().replaceAll(RegExp('["\']'), '') case final name
            when name.isNotEmpty)
          switch (name.toLowerCase()) {
            'sans-serif' || 'system-ui' => fonts.sansSerif,
            'serif' => fonts.serif,
            'monospace' => fonts.monospace,
            _ => name,
          },
    ];
  }

  static ui.FontWeight _weight(double weight) =>
      ui.FontWeight.values[((weight / 100).round() - 1).clamp(0, 8)];
}
