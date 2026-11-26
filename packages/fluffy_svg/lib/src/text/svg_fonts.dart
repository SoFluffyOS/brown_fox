import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_svg/src/text/svg_text_numbers.dart';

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

  /// The ascent and descent of the font of [style], in user units, rounded
  /// at the size the text is drawn at on a screen [scale] times its user
  /// units, as Chrome scales the font of text drawn smaller or larger;
  /// `null` as for [fontExtent].
  ({double ascent, double descent})? fontExtentAt(
    ComputedStyle style,
    double scale,
  );

  /// The stretches of [text] in [style] set in a face of their own, as code
  /// unit offsets with the style pushed over them, in order: emoji in the
  /// color emoji font, and characters the fonts of [style] lack in the face
  /// Chrome picks for them. Empty when there are none.
  List<SvgFaceStretch> faces(String text, ComputedStyle style);
}

/// A stretch of text, from [start] to [end], set in the font list of
/// [style] (see [SvgTextStyler.faces]).
typedef SvgFaceStretch = ({int start, int end, ui.TextStyle style});

/// A styler whose fonts stay as they are for the life of the process, so
/// text set in them is shaped once for every picture (see
/// [SvgShapeCache]).
abstract interface class SvgSettledStyler implements SvgTextStyler {}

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
  /// Fonts by name, with [sansSerif], [serif] and [monospace] for the generic families.
  const PlatformSvgFonts({
    this.sansSerif = 'sans-serif',
    this.serif = 'serif',
    this.monospace = 'monospace',
  });

  /// The family used for `sans-serif`.
  final String sansSerif;

  /// The family used for `serif`.
  final String serif;

  /// The family used for `monospace`.
  final String monospace;

  /// Text styles made since the process started; for tests.
  static int stylesMade = 0;

  @override
  SvgTextStyler stylerFor(AtomTable atoms) => _PlatformStyler(atoms, this);
}

final class _PlatformStyler implements SvgSettledStyler {
  _PlatformStyler(this.atoms, this.fonts);

  final AtomTable atoms;
  final PlatformSvgFonts fonts;

  /// The families of each `font-family` list, the same lists for every
  /// picture over the same atoms: a text style hashes its fallback list by
  /// identity, so text set alike is found alike (see [SvgShapeCache]).
  static final Expando<Map<(PlatformSvgFonts, int), (String?, List<String>)>>
  _familiesByAtoms = Expando();

  late final Map<(PlatformSvgFonts, int), (String?, List<String>)> _families =
      _familiesByAtoms[atoms] ??= {};

  @override
  void prepareText(String text, ComputedStyle style) {}

  @override
  double xHeight(ComputedStyle style) => style.textFontSize * 0.53;

  @override
  ({double ascent, double descent})? fontExtent(ComputedStyle style) => null;

  @override
  ({double ascent, double descent})? fontExtentAt(
    ComputedStyle style,
    double scale,
  ) => null;

  @override
  List<SvgFaceStretch> faces(String text, ComputedStyle style) => const [];

  /// The black text styles of computed styles, which text is shaped and
  /// measured with, kept for every picture over the same atoms.
  static final Expando<Map<PlatformSvgFonts, Expando<ui.TextStyle>>>
  _blackByAtoms = Expando();

  late final Expando<ui.TextStyle> _black =
      (_blackByAtoms[atoms] ??= {})[fonts] ??= Expando();

  @override
  ui.TextStyle textStyle(ComputedStyle style, {required int color}) {
    if (color != 0xFF000000) return _made(style, color);
    return _black[style] ??= _made(style, color);
  }

  ui.TextStyle _made(ComputedStyle style, int color) {
    PlatformSvgFonts.stylesMade++;
    final (family, fallback) = _familiesOf(style.fontFamilyAtom);
    return ui.TextStyle(
      color: ui.Color(color),
      fontSize: style.textFontSize,
      fontWeight: _weight(style.fontWeight),
      fontStyle: switch (style.isItalic) {
        true => ui.FontStyle.italic,
        false => ui.FontStyle.normal,
      },
      fontFamily: family,
      fontFamilyFallback: fallback,
      letterSpacing: style.textLetterSpacing,
      wordSpacing: style.textWordSpacing,
    );
  }

  (String?, List<String>?) _familiesOf(int atom) {
    if (atom < 0) return (fonts.sansSerif, null);
    final (family, fallback) = _families[(fonts, atom)] ??= _read(atom);
    return (
      family,
      switch (fallback.isEmpty) {
        true => null,
        false => fallback,
      },
    );
  }

  (String?, List<String>) _read(int atom) {
    final names = [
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
    return switch (names) {
      [] => (null, const []),
      [final first, ...final rest] => (first, List.unmodifiable(rest)),
    };
  }

  static ui.FontWeight _weight(double weight) =>
      ui.FontWeight.values[((weight / 100).round() - 1).clamp(0, 8)];
}
