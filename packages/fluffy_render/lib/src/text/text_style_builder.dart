import 'dart:collection';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/text/combined_text.dart';
import 'package:fluffy_render/src/text/device_units.dart';
import 'package:fluffy_render/src/text/font_char_widths.dart';
import 'package:fluffy_render/src/text/font_resolver.dart';
import 'package:fluffy_render/src/text/font_x_height.dart';
import 'package:fluffy_render/src/text/inline_metrics.dart';
import 'package:fluffy_render/src/text/line_spacing.dart';
import 'package:fluffy_render/src/text/native_number.dart';
import 'package:fluffy_render/src/text/style_features.dart';
import 'package:fluffy_render/src/text/text_shadows.dart';
import 'package:fluffy_render/src/text/upright_styles.dart';
import 'package:fluffy_render/src/text/upright_text.dart';

/// Turns computed styles into the `dart:ui` text styles paragraphs need.
final class TextStyleBuilder {
  TextStyleBuilder(this.atoms, this.fonts, {double deviceScale = 1})
    : units = DeviceUnits(deviceScale);

  final AtomTable atoms;
  final FontResolver fonts;
  final LineSpacing _spacing = LineSpacing();
  final Map<ComputedStyle, ui.TextStyle> _decorated = HashMap.identity();
  final Map<ComputedStyle, ui.TextStyle> _plain = HashMap.identity();
  final Map<ComputedStyle, List<ui.TextStyle?>> _separators =
      HashMap.identity();
  final Map<ComputedStyle, List<ui.TextStyle?>> _plainSeparators =
      HashMap.identity();
  final Map<ComputedStyle, double> _spaces = HashMap.identity();
  final Map<ComputedStyle, Map<String, double>> _widths = HashMap.identity();
  final Map<ComputedStyle, ui.TextStyle> _small = HashMap.identity();
  final Map<ComputedStyle, Map<int, ui.TextStyle?>> _rooms = HashMap.identity();
  final Map<ComputedStyle, ui.TextStyle> _unspaced = HashMap.identity();
  final Map<ComputedStyle, CharWidths> _chars = HashMap.identity();

  /// The advance of `0` by font list, weight, slant and size.
  final Map<(int, double, bool, double, int), double> _zeros = {};
  final Map<ComputedStyle, ui.TextStyle?> _emoji = HashMap.identity();
  var _fontVersion = 0;
  var _fallbackVersion = 0;

  /// The styles and advances of glyphs set upright in vertical lines.
  late final UprightStyles upright = UprightStyles(this);

  /// The OpenType features each style asks for.
  late final StyleFeatures features = StyleFeatures(atoms);

  /// How text combined into the room of one upright glyph is set.
  late final CombinedText combined = CombinedText(this);

  /// The inline boxes of lines, measured as Chrome measures them.
  late final InlineMetrics boxes = InlineMetrics(
    units,
    (style) => _scaledEms(fontOf(style).metricsFamily),
    (style, group, sample, face, emoji) {
      final font = switch ((face, emoji)) {
        (null, false) => fontOf(style),
        (null, true) =>
          fonts.resolveEmoji(_familyList(style), lang: langOf(style)) ??
              fontOf(style),
        (final faced?, _) => _facedFont(style, faced, emoji),
      };
      return _spacing.emsDrawing(font.family, font.fallbacks, group, sample);
    },
  );

  /// The ascent, descent and line gap of [family] in ems, at the exact scale
  /// of a face whose `size-adjust` was written into it.
  FontEms _scaledEms(String? family) {
    final ems = _spacing.emsOf(family);
    final scale = fonts.metricScaleOf(family);
    if (scale == 1) return ems;
    return (
      ascent: ems.ascent * scale,
      descent: ems.descent * scale,
      gap: ems.gap * scale,
    );
  }

  /// The inline boxes, measured afresh when fonts changed since.
  InlineMetrics get freshBoxes {
    _dropStaleStyles();
    return boxes;
  }

  /// The text style of [style], kept: one pool style makes one text style.
  /// With [decorated] off the style carries no text decoration.
  ui.TextStyle cachedTextStyle(ComputedStyle style, {bool decorated = true}) {
    _dropStaleStyles();
    final kept = switch (decorated) {
      true => _decorated,
      false => _plain,
    };
    return kept[style] ??= textStyle(
      style,
      decorated: decorated,
      inLine: true,
      separatorsApart: true,
    );
  }

  /// Loads the faces Chrome draws the characters of [text] in that the
  /// fonts of [style] lack, before a text style for it is made.
  void prepareText(String text, ComputedStyle style) {
    if (fonts.platform == null) return;
    fonts.prepareText(text, _familyList(style), lang: langOf(style));
  }

  /// The stretches of [text] in [style] Chrome draws with another face
  /// than the text style of [style] does (see [FontResolver.hintedFaces]).
  List<(int, int, String)> hintedFaces(String text, ComputedStyle style) {
    if (fonts.platform == null) return const [];
    return fonts.hintedFaces(text, _familyList(style), lang: langOf(style));
  }

