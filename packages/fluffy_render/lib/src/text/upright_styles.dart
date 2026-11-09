import 'dart:collection';
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/text/text_style_builder.dart';
import 'package:fluffy_render/src/text/upright_text.dart';

/// The text styles and advances of glyphs set upright in vertical lines.
/// In the paragraph an upright glyph takes its room down the line unseen;
/// it is drawn afterwards on its own, turned upright, with the font's
/// vertical forms (see `UprightGlyphs`).
final class UprightStyles {
  UprightStyles(this._builder);

  final TextStyleBuilder _builder;

  final Map<ComputedStyle, ui.TextStyle> _room = HashMap.identity();
  final Map<ComputedStyle, ui.TextStyle> _hangulRoom = HashMap.identity();
  final Map<ComputedStyle, ui.TextStyle> _glyphs = HashMap.identity();
  final Map<String, bool> _cjkFamilies = {};

  static const List<ui.FontFeature> _vertical = [
    ui.FontFeature.enable('vert'),
  ];

  /// Forgets what was worked out, when fonts changed.
  void clear() {
    _room.clear();
    _hangulRoom.clear();
    _glyphs.clear();
    _cjkFamilies.clear();
  }

  /// The style of upright CJK text in [style] in the paragraph: unseen.
  ui.TextStyle room(ComputedStyle style) => _room[style] ??= _builder.textStyle(
    style,
    inLine: true,
    unseen: true,
    decorated: false,
  );

  /// The style of upright Hangul syllables in [style] in the paragraph:
  /// unseen, and drawn at the size that advances each an em, as down the
  /// line. A Korean font advances its syllables alike across the line, but
  /// often less than an em: Noto Sans CJK sets them 0.92em apart across and
  /// an em apart down, as Chrome stacks them. Text in the lines has no
  /// height of its own, so the size moves nothing else.
  ui.TextStyle hangulRoom(ComputedStyle style) =>
      _hangulRoom[style] ??= _builder.textStyle(
        style,
        inLine: true,
        unseen: true,
        decorated: false,
        scale: _hangulScale(style),
      );

  double _hangulScale(ComputedStyle style) {
    final across = _builder.textWidth(style, '가') - style.letterSpacing;
    if (across <= 0) return 1;
    return style.fontSize / across;
  }

  /// The style upright glyphs in [style] are drawn with: their vertical
  /// forms, with no letter spacing.
  ui.TextStyle glyphs(ComputedStyle style) =>
      _glyphs[style] ??= _builder.textStyle(
        style,
        decorated: false,
        extraSpacing: -style.letterSpacing,
        fontFeatures: _vertical,
      );

  /// The paragraph style of a column of upright glyphs in [style], one a
  /// line, each line [advance] tall.
  ui.ParagraphStyle column(ComputedStyle style, double advance) {
    final family = _builder.fontOf(style).family;
    final size = style.fontSize;
    return ui.ParagraphStyle(
      textAlign: ui.TextAlign.center,
      textDirection: ui.TextDirection.ltr,
      strutStyle: ui.StrutStyle(
        fontFamily: family,
        fontSize: size,
        height: switch (size > 0) {
          true => advance / size,
          false => null,
        },
        leading: 0,
        leadingDistribution: ui.TextLeadingDistribution.even,
        forceStrutHeight: true,
      ),
    );
  }

  /// How far the upright glyph of [codePoint] in [style] advances down the
  /// line: an em for a CJK glyph or in a CJK font, whose vertical metrics
  /// give every glyph a square em, else the font's rounded ascent and
  /// descent, as Chrome takes the vertical advance of a font without them.
  double advance(ComputedStyle style, int codePoint) {
    if (UprightText.fillsEm(codePoint) || _cjk(style)) return style.fontSize;
    final font = _builder.freshBoxes.font(style);
    return font.ascent + font.descent;
  }

  bool _cjk(ComputedStyle style) {
    final family = _builder.fontOf(style).family ?? '';
    return _cjkFamilies[family] ??= _namesCjk(family.toLowerCase());
  }

  static bool _namesCjk(String family) {
    const marks = [
      'cjk',
      'gothic',
      'mincho',
      'ming',
      'song',
      'hei',
      'kai',
      'meiryo',
      'hiragino',
      'batang',
      'gulim',
      'dotum',
      'malgun',
    ];
    for (final mark in marks) {
      if (family.contains(mark)) return true;
    }
    return false;
  }
}
