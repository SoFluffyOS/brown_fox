import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/text/font_resolver.dart';

/// Turns computed styles into the `dart:ui` text styles paragraphs need.
final class TextStyleBuilder {
  const TextStyleBuilder(this.atoms, this.fonts);

  final AtomTable atoms;
  final FontResolver fonts;

  ui.TextStyle textStyle(ComputedStyle style, {int? colorOverride}) {
    final font = fonts.resolve(_familyList(style));
    final lineHeight = _heightMultiplier(style);
    return ui.TextStyle(
      color: ui.Color(colorOverride ?? style.color),
      fontSize: style.fontSize,
      fontWeight: weight(style.fontWeight),
      fontStyle: switch (style.isItalic) {
        true => ui.FontStyle.italic,
        false => ui.FontStyle.normal,
      },
      fontFamily: font.family,
      fontFamilyFallback: font.fallbacks,
      letterSpacing: switch (style.letterSpacing == 0) {
        true => null,
        false => style.letterSpacing,
      },
      height: lineHeight,
      leadingDistribution: ui.TextLeadingDistribution.even,
      textBaseline: ui.TextBaseline.alphabetic,
      decoration: decoration(style.decorationLine),
      decorationColor: ui.Color(style.color),
    );
  }

  ui.StrutStyle strut(ComputedStyle style) {
    final font = fonts.resolve(_familyList(style));
    return ui.StrutStyle(
      fontFamily: font.family,
      fontFamilyFallback: switch (font.fallbacks.isEmpty) {
        true => null,
        false => font.fallbacks,
      },
      fontSize: style.fontSize,
      height: _heightMultiplier(style),
      leading: 0,
      leadingDistribution: ui.TextLeadingDistribution.even,
      forceStrutHeight: false,
    );
  }

  ui.ParagraphStyle paragraphStyle(
    ComputedStyle style, {
    bool ellipsis = false,
  }) => ui.ParagraphStyle(
    textAlign: textAlign(style.textAlign),
    textDirection: ui.TextDirection.ltr,
    fontSize: style.fontSize,
    strutStyle: strut(style),
    maxLines: switch (ellipsis) {
      true => 1,
      false => null,
    },
    ellipsis: switch (ellipsis) {
      true => '\u2026',
      false => null,
    },
  );

  String? _familyList(ComputedStyle style) {
    final atom = style.fontFamilyAtom;
    if (atom < 0) return null;
    return atoms.resolve(atom);
  }

  double? _heightMultiplier(ComputedStyle style) {
    final fontSize = style.fontSize;
    if (fontSize <= 0) return null;
    return switch (style.kindOf(Prop.lineHeight)) {
      ValueKind.number => style.numberOf(Prop.lineHeight),
      ValueKind.length => style.pxOf(Prop.lineHeight) / fontSize,
      _ => null,
    };
  }

  static ui.FontWeight weight(double value) {
    final index = (value / 100).round().clamp(1, 9) - 1;
    return ui.FontWeight.values[index];
  }

  static ui.TextAlign textAlign(int keyword) => switch (keyword) {
    Kw.right || Kw.end => ui.TextAlign.right,
    Kw.center => ui.TextAlign.center,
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