  /// The style characters of [style] Chrome draws with the face [face] are
  /// pushed in, over the style of their text: only the font list changes,
  /// [face] moved ahead of the faces characters fell back to.
  ui.TextStyle cachedFacedStyle(ComputedStyle style, String face) {
    _dropStaleStyles();
    final kept = _faced[style] ??= {};
    if (kept[face] case final known?) return known;
    final faced = fonts.resolveFaced(
      _familyList(style),
      face,
      lang: langOf(style),
    );
    return kept[face] = ui.TextStyle(
      fontFamily: faced.family,
      fontFamilyFallback: faced.fallbacks,
    );
  }

  final Map<ComputedStyle, Map<String, ui.TextStyle>> _faced =
      HashMap.identity();

  /// The style of characters of [style] drawn with the face [face] behind
  /// a zero-width joiner that starts them: [face] ahead of every family,
  /// so the joiner, which the first family of a list draws, is shaped with
  /// the letters it joins.
  ui.TextStyle cachedLeadingFacedStyle(ComputedStyle style, String face) {
    _dropStaleStyles();
    final kept = _leadingFaced[style] ??= {};
    if (kept[face] case final known?) return known;
    final font = fontOf(style);
    return kept[face] = ui.TextStyle(
      fontFamily: face,
      fontFamilyFallback: [
        ?font.family,
        for (final family in font.fallbacks)
          if (family != face) family,
      ],
    );
  }

  final Map<ComputedStyle, Map<String, ui.TextStyle>> _leadingFaced =
      HashMap.identity();

  /// The style of an emoji sequence of [style] a variation selector asks
  /// the emoji form of: the color emoji face ahead of every family, as
  /// Chrome draws ☀️ in color where the page's font has a ☀ of its own.
  /// `null` while no text asked for one.
  ui.TextStyle? cachedEmojiFormStyle(ComputedStyle style) {
    return switch (fonts.emojiFormFamily) {
      null => null,
      final face => cachedLeadingFacedStyle(style, face),
    };
  }

  /// The font list [style] is measured in where Chrome draws its text with
  /// [face], ahead of the families [style] names when [leading].
  ResolvedFont _facedFont(ComputedStyle style, String face, bool leading) {
    if (!leading) {
      return fonts.resolveFaced(_familyList(style), face, lang: langOf(style));
    }
    final font = fontOf(style);
    return ResolvedFont(face, [
      ?font.family,
      for (final family in font.fallbacks)
        if (family != face) family,
    ]);
  }

  /// How much wider Chrome draws a space of [style] that is all of its run
  /// in a document in Chinese, Japanese or Korean: it shapes the run in
  /// the script of the document's language, so a CJK font's own space for
  /// the language is taken (0.28em in Korean where Noto Sans CJK's is
  /// 0.224em), where the text engine shapes a run of spaces in no script
  /// and takes the font's common one.
  double loneSpaceExtra(ComputedStyle style) {
    _dropStaleStyles();
    return _loneSpaces[style] ??= _loneSpaceExtra(style);
  }

  final Map<ComputedStyle, double> _loneSpaces = HashMap.identity();

  double _loneSpaceExtra(ComputedStyle style) {
    final sample = switch (fonts.localeFor(langOf(style))?.languageCode) {
      'ko' => '\uD55C',
      'ja' => '\u3042',
      'zh' => '\u4E2D',
      _ => null,
    };
    if (sample == null || style.fontSize <= 0) return 0;
    final text = cachedTextStyle(style, decorated: false);
    double width(String content) {
      final paragraph =
          (ui.ParagraphBuilder(
                  ui.ParagraphStyle(textDirection: ui.TextDirection.ltr),
                )
                ..pushStyle(text)
                ..addText(content))
              .build()
            ..layout(const ui.ParagraphConstraints(width: double.infinity));
      final measured = paragraph.maxIntrinsicWidth;
      paragraph.dispose();
      return measured;
    }

    final extra = width('$sample ') - width(sample) - width(' ');
    return switch (extra.abs() < 0.01) {
      true => 0,
      false => extra,
    };
  }

  /// The style emoji in [style] are pushed in, over the style of their
  /// text: only the font list changes, the color emoji font moved ahead of
  /// the fonts other text falls back to. `null` while no emoji fell back.
  ui.TextStyle? cachedEmojiStyle(ComputedStyle style) {
    _dropStaleStyles();
    if (_emoji.containsKey(style)) return _emoji[style];
    final font = fonts.resolveEmoji(_familyList(style), lang: langOf(style));
    return _emoji[style] = switch (font) {
      null => null,
      final emoji => ui.TextStyle(
        fontFamily: emoji.family,
        fontFamilyFallback: emoji.fallbacks,
      ),
    };
  }

  /// The text style of [style] without its letter spacing, for the
  /// characters that take none. Kept like [cachedTextStyle].
  ui.TextStyle cachedUnspacedStyle(ComputedStyle style) {
    _dropStaleStyles();
    return _unspaced[style] ??= textStyle(
      style,
      decorated: false,
      inLine: true,
      separatorsApart: true,
      extraSpacing: -style.letterSpacing,
    );
  }

