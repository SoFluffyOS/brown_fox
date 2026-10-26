import 'dart:math' as math;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/replaced.dart';
import 'package:fluffy_render/src/text/inline_metrics.dart';

/// The kinds of control that show a line of text centred in their box.
enum ControlKind { select, field, button }

/// Form controls sized as Chrome sizes them with their native look: text in
/// them measured by the font's rounded ascent and descent, as lines are.
final class ControlMetrics {
  ControlMetrics(this._metrics);

  final InlineMetrics Function() _metrics;

  /// What a drop-down select adds to its widest option across: 4px before
  /// the text and 16 after it for the arrow.
  static const double selectArrowRoom = 20;

  /// The room before the text of a drop-down select.
  static const double selectTextStart = 4;

  /// What it adds to its text's content area, a pixel above and below.
  static const double _selectTextInset = 2;

  /// The content box of a drop-down select whose widest option is
  /// [widestOption] across: that width rounded up to a whole pixel, and the
  /// content area of its font, whatever its line height.
  ReplacedBox select(double widestOption, ComputedStyle style) {
    final font = _metrics().font(style);
    return (
      width: widestOption.ceilToDouble() + selectArrowRoom,
      height: font.ascent + font.descent + _selectTextInset,
      ratio: false,
    );
  }

  /// The content box of a select shown as a list box of [rows] rows whose
  /// widest option is [widestOption] across: each row its font's content
  /// area and a pixel above and below, and 2px beside the text.
  ReplacedBox listBox(double widestOption, int rows, ComputedStyle style) {
    final font = _metrics().font(style);
    return (
      width: widestOption + _listBoxTextInset,
      height: rows * (font.ascent + font.descent + _selectTextInset),
      ratio: false,
    );
  }

  static const double _listBoxTextInset = 4;

  /// The content height of a one-line text field: its line height, and no
  /// less than the font's own.
  double fieldHeight(ComputedStyle style) {
    final metrics = _metrics();
    return math.max(metrics.lineHeight(style), _normal(metrics.font(style)));
  }

  /// The content height of an input button: the font's own line height
  /// with its native look, which ignores `line-height`, else its line
  /// height.
  double buttonHeight(ComputedStyle style) {
    final metrics = _metrics();
    return switch (isNativeButton(style)) {
      true => _normal(metrics.font(style)),
      false => metrics.lineHeight(style),
    };
  }

  /// Whether an input button keeps its native look: the border the
  /// user-agent sheet gives it, which a page restyling it replaces.
  static bool isNativeButton(ComputedStyle style) =>
      style.keywordOf(Prop.borderTopStyle) == Kw.outset &&
      style.pxOf(Prop.borderTopWidth) == 2;

  /// The line the text of a control of [kind] stands on: its height and
  /// its baseline below its top. A select's text is its font's content
  /// area; a button with its native look stands on the font's own line
  /// height.
  ({double height, double baseline}) textLine(
    ControlKind kind,
    ComputedStyle style,
  ) {
    final metrics = _metrics();
    final font = metrics.font(style);
    final native = kind == ControlKind.button && isNativeButton(style);
    if (kind == ControlKind.select) {
      return (height: font.ascent + font.descent, baseline: font.ascent);
    }
    if (native) {
      return (
        height: _normal(font),
        baseline: font.ascent + InlineMetrics.splitAbove(font.lineGap),
      );
    }
    final box = metrics.box(style);
    return (height: metrics.lineHeight(style), baseline: box.ascent);
  }

  static double _normal(RoundedFont font) =>
      font.ascent + font.descent + font.lineGap;
}
