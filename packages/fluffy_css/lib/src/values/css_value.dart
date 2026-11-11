import 'package:fluffy_css/src/values/math_expr.dart';

/// What a [CssValue] holds.
abstract final class ValueKind {
  static const int unset = 0;
  static const int keyword = 1;
  static const int number = 2;
  static const int length = 3;
  static const int color = 4;
  static const int auto = 5;
  static const int none = 6;
  static const int currentColor = 7;
  static const int normal = 8;
  static const int atom = 9;
  static const int flags = 10;
  static const int inherit = 11;
  static const int initial = 12;
  static const int unsetKeyword = 13;

  /// A color that depends on the element's used `color-scheme`: the light
  /// ARGB in `number`, the dark one in `px`. System colors and `light-dark()`.
  static const int schemeColor = 14;

  /// `revert` and `revert-layer`: resolved by the cascade, which swaps them
  /// for the value the rolled-back cascade gives, before any lane reads them.
  static const int revert = 15;
  static const int revertLayer = 16;

  /// `color-mix()` with `currentcolor`: the other color's ARGB in `number`
  /// and the share of `currentcolor`, 0 to 1, in `px`; the cascade mixes
  /// it once the element's color is known.
  static const int currentMix = 17;
}

/// A parsed, unresolved declaration value. Lengths are linear: they hold a
/// coefficient per unit and resolve to `percent` of a basis plus pixels once
/// the element's font size and the viewport are known. Built once per
/// declaration when a stylesheet loads, never per node.
final class CssValue {
  const CssValue(
    this.kind, {
    this.number = 0,
    this.percent = 0,
    this.px = 0,
    this.em = 0,
    this.rem = 0,
    this.vw = 0,
    this.vh = 0,
    this.cqw = 0,
    this.cqh = 0,
    this.ch = 0,
    this.ex = 0,
    this.math,
  });

  const CssValue.keyword(int id) : this(ValueKind.keyword, number: id * 1.0);

  const CssValue.number(double value) : this(ValueKind.number, number: value);

  const CssValue.px(double value) : this(ValueKind.length, px: value);

  const CssValue.percent(double value) : this(ValueKind.length, percent: value);

  const CssValue.color(int argb) : this(ValueKind.color, number: argb * 1.0);

  const CssValue.flags(int bits) : this(ValueKind.flags, number: bits * 1.0);

  const CssValue.schemeColor(int light, int dark)
    : this(ValueKind.schemeColor, number: light * 1.0, px: dark * 1.0);

  static const CssValue auto = CssValue(ValueKind.auto);
  static const CssValue none = CssValue(ValueKind.none);
  static const CssValue normal = CssValue(ValueKind.normal);
  static const CssValue currentColor = CssValue(ValueKind.currentColor);
  static const CssValue inherit = CssValue(ValueKind.inherit);
  static const CssValue initial = CssValue(ValueKind.initial);
  static const CssValue unsetKeyword = CssValue(ValueKind.unsetKeyword);
  static const CssValue revert = CssValue(ValueKind.revert);
  static const CssValue revertLayer = CssValue(ValueKind.revertLayer);

  final int kind;

  /// The expression of a length that is not plain linear, such as `min()`.
  final MathExpr? math;

  /// Keyword id, number, ARGB color, atom id or flag bits, by [kind].
  final double number;

  final double percent;
  final double px;
  final double em;
  final double rem;
  final double vw;
  final double vh;

  /// Percent of the nearest container's inline and block size: `cqi`/`cqw`
  /// and `cqb`/`cqh`.
  final double cqw;
  final double cqh;

  /// How many advances of `0` in the element's font: `ch`.
  final double ch;

  /// How many x-heights of the element's font: `ex`. Inside a math
  /// expression it is [defaultExEms] of the font size instead.
  final double ex;

  /// Whether the value needs the width of `0` in the element's font.
  bool get usesCh => ch != 0 || (math?.usesCh ?? false);

  /// Whether the value needs the x-height of the element's font.
  bool get usesEx => ex != 0;

  /// Whether the value needs the line height of the element or the root.
  bool get usesLh => math?.usesLh ?? false;

  /// Whether the value needs the size of the element's container.
  bool get usesContainerUnits =>
      cqw != 0 || cqh != 0 || (math?.usesContainerUnits ?? false);

  /// Whether the value depends on the element, viewport or its parent.
  bool get isRelative =>
      em != 0 ||
      rem != 0 ||
      vw != 0 ||
      vh != 0 ||
      cqw != 0 ||
      cqh != 0 ||
      ch != 0 ||
      ex != 0 ||
      math != null;

  /// The pixel part once font sizes and the viewport are known; [chWidth]
  /// is the advance of `0` in the element's font, in pixels, and
  /// [exHeight] its x-height.
  double resolvePx({
    required double fontSize,
    required double rootFontSize,
    required double viewportWidth,
    required double viewportHeight,
    double containerWidth = 0,
    double containerHeight = 0,
    double? chWidth,
    double? exHeight,
  }) =>
      px +
      em * fontSize +
      rem * rootFontSize +
      vw * viewportWidth / 100 +
      vh * viewportHeight / 100 +
      cqw * containerWidth / 100 +
      cqh * containerHeight / 100 +
      ch * (chWidth ?? defaultChEms * fontSize) +
      ex * (exHeight ?? defaultExEms * fontSize);

  @override
  String toString() =>
      'CssValue($kind, n: $number, %: $percent, px: $px, em: $em, rem: $rem)';
}