  /// The text style of the word separator [unit], a space or a no-break
  /// space, of [style]: the text engine adds word spacing to a space that
  /// ends neither a run nor a style and to no no-break space, where Chrome
  /// adds it to both, so each separator stands in a style of its own that
  /// gives it the room. Kept like [cachedTextStyle].
  ///
  /// Where the text is not decorated the glyph is drawn at the size that
  /// makes its advance the space's and the room together, which nothing
  /// shows. Otherwise the room is letter spacing, which the text engine
  /// splits around the glyph and so moves a line that starts with it by half
  /// the room.
  ui.TextStyle cachedSeparatorStyle(
    ComputedStyle style, {
    required int unit,
    bool decorated = true,
  }) {
    _dropStaleStyles();
    final kept = switch (decorated) {
      true => _separators,
      false => _plainSeparators,
    };
    final slot = switch (unit) {
      0xA0 => 1,
      _ => 0,
    };
    final styles = kept[style] ??= List.filled(2, null);
    return styles[slot] ??= _separatorStyle(style, unit, decorated: decorated);
  }

  /// The text style of a space of [style] that stands [extra] wider than
  /// it would, word spacing included, as on a justified line.
  ui.TextStyle stretchedSpaceStyle(
    ComputedStyle style,
    double extra, {
    bool decorated = true,
  }) => textStyle(
    style,
    decorated: decorated,
    inLine: true,
    asSeparator: true,
    extraSpacing: extra,
  );

  /// The text style of a space of [style] that advances [width], letter
  /// spacing included, as a tab does, or `null` when no size of the glyph
  /// comes near. The text engine hangs a space at the end of a line whatever
  /// its size, where it wraps the room of a spacer; the glyph is drawn at the
  /// size that gives the advance, which nothing shows. A [glued] room is a
  /// no-break space, sized by its own glyph: a font may advance it otherwise
  /// than its space. Kept like [cachedTextStyle].
  ui.TextStyle? cachedRoomStyle(
    ComputedStyle style,
    double width, {
    bool glued = false,
  }) {
    _dropStaleStyles();
    final known = _rooms[style] ??= {};
    if (known.length > _widthsLimit) known.clear();
    final unit = switch (glued) {
      true => 0xA0,
      false => 0x20,
    };
    final key = (width * _roomKeyScale).round() * 2 + unit % 2;
    if (known.containsKey(key)) return known[key];
    final advance = switch (glued) {
      true => _separatorAdvance(style, unit, 1),
      false => spaceAdvance(style),
    };
    final target = width - style.letterSpacing;
    final scale = _scaleFor(style, unit, advance, target);
    if (scale == null) return known[key] = null;
    // The advance moves in small steps with the size, so what is left to the
    // width is given as letter spacing, which the text engine adds as it is:
    // a room is as wide as asked, to the last digit, where text measured
    // beside it is summed.
    final residual = target - _separatorAdvance(style, unit, scale);
    return known[key] = textStyle(
      style,
      decorated: false,
      inLine: true,
      separatorsApart: true,
      scale: scale,
      extraSpacing: residual,
    );
  }

  static const double _roomKeyScale = 4096;

  /// How wide [text] is set in [style] on one line, kept: the room a tab
  /// measures its stop from.
  double textWidth(ComputedStyle style, String text) {
    _dropStaleStyles();
    final known = _widths[style] ??= {};
    if (known.length > _widthsLimit) known.clear();
    return known[text] ??= _measuredWidth(style, text);
  }

  static const int _widthsLimit = 4096;

  double _measuredWidth(ComputedStyle style, String text) {
    final builder = ui.ParagraphBuilder(paragraphStyle(style, strut: false))
      ..pushStyle(cachedTextStyle(style))
      ..addText(text);
    final paragraph = builder.build()
      ..layout(const ui.ParagraphConstraints(width: 100000));
    final width = paragraph.maxIntrinsicWidth;
    paragraph.dispose();
    return width;
  }

  /// How far a space advances in the font of [style]: what a tab stop of
  /// `tab-size: 1` is, before the letter and word spacing.
  double spaceAdvance(ComputedStyle style) {
    _dropStaleStyles();
    return _spaces[style] ??= _separatorAdvance(style, 0x20, 1);
  }

  ui.TextStyle _separatorStyle(
    ComputedStyle style,
    int unit, {
    required bool decorated,
  }) {
    final drawsLines = decorated && style.decorationLine != 0;
    final scale = switch (drawsLines) {
      true => null,
      false => _separatorScale(style, unit),
    };
    if (scale == null) {
      return textStyle(
        style,
        decorated: decorated,
        inLine: true,
        asSeparator: true,
      );
    }
    return textStyle(
      style,
      decorated: decorated,
      inLine: true,
      separatorsApart: true,
      scale: scale,
    );
  }

  /// The factor of the font size at which the glyph of [unit] advances as
  /// far as it does and the word spacing of [style] more, or `null` when no
  /// size comes near. The advance is not quite proportional to the size and
  /// moves in small steps, so the size is measured and corrected a few times
  /// and the closest is taken.
  double? _separatorScale(ComputedStyle style, int unit) {
    final advance = _separatorAdvance(style, unit, 1);
    return _scaleFor(style, unit, advance, advance + style.wordSpacing);
  }

