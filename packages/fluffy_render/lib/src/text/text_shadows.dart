import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';

/// One `text-shadow` of an element, in pixels.
typedef TextShadow = ({double dx, double dy, double blur, int color});

/// One drawing of shadows: every text whose shadow at [index] has this
/// offset and blur radius is drawn in that shadow's color, moved and
/// blurred together.
typedef TextShadowPass = ({int index, double dx, double dy, double blur});

/// A `text-shadow` entry, its lengths still in their units and its color
/// `null` for `currentcolor`.
typedef _Raw = ({CssValue dx, CssValue dy, CssValue blur, int? color});

/// Reads `text-shadow` and works out the passes that draw it as Chrome
/// does: text and its decorations in the shadow's color whatever the text's
/// own color, moved by the offset and blurred with a standard deviation of
/// half the blur radius, the first shadow on top.
final class TextShadows {
  TextShadows(this.atoms);

  final AtomTable atoms;
  final Map<int, List<_Raw>> _parsed = {};

  /// Most passes a paragraph draws; shadows past them are left out.
  static const int maxPasses = 16;

  /// The pass that draws all text opaque, whatever its color, as the mask a
  /// box that clips its background to its text cuts it out with.
  static const TextShadowPass maskPass = (index: -1, dx: 0, dy: 0, blur: 0);

  /// The shadows of [style], first on top.
  List<TextShadow> of(ComputedStyle style) {
    final atom = style.rawAtom(Prop.textShadow);
    if (atom < 0) return const [];
    final raw = _parsed[atom] ??= _parse(atoms.resolve(atom));
    if (raw.isEmpty) return const [];
    double px(CssValue value) => switch (value.isRelative) {
      true => value.resolvePx(
        fontSize: style.fontSize,
        rootFontSize: 16,
        viewportWidth: 0,
        viewportHeight: 0,
      ),
      false => value.px,
    };
    return [
      for (final shadow in raw)
        (
          dx: px(shadow.dx),
          dy: px(shadow.dy),
          blur: math.max(0.0, px(shadow.blur)),
          color: shadow.color ?? style.color,
        ),
    ];
  }

  /// The passes that draw the shadows of [styles], in the order they are
  /// drawn: the last shadows first.
  List<TextShadowPass> passes(Iterable<ComputedStyle> styles) {
    final found = <TextShadowPass>{};
    for (final style in styles) {
      final shadows = of(style);
      for (var index = 0; index < shadows.length; index++) {
        final shadow = shadows[index];
        if (shadow.color >> 24 == 0) continue;
        found.add((
          index: index,
          dx: shadow.dx,
          dy: shadow.dy,
          blur: shadow.blur,
        ));
      }
    }
    final ordered = found.toList()..sort((a, b) => b.index.compareTo(a.index));
    return switch (ordered.length > maxPasses) {
      true => ordered.sublist(ordered.length - maxPasses),
      false => ordered,
    };
  }

  /// The color text in [style] takes in [pass]: its shadow's color when its
  /// shadow at the pass's index has the pass's offset and blur, else none.
  int colorIn(ComputedStyle style, TextShadowPass pass) {
    if (pass.index < 0) return 0xFF000000;
    final shadows = of(style);
    if (pass.index >= shadows.length) return 0;
    final shadow = shadows[pass.index];
    final matches =
        shadow.dx == pass.dx &&
        shadow.dy == pass.dy &&
        shadow.blur == pass.blur;
    return switch (matches) {
      true => shadow.color,
      false => 0,
    };
  }

  /// [style]'s shadows for a text engine that draws them itself, as on a
  /// form field's text: their blur gives Chrome's standard deviation of half
  /// the radius, as near as the text engine's conversion allows.
  List<ui.Shadow>? native(ComputedStyle style) {
    final shadows = of(style);
    if (shadows.isEmpty) return null;
    return [
      for (final shadow in shadows)
        ui.Shadow(
          color: ui.Color(shadow.color),
          offset: ui.Offset(shadow.dx, shadow.dy),
          blurRadius: _nativeRadius(shadow.blur),
        ),
    ];
  }

  /// The radius the text engine turns into a standard deviation of
  /// `radius / 2`: it takes `0.57735 * r + 0.5`.
  static double _nativeRadius(double radius) {
    if (radius <= 0) return 0;
    return math.max(radius / 2 - 0.5, 0) / 0.57735 + 1e-6;
  }

  static List<_Raw> _parse(String text) {
    final value = text.trim();
    if (value.isEmpty || value.toLowerCase() == 'none') return const [];
    final result = <_Raw>[];
    for (final part in _commas(value)) {
      final lengths = <CssValue>[];
      int? color;
      for (final word in ValueParser.tokens(part)) {
        final lower = word.trim().toLowerCase();
        if (ValueParser.length(lower) case final length?) {
          lengths.add(length);
          continue;
        }
        if (lower == 'currentcolor') continue;
        if (CssColor.parse(lower) case final parsed?) color = parsed;
      }
      if (lengths.length < 2 || lengths.length > 3) continue;
      result.add((
        dx: lengths[0],
        dy: lengths[1],
        blur: switch (lengths.length > 2) {
          true => lengths[2],
          false => const CssValue.px(0),
        },
        color: color,
      ));
    }
    return result;
  }

  static List<String> _commas(String text) {
    final parts = <String>[];
    var depth = 0;
    var start = 0;
    for (var index = 0; index < text.length; index++) {
      switch (text[index]) {
        case '(':
          depth++;
        case ')':
          depth--;
        case ',' when depth == 0:
          parts.add(text.substring(start, index));
          start = index + 1;
      }
    }
    parts.add(text.substring(start));
    return parts;
  }
}
