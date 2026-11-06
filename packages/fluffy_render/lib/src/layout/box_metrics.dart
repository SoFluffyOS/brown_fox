import 'dart:math' as math;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/scrollbar_gutter.dart';
import 'package:fluffy_render/src/text/device_units.dart';

/// Resolved margins, borders and paddings of one box. Percentages resolve
/// against the containing block's width, as CSS says for all four sides.
/// Margins and paddings are cut to sixty-fourths of a pixel toward zero, as
/// Chrome keeps lengths in layout.
final class BoxMetrics {
  BoxMetrics(ComputedStyle style, double basis, DeviceUnits units)
    : marginTop = units.truncate(style.lengthOf(Prop.marginTop, basis)),
      marginRight = units.truncate(style.lengthOf(Prop.marginRight, basis)),
      marginBottom = units.truncate(style.lengthOf(Prop.marginBottom, basis)),
      marginLeft = units.truncate(style.lengthOf(Prop.marginLeft, basis)),
      autoMarginLeft = style.isAuto(Prop.marginLeft),
      autoMarginRight = style.isAuto(Prop.marginRight),
      autoMarginTop = style.isAuto(Prop.marginTop),
      autoMarginBottom = style.isAuto(Prop.marginBottom),
      borderTop = style.pxOf(Prop.borderTopWidth),
      borderRight = style.pxOf(Prop.borderRightWidth),
      borderBottom = style.pxOf(Prop.borderBottomWidth),
      borderLeft = style.pxOf(Prop.borderLeftWidth),
      paddingTop = _padding(style, Prop.paddingTop, basis, units),
      gutterRight = ScrollbarGutter.end(style),
      gutterLeft = ScrollbarGutter.start(style),
      paddingRight =
          _padding(style, Prop.paddingRight, basis, units) +
          ScrollbarGutter.end(style),
      paddingBottom = _padding(style, Prop.paddingBottom, basis, units),
      paddingLeft =
          _padding(style, Prop.paddingLeft, basis, units) +
          ScrollbarGutter.start(style);

  /// No margin, border or padding: the box of a table row laid out as the
  /// anonymous cell around what it holds, which takes none of them.
  BoxMetrics.none()
    : marginTop = 0,
      marginRight = 0,
      marginBottom = 0,
      marginLeft = 0,
      autoMarginLeft = false,
      autoMarginRight = false,
      autoMarginTop = false,
      autoMarginBottom = false,
      borderTop = 0,
      borderRight = 0,
      borderBottom = 0,
      borderLeft = 0,
      paddingTop = 0,
      gutterRight = 0,
      gutterLeft = 0,
      paddingRight = 0,
      paddingBottom = 0,
      paddingLeft = 0;

  /// The padding on one side; a table whose borders collapse has none.
  static double _padding(
    ComputedStyle style,
    int prop,
    double basis,
    DeviceUnits units,
  ) {
    final collapsedTable =
        (style.display == Kw.table || style.display == Kw.inlineTable) &&
        style.keywordOf(Prop.borderCollapse) == Kw.collapse;
    if (collapsedTable) return 0;
    return math.max(0, units.truncate(style.lengthOf(prop, basis)));
  }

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

  /// The room kept for a scrollbar inside the border, counted in the
  /// padding on its side: a `width` given for the content box holds it.
  final double gutterRight;
  final double gutterLeft;

  /// The scrollbar gutters on both sides.
  double get gutter => gutterLeft + gutterRight;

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
  /// The border-box [width] of a box of [style] kept within its min-width
  /// and max-width lengths, percentages of [containing]: what a stretched
  /// grid or flex item is given.
  static double clampWidth(
    ComputedStyle style,
    double width,
    double containing,
    DeviceUnits units,
  ) {
    final extra = BoxMetrics(style, 0, units).extraWidth;
    double? limit(int prop) {
      if (style.kindOf(prop) != ValueKind.length) return null;
      final value = style.lengthOf(prop, containing);
      return switch (style.sizesBorderBox) {
        true => value,
        false => value + extra,
      };
    }

    var clamped = width;
    if (limit(Prop.maxWidth) case final maximum?) {
      clamped = math.min(clamped, maximum);
    }
    if (limit(Prop.minWidth) case final minimum?) {
      clamped = math.max(clamped, minimum);
    }
    return clamped;
  }

  static double clampHeight(
    ComputedStyle style,
    double height,
    double? containing,
    DeviceUnits units,
  ) {
    final extra = BoxMetrics(style, 0, units).extraHeight;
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
