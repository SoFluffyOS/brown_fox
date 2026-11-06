import 'package:fluffy_css/fluffy_css.dart';

/// Which scroll container an anonymous `scroll()` timeline follows.
enum TimelineScroller { nearest, root, self }

/// The timeline one CSS animation follows, as `animation-timeline` names
/// it.
sealed class TimelineSpec {
  const TimelineSpec();

  /// The timeline of the item [text] of a computed `animation-timeline`.
  static TimelineSpec parse(String text) {
    final item = text.trim();
    final lower = item.toLowerCase();
    if (lower == 'none') return const NoTimeline();
    if (item.startsWith('--')) return NamedTimeline(item);
    if (lower.startsWith('scroll(')) {
      final words = _words(lower, 7);
      final scroller = switch (words) {
        _ when words.contains('root') => TimelineScroller.root,
        _ when words.contains('self') => TimelineScroller.self,
        _ => TimelineScroller.nearest,
      };
      return AnonymousScroll(scroller, _axisOf(words));
    }
    if (lower.startsWith('view(')) {
      final words = _words(lower, 5);
      final inset = [
        for (final word in words)
          if (!_axisWords.contains(word)) word,
      ];
      return AnonymousView(_axisOf(words), TimelineInset.parse(inset));
    }
    return const DocumentTimelineSpec();
  }

  static List<String> _words(String lower, int from) => lower
      .substring(from, lower.length - 1)
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .toList();

  static const Set<String> _axisWords = {'block', 'inline', 'x', 'y'};

  static TimelineAxis _axisOf(List<String> words) {
    for (final word in words) {
      if (TimelineAxis.parse(word) case final axis?) return axis;
    }
    return TimelineAxis.block;
  }
}

/// `auto`: the document's clock.
final class DocumentTimelineSpec extends TimelineSpec {
  const DocumentTimelineSpec();
}

/// `none`: the animation follows no timeline and has no effect.
final class NoTimeline extends TimelineSpec {
  const NoTimeline();
}

/// A timeline an element names with `scroll-timeline` or `view-timeline`.
final class NamedTimeline extends TimelineSpec {
  const NamedTimeline(this.name);

  final String name;
}

/// `scroll()`: the scroll progress of a scroll container.
final class AnonymousScroll extends TimelineSpec {
  const AnonymousScroll(this.scroller, this.axis);

  final TimelineScroller scroller;
  final TimelineAxis axis;
}

/// `view()`: the progress of the element itself through the view of its
/// nearest scroll container.
final class AnonymousView extends TimelineSpec {
  const AnonymousView(this.axis, this.inset);

  final TimelineAxis axis;
  final TimelineInset inset;
}

/// The axis a timeline follows.
enum TimelineAxis {
  block,
  inline,
  x,
  y;

  static TimelineAxis? parse(String word) => switch (word.trim()) {
    'block' => block,
    'inline' => inline,
    'x' => x,
    'y' => y,
    _ => null,
  };

  /// Whether the axis is the vertical one, for a page written across.
  bool get isVertical => this == block || this == y;
}

/// How far in from the edges of the view a view timeline counts the
/// subject as entering and leaving; `null` for `auto`.
final class TimelineInset {
  const TimelineInset(this.start, this.end);

  final CssValue? start;
  final CssValue? end;

  static const TimelineInset auto = TimelineInset(null, null);

  /// One inset as its words, `auto` or lengths.
  static TimelineInset parse(List<String> words) {
    CssValue? part(String word) => switch (word) {
      'auto' => null,
      _ => ValueParser.length(word),
    };
    return switch (words) {
      [] => auto,
      [final both] => TimelineInset(part(both), part(both)),
      [final start, final end, ...] => TimelineInset(part(start), part(end)),
    };
  }

  /// [value] in pixels of a view [size] long.
  static double px(CssValue? value, double size) {
    if (value == null) return 0;
    return value.px +
        value.percent * size / 100 +
        (value.em + value.ch * defaultChEms) * 16;
  }
}

/// One end of an animation's range: `normal`, or an offset into a named
/// range of a view timeline, or into the whole timeline when [name] is
/// `null`.
final class RangeEdge {
  const RangeEdge(this.name, this.offset);

  /// The named range, such as `entry`; `null` for the whole timeline.
  final String? name;

  /// How far into the range; `null` for the edge the range has there.
  final CssValue? offset;

  static const RangeEdge normal = RangeEdge(null, null);

  bool get isNormal => name == null && offset == null;

  /// The edge an item of `animation-range-start` or `-end` writes.
  static RangeEdge parse(String text) {
    final words = text
        .trim()
        .split(RegExp(r'\s+(?![^(]*\))'))
        .where((word) => word.isNotEmpty)
        .toList();
    return switch (words) {
      ['normal'] || [] => normal,
      [final name] when TimelineValues.rangeNames.contains(name) => RangeEdge(
        name,
        null,
      ),
      [final name, final offset] => RangeEdge(name, ValueParser.length(offset)),
      [final offset, ...] => RangeEdge(null, ValueParser.length(offset)),
    };
  }
}