  /// The factor at which the glyph of [unit], which advances [advance] at the
  /// size of [style], advances [target], by the same search.
  double? _scaleFor(
    ComputedStyle style,
    int unit,
    double advance,
    double target,
  ) {
    if (advance <= 0 || target <= 0) return null;
    var scale = target / advance;
    double? best;
    var bestOff = double.infinity;
    for (var step = 0; step < _scaleSteps; step++) {
      final got = _separatorAdvance(style, unit, scale);
      final off = (got - target).abs();
      if (off < bestOff) {
        best = scale;
        bestOff = off;
      }
      if (off <= _advanceExact || got <= 0) break;
      scale *= target / got;
    }
    return switch (bestOff <= _advanceSlack) {
      true => best,
      false => null,
    };
  }

  static const int _scaleSteps = 6;
  static const double _advanceExact = 0.0005;
  static const double _advanceSlack = 0.006;

  /// How far the glyph of [unit] advances in the font of [style] drawn
  /// [scale] times its size, without the letter spacing.
  double _separatorAdvance(ComputedStyle style, int unit, double scale) {
    final builder = ui.ParagraphBuilder(paragraphStyle(style, strut: false))
      ..pushStyle(
        textStyle(
          style,
          decorated: false,
          inLine: true,
          separatorsApart: true,
          extraSpacing: -style.letterSpacing,
          scale: scale,
        ),
      )
      ..addText(String.fromCharCode(unit));
    final paragraph = builder.build()
      ..layout(const ui.ParagraphConstraints(width: 100000));
    final advance = paragraph.maxIntrinsicWidth;
    paragraph.dispose();
    return advance;
  }

  void _dropStaleStyles() {
    if (_fallbackVersion != fonts.fallbackVersion) _dropFontLists();
    if (_fontVersion == fonts.version) return;
    _fontVersion = fonts.version;
    _langs.clear();
    _decorated.clear();
    _plain.clear();
    _rooms.clear();
    _unspaced.clear();
    _separators.clear();
    _plainSeparators.clear();
    _spaces.clear();
    _widths.clear();
    _small.clear();
    _chars.clear();
    _zeros.clear();
    _emoji.clear();
    _faced.clear();
    _leadingFaced.clear();
    _loneSpaces.clear();
    _spacing.clear();
    upright.clear();
    combined.clear();
    boxes.clear();
  }

  /// Drops the text styles, which name the fonts characters fall back to,
  /// and keeps what was measured.
  void _dropFontLists() {
    _fallbackVersion = fonts.fallbackVersion;
    _decorated.clear();
    _plain.clear();
    _rooms.clear();
    _unspaced.clear();
    _separators.clear();
    _plainSeparators.clear();
    _small.clear();
    _emoji.clear();
    _faced.clear();
    _leadingFaced.clear();
  }

  /// Small capitals: no font here carries them, so the capital letters are
  /// drawn at [smallCapsScale] of the size rounded to a whole pixel of the
  /// screen, halves up, as Chrome sizes the font it synthesizes them in.
  ui.TextStyle cachedSmallCapsStyle(ComputedStyle style) {
    _dropStaleStyles();
    final size = style.fontSize;
    final scale = switch (size > 0) {
      true => units.whole(size * smallCapsScale) / size,
      false => smallCapsScale,
    };
    return _small[style] ??= textStyle(style, scale: scale, inLine: true);
  }

  static const double smallCapsScale = 0.7;

  /// The parsed `text-shadow`s of styles.
  late final TextShadows shadows = TextShadows(atoms);

  /// A style pushed over every other in a paragraph drawn for the shadow
  /// [pass]: text of [style] takes its shadow's color, at [alpha] of it,
  /// or none when its shadow is not drawn in this pass. Hidden text casts
  /// no shadow.
  ui.TextStyle shadowTint(
    ComputedStyle style,
    TextShadowPass pass,
    double alpha,
  ) {
    final hidden = !style.isVisible || fontOf(style).blocked;
    final color = switch (hidden) {
      true => 0,
      false => _faded(shadows.colorIn(style, pass), alpha),
    };
    return ui.TextStyle(
      color: ui.Color(color),
      decorationColor: ui.Color(color),
    );
  }

  /// A style that draws the text of [style] at [alpha] of its colors, laid
  /// over the text style [style] gives, for text in an inline box with
  /// `opacity`: the box is no layer of its own, so its glyphs fade instead.
  ui.TextStyle fadedStyle(ComputedStyle style, double alpha) {
    final waiting = fontOf(style).blocked;
    final hidden = !style.isVisible || waiting;
    final color = switch (hidden) {
      true => 0,
      false => fillColor(style),
    };
    final decorationColor = switch (style.kindOf(Prop.textDecorationColor)) {
      ValueKind.color => style.numberOf(Prop.textDecorationColor).toInt(),
      _ => style.color,
    };
    return ui.TextStyle(
      color: ui.Color(_faded(color, alpha)),
      decorationColor: ui.Color(_faded(decorationColor, alpha)),
    );
  }

