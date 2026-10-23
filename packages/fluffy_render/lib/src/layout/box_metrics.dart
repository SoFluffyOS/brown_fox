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
      paddingTop = style.lengthOf(Prop.paddingTop, basis),
      paddingRight = style.lengthOf(Prop.paddingRight, basis),
      paddingBottom = style.lengthOf(Prop.paddingBottom, basis),
      paddingLeft = style.lengthOf(Prop.paddingLeft, basis);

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
}
