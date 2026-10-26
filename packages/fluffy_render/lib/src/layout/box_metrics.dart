import 'dart:math' as math;

import 'package:fluffy_css/fluffy_css.dart';

/// Resolved margins, borders and paddings of one box. Percentages resolve
/// against the containing block's width, as CSS says for all four sides.
final class BoxMetrics {
  BoxMetrics(ComputedStyle style, double basis)
    : marginTop = style.lengthOf(Prop.marginTop, basis),
      marginRight = style.lengthOf(Prop.marginRight, basis),
      marginBottom = style.lengthOf(Prop.marginBottom, basis),
      marginLeft = style.lengthOf(Prop.marginLeft, basis),
      autoMarginLeft = style.isAuto(Prop.marginLeft),
      autoMarginRight = style.isAuto(Prop.marginRight),
      autoMarginTop = style.isAuto(Prop.marginTop),
      autoMarginBottom = style.isAuto(Prop.marginBottom),
      borderTop = style.pxOf(Prop.borderTopWidth),
      borderRight = style.pxOf(Prop.borderRightWidth),
      borderBottom = style.pxOf(Prop.borderBottomWidth),
      borderLeft = style.pxOf(Prop.borderLeftWidth),
      paddingTop = math.max(0, style.lengthOf(Prop.paddingTop, basis)),
      paddingRight = math.max(0, style.lengthOf(Prop.paddingRight, basis)),
      paddingBottom = math.max(0, style.lengthOf(Prop.paddingBottom, basis)),
      paddingLeft = math.max(0, style.lengthOf(Prop.paddingLeft, basis));

  double marginTop;
  double marginRight;
  double marginBottom;
  double marginLeft;
  final bool autoMarginLeft;
  final bool autoMarginRight;
  final bool autoMarginTop;
  final bool autoMarginBottom;
  final double borderTop;
  final double borderRight;
  final double borderBottom;
  final double borderLeft;
  final double paddingTop;
  final double paddingRight;
  final double paddingBottom;
  final double paddingLeft;

  /// Border plus padding on the left and right.
  double get extraWidth =>
      borderLeft + borderRight + paddingLeft + paddingRight;

  /// Border plus padding on the top and bottom.
  double get extraHeight =>
      borderTop + borderBottom + paddingTop + paddingBottom;

  /// Offset from the border box's left edge to the content box.
  double get contentLeft => borderLeft + paddingLeft;

  /// Offset from the border box's top edge to the content box.
  double get contentTop => borderTop + paddingTop;

  double get marginWidth => marginLeft + marginRight;

  double get marginHeight => marginTop + marginBottom;

  bool get hasVerticalSeparation =>
      borderTop + paddingTop > 0 || borderBottom + paddingBottom > 0;

  /// [height], a border-box height a flex or grid item is stretched to,
  /// kept within the `min-height` and `max-height` of [style], percentages
  /// of [containing].
  static double clampHeight(
    ComputedStyle style,
    double height,
    double? containing,
  ) {
    final extra = BoxMetrics(style, 0).extraHeight;
    double? limit(int prop) {
      if (style.kindOf(prop) != ValueKind.length) return null;
      if (style.percentOf(prop) != 0 && containing == null) return null;
      final value = style.lengthOf(prop, containing ?? 0);
      return switch (style.sizesBorderBox) {
        true => value,
        false => value + extra,
      };
    }

    var clamped = height;
    if (limit(Prop.maxHeight) case final maximum?) {
      clamped = math.min(clamped, maximum);
    }
    if (limit(Prop.minHeight) case final minimum?) {
      clamped = math.max(clamped, minimum);
    }
    return clamped;
  }
}