  /// The color the glyphs of [style] are filled with: its
  /// `-webkit-text-fill-color` when one is set, else its text color, as
  /// Chrome fills them; the color goes on to decorations all the same.
  static int fillColor(ComputedStyle style) =>
      switch (style.kindOf(Prop.textFillColor)) {
        ValueKind.color => style.numberOf(Prop.textFillColor).toInt(),
        _ => style.color,
      };

  static int _faded(int argb, double alpha) {
    final faded = (((argb >> 24) & 0xFF) * alpha.clamp(0.0, 1.0)).round();
    return (faded << 24) | (argb & 0xFFFFFF);
  }

  /// The text style of [style]. [inLine] is for text in the lines of a
  /// block, whose height comes from the inline boxes worked out in layout
  /// and the block's strut alone: its own runs are given no height, so they
  /// never move a line.
  ///
  /// [unseen] text takes its room undrawn, [extraSpacing] adds to its
  /// letter spacing and [fontFeatures] turn on OpenType features. A
  /// [asSeparator] style is for one word separator: its word spacing is
  /// given as letter spacing. With [separatorsApart] the text engine adds no
  /// word spacing, as the separators stand in styles of their own. Text shadows are drawn apart from the text (see
  /// [TextShadows]); [nativeShadows] has the text engine draw them, for a
  /// paragraph drawn on its own.
  ui.TextStyle textStyle(
    ComputedStyle style, {
    int? colorOverride,
    bool decorated = true,
    double scale = 1,
    bool inLine = false,
    bool unseen = false,
    double extraSpacing = 0,
    bool asSeparator = false,
    bool separatorsApart = false,
    List<ui.FontFeature>? fontFeatures,
    bool nativeShadows = false,
  }) {
    final font = fontOf(style);
    // A shrunken run (small-caps) keeps its natural height: the block's strut
    // sets the line, and a run with the line height scaled up would stand on
    // a different baseline and grow the line.
    final lineHeight = switch (_heightMultiplier(style, font.family)) {
      _ when inLine => _flatRun,
      final multiplier? when scale == 1 => multiplier,
      _ => null,
    };
    final fontSize = NativeNumber.finite(style.fontSize * scale);
    // Hidden text still takes its space, so it is drawn invisibly; so is
    // text waiting for a web font, which stands in the fallback's room.
    final hidden = !style.isVisible || unseen || font.blocked;
    final wordRoom = NativeNumber.finite(style.wordSpacing * scale);
    final spacing =
        style.letterSpacing +
        extraSpacing +
        switch (asSeparator) {
          true => wordRoom,
          false => 0,
        };
    return ui.TextStyle(
      color: ui.Color(switch (hidden) {
        true => 0x00000000,
        false => colorOverride ?? fillColor(style),
      }),
      fontSize: fontSize,
      fontWeight: _faceWeight(style, font),
      fontVariations: _variationsOf(style, fontSize, webFont: font.isWebFont),
      fontStyle: _faceStyle(style, font),
      fontFamily: font.family,
      fontFamilyFallback: font.fallbacks,
      // Always given, so text set to none inside text spaced out is not
      // spaced as the text around it.
      letterSpacing: NativeNumber.finite(spacing),
      // Always given, so a run with none does not take the room of the run
      // around it.
      wordSpacing: switch (asSeparator || separatorsApart) {
        true => 0,
        false => wordRoom,
      },
      fontFeatures: switch ((features.of(style), fontFeatures)) {
        (final own?, final extra?) => [...own, ...extra],
        (final own, final extra) => own ?? extra,
      },
      height: NativeNumber.finiteOrNull(lineHeight),
      leadingDistribution: switch (inLine) {
        true => ui.TextLeadingDistribution.proportional,
        false => ui.TextLeadingDistribution.even,
      },
      textBaseline: ui.TextBaseline.alphabetic,
      locale: fonts.localeFor(langOf(style)),
      // Decorations are drawn apart from the text (see `TextDecorations`).
      decoration: ui.TextDecoration.none,
      decorationColor: ui.Color(
        switch (style.kindOf(Prop.textDecorationColor)) {
          ValueKind.color => style.numberOf(Prop.textDecorationColor).toInt(),
          _ => colorOverride ?? style.color,
        },
      ),
      shadows: switch (hidden || !nativeShadows) {
        true => null,
        false => shadows.native(style),
      },
    );
  }

  /// A run's line height in lines: as little as the text engine allows,
  /// spread in proportion so the run reaches neither above nor below its
  /// baseline.
  static const double _flatRun = 0.001;

  /// The strut of a block in [style]: the root inline box of its lines,
  /// reaching as far above and below the baseline as [InlineMetrics.box]
  /// says. The text engine spreads a strut's line height evenly around the
  /// font's own ascent and descent, so a strut of the block's font at
  /// another size and height is chosen to land on those two numbers.
  ui.StrutStyle strut(ComputedStyle style, {bool force = false}) {
    _dropStaleStyles();
    final font = fontOf(style);
    final box = boxes.box(style);
    final ems = _spacing.emsOf(font.family);
    final spread = ems.ascent - ems.descent;
    final total = box.ascent + box.descent;
    final size = (box.ascent - box.descent) / spread;
    final lands = spread > 0.05 && size.isFinite && size >= 0.5 && total > 0;
    if (!lands) {
      return ui.StrutStyle(
        fontFamily: font.family,
        fontSize: switch (total > 0) {
          true => NativeNumber.finite(style.fontSize),
          false => 0,
        },
        height: switch (total > 0 && style.fontSize > 0) {
          true => NativeNumber.finiteOrNull(total / style.fontSize),
          false => null,
        },
        leading: 0,
        leadingDistribution: ui.TextLeadingDistribution.even,
        forceStrutHeight: force,
      );
    }
    return ui.StrutStyle(
      fontFamily: font.family,
      fontSize: size,
      height: NativeNumber.finiteOrNull(total / size),
      leading: 0,
      leadingDistribution: ui.TextLeadingDistribution.even,
      forceStrutHeight: force,
    );
  }

