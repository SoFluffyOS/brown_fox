import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_svg/src/text/svg_font_families.dart';
import 'package:fluffy_svg/src/text/svg_text_numbers.dart';

final RegExp _quotes = RegExp('["\']');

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

/// Text styles [PlatformSvgFonts] made since the process started; for tests.
int get platformTextStylesMade => _stylesMade;
var _stylesMade = 0;

/// A styler whose fonts stay as they are for the life of the process, so
/// text set in them is shaped once for every picture (see
/// [SvgShapeCache]).
abstract interface class SvgSettledStyler implements SvgTextStyler {}

/// Where SVG text gets its fonts: picks the font of each family list. An
/// app uses [PlatformSvgFonts], [SvgFonts.platform] by default. An engine
/// that sets text in fonts it picks itself, as a page sets its HTML text,
/// extends this class with the types of `package:fluffy_svg/engine.dart`,
/// which semantic versioning does not cover.
abstract base class SvgFonts {
  /// Fonts for subclasses to make.
  const SvgFonts();

  /// The styler of a document whose names are atoms of [atoms].
  SvgTextStyler stylerFor(AtomTable atoms);

  /// Family names as the platform's text engine knows them.
  static const SvgFonts platform = PlatformSvgFonts();
}

/// Fonts by the names the CSS `font-family` list gives, generic families
/// mapped to [sansSerif], [serif] and [monospace]. The text engine is given
/// the families of the list it has, a generic family as the family it
/// stands for, and finds a font for characters none of them has.
final class PlatformSvgFonts extends SvgFonts {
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
  /// Made again when the system's fonts change.
  static final Expando<_Families> _familiesByAtoms = Expando();

  _Families get _families {
    final generation = SvgFontFamilies.platform.generation;
    final known = _familiesByAtoms[atoms];
    if (known != null && known.generation == generation) return known;
    return _familiesByAtoms[atoms] = _Families(generation);
  }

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

  /// Characters past Latin script, which the first family of a list may
  /// lack, are set in every family of the list the system has; the others
  /// in the first alone, so the text engine looks up no other family.
  @override
  List<SvgFaceStretch> faces(String text, ComputedStyle style) {
    if (!SvgFontFamilies.platform.resolves || !_pastLatin(text)) {
      return const [];
    }
    final wider = _listOf(style.fontFamilyAtom).wider;
    if (wider == null) return const [];
    return [(start: 0, end: text.length, style: wider)];
  }

  /// Whether [text] has a character past Latin Extended-A.
  static bool _pastLatin(String text) {
    for (var index = 0; index < text.length; index++) {
      if (text.codeUnitAt(index) > 0x17F) return true;
    }
    return false;
  }

  @override
  ui.TextStyle textStyle(ComputedStyle style, {required int color}) {
    if (color != 0xFF000000) return _made(style, color);
    final black = _families.black[fonts] ??= Expando();
    return black[style] ??= _made(style, color);
  }

  ui.TextStyle _made(ComputedStyle style, int color) {
    _stylesMade++;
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
    final list = _listOf(atom);
    return (
      list.family,
      switch (list.fallback.isEmpty) {
        true => null,
        false => list.fallback,
      },
    );
  }

  _FamilyList _listOf(int atom) =>
      _families.lists[(fonts, atom)] ??= _FamilyList(_namesOf(atom));

  List<String> _namesOf(int atom) {
    if (atom < 0) return [fonts.sansSerif];
    return [
      for (final raw in atoms.resolve(atom).split(','))
        if (raw.trim().replaceAll(_quotes, '') case final name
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

/// The family lists and black text styles of one atom table, made while
/// the system's fonts are those of [generation].
final class _Families {
  _Families(this.generation);

  final int generation;
  final Map<(PlatformSvgFonts, int), _FamilyList> lists = {};
  final Map<PlatformSvgFonts, Expando<ui.TextStyle>> black = {};
}

/// The names of a `font-family` list, with generic families mapped, and
/// the families the text engine is given for them.
final class _FamilyList {
  factory _FamilyList(List<String> names) {
    final (family, fallback) = SvgFontFamilies.platform.resolve(names);
    return _FamilyList._(names, family, List.unmodifiable(fallback));
  }

  _FamilyList._(this.names, this.family, this.fallback);

  final List<String> names;
  final String? family;
  final List<String> fallback;

  /// The style for characters past Latin script, which sets them in every
  /// family of [names] the system has (see [_PlatformStyler.faces]), or
  /// `null` when that is [family] alone.
  late final ui.TextStyle? wider = _widerStyle();

  ui.TextStyle? _widerStyle() {
    final (first, rest) = SvgFontFamilies.platform.resolveAll(names);
    if (rest.isEmpty) return null;
    return ui.TextStyle(
      fontFamily: first,
      fontFamilyFallback: List.unmodifiable(rest),
    );
  }
}
