import 'dart:math' as math;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/text/device_units.dart';

/// The height of a range input from the boxes inside it, as Chrome lays
/// them out: the thumb stands in the track, and the track in the input,
/// each a block the page styles with `::-webkit-slider-thumb` and
/// `::-webkit-slider-runnable-track`.
abstract final class RangeParts {
  /// The height the theme draws a thumb at, which it keeps while the input
  /// or the thumb keeps its native look, whatever height the page gives it.
  static const double themedThumb = 16;

  /// The least height of an input whose list of options shows tick marks
  /// under the track.
  static const double listedHeight = 22;

  /// The content height of the range input styled [input] whose track and
  /// thumb are styled [track] and [thumb], [listed] when its `list` names
  /// a datalist: the margin box of its track. A track without a height
  /// holds its thumb's margin box, so a thumb pulled up by a negative
  /// margin takes less room.
  static double height(
    ComputedStyle input,
    ComputedStyle track,
    ComputedStyle thumb,
    DeviceUnits units, {
    required bool listed,
  }) {
    final height = _marginBoxHeight(
      track,
      units,
      math.max(0, _thumbHeight(input, thumb, units)),
    );
    return switch (listed) {
      true => math.max(listedHeight, height),
      false => math.max(0, height),
    };
  }

  /// The margin box height of the thumb styled [thumb] in the input styled
  /// [input].
  static double _thumbHeight(
    ComputedStyle input,
    ComputedStyle thumb,
    DeviceUnits units,
  ) {
    if (thumb.isDisplayNone) return 0;
    final themed =
        input.keywordOf(Prop.appearance) != Kw.none ||
        thumb.keywordOf(Prop.appearance) != Kw.none;
    if (!themed) return _marginBoxHeight(thumb, units, 0);
    final box = BoxMetrics(thumb, 0, units);
    return box.marginTop + themedThumb + box.marginBottom;
  }

  /// The margin box height of the block styled [style] whose content is
  /// [held] tall when its height is `auto`.
  static double _marginBoxHeight(
    ComputedStyle style,
    DeviceUnits units,
    double held,
  ) {
    if (style.isDisplayNone) return 0;
    final box = BoxMetrics(style, 0, units);
    final extra =
        box.borderTop + box.paddingTop + box.paddingBottom + box.borderBottom;
    double? fixed(int prop) {
      final length =
          style.kindOf(prop) == ValueKind.length && style.percentOf(prop) == 0;
      if (!length) return null;
      return switch (style.sizesBorderBox) {
        true => math.max(0, style.pxOf(prop) - extra),
        false => style.pxOf(prop),
      };
    }

    var content = fixed(Prop.height) ?? held;
    if (fixed(Prop.maxHeight) case final most?) {
      content = math.min(content, most);
    }
    if (fixed(Prop.minHeight) case final least?) {
      content = math.max(content, least);
    }
    return box.marginTop + content + extra + box.marginBottom;
  }
}