  /// How far below the baseline `vertical-align: middle` moves an inline
  /// box in [style] inside a box in [parent]: its middle to half the
  /// parent's x-height above the baseline, both halves in sixty-fourths of
  /// a pixel as Chrome keeps them; 0 for any other alignment.
  double middleShift(ComputedStyle style, ComputedStyle parent) {
    if (style.keywordOf(Prop.verticalAlign) != Kw.middle) return 0;
    final box = freshBoxes.box(style);
    return units.half(box.ascent - box.descent) -
        units.round(xHeight(parent) / 2);
  }

  /// How far below the baseline of [parent] text in [style] stands in
  /// vertical lines whose glyphs are not all turned with the line: every
  /// inline box has its middle, halfway between its ascent and descent, on
  /// the central baseline of its parent, as Chrome aligns text of mixed
  /// sizes and fonts there. Boxes centred with `vertical-align: middle`
  /// keep to their own alignment.
  double centralShift(ComputedStyle style, ComputedStyle parent) {
    if (!UprightText.inStyle(style)) return 0;
    if (style.keywordOf(Prop.verticalAlign) == Kw.middle) return 0;
    return freshBoxes.centralLift(style) - freshBoxes.centralLift(parent);
  }

  /// How far below its baseline the box of [style] inside one of [parent]
  /// stands: where `vertical-align: middle` or the central baseline puts
  /// it.
  double dropOf(ComputedStyle style, ComputedStyle parent) =>
      middleShift(style, parent) + centralShift(style, parent);

  /// The advance of `0` in the font of [style], in pixels: what `1ch` is.
  /// [style] is read, never kept, so a style still being built may be
  /// asked.
  double zeroAdvance(ComputedStyle style) {
    _dropStaleStyles();
    final size = style.fontSize;
    if (size <= 0) return 0;
    final key = (
      style.fontFamilyAtom,
      style.fontWeight,
      style.isItalic,
      size,
      style.rawAtom(Prop.webkitLocale),
    );
    if (_zeros[key] case final known?) return known;
    if (_zeros.length > 256) _zeros.clear();
    // The first font alone has the `0` Chrome measures; the families after
    // it are left unloaded until text needs them.
    final font = fonts.primary(_familyList(style), lang: langOf(style));
    final zero =
        (ui.ParagraphBuilder(
                ui.ParagraphStyle(textDirection: ui.TextDirection.ltr),
              )
              ..pushStyle(
                ui.TextStyle(
                  fontSize: NativeNumber.finite(size),
                  fontWeight: weight(style.fontWeight),
                  fontVariations: _variationsOf(
                    style,
                    size,
                    webFont: font.isWebFont,
                  ),
                  fontStyle: switch (style.isItalic) {
                    true => ui.FontStyle.italic,
                    false => ui.FontStyle.normal,
                  },
                  fontFamily: font.metricsFamily,
                  locale: fonts.localeFor(langOf(style)),
                ),
              )
              ..addText('0'))
            .build()
          ..layout(const ui.ParagraphConstraints(width: double.infinity));
    // The engine's single-precision advance may lie a hair off the font's.
    final advance = (zero.maxIntrinsicWidth * 4096).roundToDouble() / 4096;
    zero.dispose();
    return _zeros[key] = advance;
  }

  /// The average and the widest character of the font of [style], in
  /// pixels, as a browser reads them to size a text control. A family it
  /// does not trust gives the width of `0` for the average and no widest.
  CharWidths controlChars(ComputedStyle style) {
    _dropStaleStyles();
    return _chars[style] ??= _controlChars(style);
  }

  CharWidths _controlChars(ComputedStyle style) {
    final list = _familyList(style) ?? '';
    final first = list
        .split(',')
        .first
        .trim()
        .replaceAll('"', '')
        .replaceAll("'", '');
    final size = style.fontSize;
    if (FontCharWidths.untrusted.contains(first)) {
      final zero =
          (ui.ParagraphBuilder(
                  ui.ParagraphStyle(textDirection: ui.TextDirection.ltr),
                )
                ..pushStyle(textStyle(style))
                ..addText('0'))
              .build()
            ..layout(const ui.ParagraphConstraints(width: double.infinity));
      // The engine's single-precision advance may lie a hair off a whole
      // number of pixels where the font's is exact.
      final width = (zero.longestLine * 4096).roundToDouble() / 4096;
      zero.dispose();
      return (average: width, widest: 0);
    }
    final widths = switch (fonts.resolve(list, lang: langOf(style)).family) {
      final family? => fonts.charWidthsOf(family),
      null => FontCharWidths.fallback,
    };
    return (average: widths.average * size, widest: widths.widest * size);
  }

