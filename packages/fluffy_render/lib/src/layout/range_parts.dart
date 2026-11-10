import 'dart:math' as math;
import 'dart:ui' as ui;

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
      math.max(0.0, _thumbHeight(input, thumb, units)),
    );
    return switch (listed) {
      true => math.max(listedHeight, height),
      false => math.max(0, height),
    };
  }

  /// Where the track and the thumb of the range input styled [input] stand
  /// when its content box is [content] and its value [fraction] of the way
  /// from its minimum to its maximum, as Chrome lays them out: the border
  /// box of the track across the content box less its margins, centred
  /// down it; that of the thumb in the track's content box, [fraction] of
  /// the room its width leaves from the left, its top margin below the
  /// top. No thumb while the theme draws it; nothing without a track.
  static ({ui.Rect track, ui.Rect? thumb})? boxes(
    ComputedStyle input,
    ComputedStyle track,
    ComputedStyle thumb,
    DeviceUnits units,
    ui.Rect content,
    double fraction,
  ) {
    if (track.isDisplayNone) return null;
    final trackBox = BoxMetrics(track, content.width, units);
    final trackHeight = _borderBoxHeight(
      track,
      trackBox,
      math.max(0, _thumbHeight(input, thumb, units)),
    );
    final trackOuter = trackBox.marginTop + trackHeight + trackBox.marginBottom;
    final trackRect = ui.Rect.fromLTWH(
      content.left + trackBox.marginLeft,
      content.top + (content.height - trackOuter) / 2 + trackBox.marginTop,
      math.max(
        0.0,
        content.width - trackBox.marginLeft - trackBox.marginRight,
      ),
      trackHeight,
    );
    if (thumb.isDisplayNone || _themed(input, thumb)) {
      return (track: trackRect, thumb: null);
    }
    final innerLeft =
        trackRect.left + trackBox.borderLeft + trackBox.paddingLeft;
    final innerWidth = math.max(
      0.0,
      trackRect.width -
          trackBox.borderLeft -
          trackBox.paddingLeft -
          trackBox.paddingRight -
          trackBox.borderRight,
    );
    final thumbBox = BoxMetrics(thumb, innerWidth, units);
    final across = thumbBox.marginLeft + thumbBox.marginRight;
    final thumbWidth = _borderBoxWidth(thumb, thumbBox, innerWidth - across);
    final room = math.max(0.0, innerWidth - across - thumbWidth);
    final thumbRect = ui.Rect.fromLTWH(
      innerLeft + thumbBox.marginLeft + room * fraction,
      trackRect.top +
          trackBox.borderTop +
          trackBox.paddingTop +
          thumbBox.marginTop,
      thumbWidth,
      _borderBoxHeight(thumb, thumbBox, 0),
    );
    return (track: trackRect, thumb: thumbRect);
  }

  /// Whether the theme draws the thumb styled [thumb] of the input styled
  /// [input]: while either keeps its native look.
  static bool _themed(ComputedStyle input, ComputedStyle thumb) =>
      input.keywordOf(Prop.appearance) != Kw.none ||
      thumb.keywordOf(Prop.appearance) != Kw.none;

  /// The margin box height of the thumb styled [thumb] in the input styled
  /// [input].
  static double _thumbHeight(
    ComputedStyle input,
    ComputedStyle thumb,
    DeviceUnits units,
  ) {
    if (thumb.isDisplayNone) return 0;
    final box = BoxMetrics(thumb, 0, units);
    final height = switch (_themed(input, thumb)) {
      true => themedThumb,
      false => _borderBoxHeight(thumb, box, 0),
    };
    return box.marginTop + height + box.marginBottom;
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
    return box.marginTop +
        _borderBoxHeight(style, box, held) +
        box.marginBottom;
  }

  /// The border box height of the block styled [style], its sides [box],
  /// whose content is [held] tall when its height is `auto`.
  static double _borderBoxHeight(
    ComputedStyle style,
    BoxMetrics box,
    double held,
  ) {
    final extra =
        box.borderTop + box.paddingTop + box.paddingBottom + box.borderBottom;
    var content = _fixed(style, Prop.height, extra) ?? held;
    if (_fixed(style, Prop.maxHeight, extra) case final most?) {
      content = math.min(content, most);
    }
    if (_fixed(style, Prop.minHeight, extra) case final least?) {
      content = math.max(content, least);
    }
    return content + extra;
  }

  /// The border box width of the block styled [style], its sides [box],
  /// which fills [room] when its width is `auto`.
  static double _borderBoxWidth(
    ComputedStyle style,
    BoxMetrics box,
    double room,
  ) {
    final extra =
        box.borderLeft + box.paddingLeft + box.paddingRight + box.borderRight;
    var content =
        _fixed(style, Prop.width, extra) ?? math.max(0.0, room - extra);
    if (_fixed(style, Prop.maxWidth, extra) case final most?) {
      content = math.min(content, most);
    }
    if (_fixed(style, Prop.minWidth, extra) case final least?) {
      content = math.max(content, least);
    }
    return content + extra;
  }

  /// The content size [prop] of [style] gives as a length that needs no
  /// containing block, [extra] the padding and border across it, or
  /// `null`.
  static double? _fixed(ComputedStyle style, int prop, double extra) {
    final length =
        style.kindOf(prop) == ValueKind.length && style.percentOf(prop) == 0;
    if (!length) return null;
    return switch (style.sizesBorderBox) {
      true => math.max(0, style.pxOf(prop) - extra),
      false => style.pxOf(prop),
    };
  }
}