  /// The x-height of the font of [style], in pixels.
  double xHeight(ComputedStyle style) {
    final family = fontOf(style).family;
    final ems = switch (family) {
      null => FontXHeight.fallback,
      final name => fonts.xHeightOf(name),
    };
    return ems * style.fontSize;
  }

  /// The pixels of the screen the text is laid out and drawn for: Chrome
  /// rounds fonts, keeps lengths and works out text decorations in them.
  final DeviceUnits units;

  /// How many pixels of the screen stand for one CSS pixel. The styles and
  /// measures kept depend on it, so they are let go when it changes; a
  /// builder documents share is shared by documents at one scale.
  double get deviceScale => units.scale;
  set deviceScale(double value) {
    if (value <= 0 || value == units.scale) return;
    units.scale = value;
    _fontVersion = _remeasure;
    boxes.clear();
  }

  /// A font version no resolver has, so what was kept is dropped.
  static const int _remeasure = -1;

  /// The underline thickness the font of [style] gives, in ems, or `null`
  /// when it gives none.
  double? underlineThicknessOf(ComputedStyle style) =>
      switch (fontOf(style).family) {
        final family? => fonts.underlineOf(family),
        null => null,
      };

  ui.ParagraphStyle paragraphStyle(
    ComputedStyle style, {
    bool ellipsis = false,
    int maxLines = 1,
    bool strut = true,
    bool forceStrut = false,
    bool justify = true,
  }) => ui.ParagraphStyle(
    textAlign: switch (textAlign(style.textAlign)) {
      ui.TextAlign.justify when !justify => ui.TextAlign.start,
      final align => align,
    },
    textDirection: switch (style.keywordOf(Prop.direction)) {
      Kw.rtl => ui.TextDirection.rtl,
      _ => ui.TextDirection.ltr,
    },
    fontSize: switch (strut) {
      true => NativeNumber.finite(style.fontSize),
      false => 0.01,
    },
    strutStyle: switch (strut) {
      true => this.strut(style, force: forceStrut),
      false => null,
    },
    maxLines: switch (ellipsis) {
      true => maxLines,
      false => null,
    },
    ellipsis: switch (ellipsis) {
      true => '\u2026',
      false => null,
    },
  );

  /// The comma-separated families of [style], or `null` for none.
  String? familyList(ComputedStyle style) => _familyList(style);

  /// The font list of [style] resolved for its language.
  ResolvedFont fontOf(ComputedStyle style) =>
      fonts.resolve(_familyList(style), lang: langOf(style));

  /// The language of [style]'s text when it is not the document's, as its
  /// `lang` attribute or an ancestor's gives it, lower-case: generic
  /// families, fallback and shaping follow it. `null` for the document's.
  String? langOf(ComputedStyle style) {
    final atom = style.rawAtom(Prop.webkitLocale);
    if (atom < 0) return null;
    if (_langs[atom] case final known?) return known.$1;
    final raw = atoms.resolve(atom).trim();
    final unquoted = switch (raw.length >= 2 &&
        (raw.startsWith('"') || raw.startsWith("'"))) {
      true => raw.substring(1, raw.length - 1),
      false => raw,
    };
    final tag = unquoted.toLowerCase().replaceAll('_', '-');
    final lang = switch (tag.isEmpty ||
        tag == 'auto' ||
        tag == fonts.documentLang) {
      true => null,
      false => tag,
    };
    _langs[atom] = (lang,);
    return lang;
  }

  final Map<int, (String?,)> _langs = {};

  String? _familyList(ComputedStyle style) {
    final atom = style.fontFamilyAtom;
    if (atom < 0) return null;
    final list = atoms.resolve(atom);
    if (!fonts.hasFacesGivenUp) return list;
    return fonts.withoutGivenUp(list, style.fontWeight, style.isItalic);
  }

  double? _heightMultiplier(ComputedStyle style, String? family) {
    final fontSize = style.fontSize;
    if (fontSize <= 0) return null;
    return switch (style.kindOf(Prop.lineHeight)) {
      ValueKind.number => style.numberOf(Prop.lineHeight),
      ValueKind.length => style.pxOf(Prop.lineHeight) / fontSize,
      _ => _browserMultiplier(style, family),
    };
  }

  /// For `line-height: normal`, the multiplier of the font size that gives
  /// a browser's line height, or `null` when the text engine's own is the
  /// same: the engine rounds ascent, descent and gap as one sum, browsers
  /// each on its own.
  double? _browserMultiplier(ComputedStyle style, String? family) {
    final fontSize = style.fontSize;
    if (fontSize < 1) return null;
    final ems = _spacing.emsOf(family);
    final engine = ((ems.ascent + ems.descent + ems.gap) * fontSize + 0.5)
        .floorToDouble();
    final browser = boxes.lineHeight(style);
    if (engine == browser || browser <= 0) return null;
    return browser / fontSize;
  }

  static final Map<int, List<ui.FontVariation>> _axes = {};
  final Map<(int, int), List<ui.FontVariation>> _setAxes = {};
  static final RegExp _settingsAxis = RegExp(
    r'''^(["'])(.{4})\1\s+(\S+)$''',
  );

  /// The axes [style] draws with: weight, and optical size from the font
  /// size unless `font-optical-sizing` is `none`, as Chrome sets them, and
  /// over them what `font-variation-settings` names, which Chrome applies
  /// to a [webFont] alone.
  List<ui.FontVariation> _variationsOf(
    ComputedStyle style,
    double fontSize, {
    required bool webFont,
  }) {
    final optical = style.keywordOf(Prop.fontOpticalSizing) != Kw.none;
    final defaults = _variations(style.fontWeight, fontSize, optical: optical);
    final settings = style.rawAtom(Prop.fontVariationSettings);
    if (settings < 0 || !webFont) return defaults;
    final key = (settings, _axisKey(style.fontWeight, fontSize, optical));
    if (_setAxes.length > 256) _setAxes.clear();
    return _setAxes[key] ??= _withSettings(defaults, atoms.resolve(settings));
  }

  static List<ui.FontVariation> _withSettings(
    List<ui.FontVariation> defaults,
    String settings,
  ) {
    final axes = {for (final axis in defaults) axis.axis: axis.value};
    for (final part in settings.split(',')) {
      final match = _settingsAxis.firstMatch(part.trim());
      final tag = match?.group(2);
      final value = double.tryParse(match?.group(3) ?? '');
      if (tag == null || value == null) continue;
      axes[tag] = value;
    }
    return [
      for (final MapEntry(key: tag, value: value) in axes.entries)
        ui.FontVariation(tag, value),
    ];
  }

  static int _axisKey(double weight, double fontSize, bool optical) =>
      (weight.round().clamp(1, 1000) * 10000 + (fontSize * 4).round()) * 2 +
      switch (optical) {
        true => 1,
        false => 0,
      };

  /// The `wght` and, when [optical], `opsz` axes for variable fonts, as a
  /// browser sets them (optical size follows the font size); fixed fonts
  /// ignore them.
  static List<ui.FontVariation> _variations(
    double weight,
    double fontSize, {
    required bool optical,
  }) {
    final key = _axisKey(weight, fontSize, optical);
    return _axes.putIfAbsent(
      key,
      () => [
        ui.FontVariation('wght', weight.round().clamp(1, 1000).toDouble()),
        if (optical) ui.FontVariation('opsz', fontSize),
      ],
    );
  }

  /// The weight [font] is asked for in: that of [style]; the regular one
  /// where the web font has no bold face and `font-synthesis` lets the
  /// browser make none up, so the text engine does not; or, for text
  /// heavier than the font's heaviest face when that face is bold, that
  /// face's weight, as Chrome makes up no bold over a bold face where the
  /// text engine emboldens it for a weight 200 past it.
  ui.FontWeight _faceWeight(ComputedStyle style, ResolvedFont font) {
    final keeps = font.lacksBold && !_synthesizes(style, 'weight');
    if (keeps) return ui.FontWeight.normal;
    final heaviest = font.heaviestFace;
    if (heaviest >= 600 && style.fontWeight > heaviest) {
      return weight(heaviest);
    }
    return weight(style.fontWeight);
  }

  /// The style [font] is asked for in: italic for italic text, unless the
  /// web font has no italic face and `font-synthesis` lets the browser make
  /// none up.
  ui.FontStyle _faceStyle(ComputedStyle style, ResolvedFont font) {
    final italic =
        style.isItalic && !(font.lacksItalic && !_synthesizes(style, 'style'));
    return switch (italic) {
      true => ui.FontStyle.italic,
      false => ui.FontStyle.normal,
    };
  }

  /// Whether `font-synthesis` of [style] lets the browser make up [what],
  /// `weight` or `style`: unset, it does.
  bool _synthesizes(ComputedStyle style, String what) {
    final atom = style.rawAtom(Prop.fontSynthesis);
    if (atom < 0) return true;
    return atoms.resolve(atom).toLowerCase().split(' ').contains(what);
  }

  static ui.FontWeight weight(double value) {
    final index = (value / 100).round().clamp(1, 9) - 1;
    return ui.FontWeight.values[index];
  }

  static ui.TextAlign textAlign(int keyword) => switch (keyword) {
    Kw.right || Kw.end || Kw.webkitRight => ui.TextAlign.right,
    Kw.center || Kw.webkitCenter => ui.TextAlign.center,
    Kw.justify => ui.TextAlign.justify,
    _ => ui.TextAlign.left,
  };

  static ui.TextDecoration decoration(int flags) {
    final parts = <ui.TextDecoration>[
      if (flags & DecorationLine.underline != 0) ui.TextDecoration.underline,
      if (flags & DecorationLine.lineThrough != 0)
        ui.TextDecoration.lineThrough,
      if (flags & DecorationLine.overline != 0) ui.TextDecoration.overline,
    ];
    if (parts.isEmpty) return ui.TextDecoration.none;
    return ui.TextDecoration.combine(parts);
  }
}
