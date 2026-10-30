import 'package:fluffy_css/src/values/shorthand_order.dart';
import 'package:fluffy_css/src/values/value_parser.dart';

/// The values of scroll-driven animations (`animation-timeline`,
/// `animation-range`, `scroll-timeline`, `view-timeline`, `timeline-scope`)
/// checked and written as Chrome writes them: keywords in lower case, names
/// as written, and every part that says what leaving it out says dropped.
///
/// Each function returns `null` for a value the property does not take.
abstract final class TimelineValues {
  /// The longhands of the shorthands here, in the order they are set.
  static const Map<String, List<String>> longhands = {
    'animation-range': ['animation-range-start', 'animation-range-end'],
    'scroll-timeline': ['scroll-timeline-name', 'scroll-timeline-axis'],
    'view-timeline': [
      'view-timeline-name',
      'view-timeline-axis',
      'view-timeline-inset',
    ],
  };

  /// [text] as the value of the longhand or shorthand [property], written
  /// the way Chrome writes it, or `null` when it is no value of it; [text]
  /// itself for a property not handled here.
  static String? canonical(String property, String text) => switch (property) {
    'animation-timeline' => timelines(text),
    'animation-range-start' => rangeEdges(text, start: true),
    'animation-range-end' => rangeEdges(text, start: false),
    'animation-range' => switch (ranges(text)) {
      (final start, final end)? => joinRange(start, end),
      null => null,
    },
    'scroll-timeline-name' || 'view-timeline-name' => names(text),
    'scroll-timeline-axis' || 'view-timeline-axis' => axes(text),
    'view-timeline-inset' => insets(text),
    'timeline-scope' => scope(text),
    'scroll-timeline' => switch (scrollTimelines(text)) {
      (:final names, :final axes)? => joinScrollTimeline(names, axes),
      null => null,
    },
    'view-timeline' => switch (viewTimelines(text)) {
      (:final names, :final axes, :final insets)? => joinViewTimeline(
        names,
        axes,
        insets,
      ),
      null => null,
    },
    _ => text,
  };

  static List<String> _items(String text) => [
    for (final item in ShorthandOrder.split(text.trim(), commas: true))
      item.trim(),
  ];

  static List<String> _words(String text) => ShorthandOrder.split(text.trim());

  static bool _isDashed(String word) =>
      word.length > 2 &&
      word.startsWith('--') &&
      RegExp(r'^--[A-Za-z0-9_\-\u0080-￿]+$').hasMatch(word);

  static const Set<String> _axes = {'block', 'inline', 'x', 'y'};

  static const Set<String> _scrollers = {'nearest', 'root', 'self'};

  /// The names a range may be given by.
  static const Set<String> rangeNames = {
    'cover',
    'contain',
    'entry',
    'exit',
    'entry-crossing',
    'exit-crossing',
  };

  /// A length or percentage, written as the generic pass writes it, or
  /// `null`.
  static String? _lengthPercentage(String word) {
    final value = ValueParser.length(word);
    if (value == null) return null;
    final lower = word.toLowerCase();
    if (lower == '0') return '0px';
    return lower;
  }

  // ───────────── animation-timeline ─────────────

  /// `animation-timeline`: `auto`, `none`, a name, `scroll()` or `view()`,
  /// one per animation.
  static String? timelines(String text) {
    final out = <String>[];
    for (final item in _items(text)) {
      final one = _timeline(item);
      if (one == null) return null;
      out.add(one);
    }
    if (out.isEmpty) return null;
    return out.join(', ');
  }

  static String? _timeline(String item) {
    final lower = item.toLowerCase();
    if (lower == 'auto' || lower == 'none') return lower;
    if (_isDashed(item)) return item;
    if (lower.startsWith('scroll(') && lower.endsWith(')')) {
      return _scroll(_words(lower.substring(7, lower.length - 1)));
    }
    if (lower.startsWith('view(') && lower.endsWith(')')) {
      return _view(_words(lower.substring(5, lower.length - 1)));
    }
    return null;
  }

  static String? _scroll(List<String> words) {
    String? scroller;
    String? axis;
    for (final word in words) {
      switch (word) {
        case _ when _scrollers.contains(word) && scroller == null:
          scroller = word;
        case _ when _axes.contains(word) && axis == null:
          axis = word;
        default:
          return null;
      }
    }
    return 'scroll(${[if (scroller != null && scroller != 'nearest') scroller, if (axis != null && axis != 'block') axis].join(' ')})';
  }

  static String? _view(List<String> words) {
    String? axis;
    final inset = <String>[];
    var insetDone = false;
    for (final word in words) {
      if (_axes.contains(word) && axis == null) {
        if (inset.isNotEmpty) insetDone = true;
        axis = word;
        continue;
      }
      final part = switch (word) {
        'auto' => 'auto',
        _ => _lengthPercentage(word),
      };
      if (part == null || insetDone || inset.length == 2) return null;
      inset.add(part);
    }
    final written = _inset(inset);
    return 'view(${[if (axis != null && axis != 'block') axis, if (written != 'auto') written].join(' ')})';
  }

  /// An inset of one or two parts as Chrome writes it: the second dropped
  /// when it is the first again.
  static String _inset(List<String> parts) => switch (parts) {
    [] => 'auto',
    [final only] => only,
    [final first, final second] when first == second => first,
    _ => parts.join(' '),
  };

  // ───────────── animation-range ─────────────

  /// One edge of a range: `normal`, a length or percentage, or a range name
  /// with an optional offset, as words; `null` when it is none of these.
  /// The offset a name implies, 0% at the start and 100% at the end, is
  /// left out.
  static String? _edge(List<String> words, {required bool start}) {
    final lower = [for (final word in words) word.toLowerCase()];
    switch (lower) {
      case ['normal']:
        return 'normal';
      case [final name] when rangeNames.contains(name):
        return name;
      case [final name, final offset] when rangeNames.contains(name):
        final length = _lengthPercentage(offset);
        if (length == null) return null;
        final implied = switch (start) {
          true => '0%',
          false => '100%',
        };
        if (length == implied) return name;
        return '$name $length';
      case [final offset]:
        return _lengthPercentage(offset);
    }
    return null;
  }

  /// `animation-range-start` or `-end`: one edge per animation.
  static String? rangeEdges(String text, {required bool start}) {
    final out = <String>[];
    for (final item in _items(text)) {
      final edge = _edge(_words(item), start: start);
      if (edge == null) return null;
      out.add(edge);
    }
    if (out.isEmpty) return null;
    return out.join(', ');
  }

  /// `animation-range` as its start and end lists.
  static (String, String)? ranges(String text) {
    final starts = <String>[];
    final ends = <String>[];
    for (final item in _items(text)) {
      final pair = _range(_words(item));
      if (pair == null) return null;
      starts.add(pair.$1);
      ends.add(pair.$2);
    }
    if (starts.isEmpty) return null;
    return (starts.join(', '), ends.join(', '));
  }

  /// One range: a start edge, then an end edge or what the start implies,
  /// the end of the same named range, or `normal`.
  static (String, String)? _range(List<String> words) {
    for (final split in const [2, 1]) {
      if (words.length < split) continue;
      final start = _edge(words.sublist(0, split), start: true);
      if (start == null) continue;
      final rest = words.sublist(split);
      if (rest.isEmpty) {
        final name = start.split(' ').first;
        final implied = switch (rangeNames.contains(name)) {
          true => name,
          false => 'normal',
        };
        return (start, implied);
      }
      final end = _edge(rest, start: false);
      if (end != null) return (start, end);
    }
    return null;
  }

  /// The `animation-range` shorthand of [starts] and [ends], each a list,
  /// or `''` when they are lists of different lengths, which no shorthand
  /// writes.
  static String joinRange(String starts, String ends) {
    final startItems = _items(starts);
    final endItems = _items(ends);
    if (startItems.length != endItems.length) return '';
    return [
      for (var index = 0; index < startItems.length; index++)
        _joinOne(startItems[index], endItems[index]),
    ].join(', ');
  }

  static String _joinOne(String start, String end) {
    final name = start.split(' ').first;
    final implied = switch (rangeNames.contains(name)) {
      true => name,
      false => 'normal',
    };
    if (end == implied) return start;
    return '$start $end';
  }

  // ───────────── scroll-timeline, view-timeline ─────────────

  /// A list of timeline names: `none` or a dashed name each.
  static String? names(String text) {
    final out = <String>[];
    for (final item in _items(text)) {
      final name = _name(item);
      if (name == null) return null;
      out.add(name);
    }
    if (out.isEmpty) return null;
    return out.join(', ');
  }

  static String? _name(String word) {
    if (word.toLowerCase() == 'none') return 'none';
    if (_isDashed(word)) return word;
    return null;
  }

  /// A list of axes.
  static String? axes(String text) {
    final out = <String>[];
    for (final item in _items(text)) {
      final axis = item.toLowerCase();
      if (!_axes.contains(axis)) return null;
      out.add(axis);
    }
    if (out.isEmpty) return null;
    return out.join(', ');
  }

  /// `view-timeline-inset`: one or two of `auto` or a length or percentage
  /// each.
  static String? insets(String text) {
    final out = <String>[];
    for (final item in _items(text)) {
      final words = _words(item);
      if (words.isEmpty || words.length > 2) return null;
      final parts = <String>[];
      for (final word in words) {
        final part = switch (word.toLowerCase()) {
          'auto' => 'auto',
          _ => _lengthPercentage(word),
        };
        if (part == null) return null;
        parts.add(part);
      }
      out.add(_inset(parts));
    }
    if (out.isEmpty) return null;
    return out.join(', ');
  }

  /// `timeline-scope`: `none`, or dashed names.
  static String? scope(String text) {
    final items = _items(text);
    if (items.length == 1 && items.first.toLowerCase() == 'none') return 'none';
    final out = <String>[];
    for (final item in items) {
      if (!_isDashed(item)) return null;
      out.add(item);
    }
    if (out.isEmpty) return null;
    return out.join(', ');
  }

  /// `scroll-timeline` as its name and axis lists.
  static ({String names, String axes})? scrollTimelines(String text) {
    final names = <String>[];
    final axes = <String>[];
    for (final item in _items(text)) {
      final words = _words(item);
      if (words.isEmpty || words.length > 2) return null;
      final name = _name(words.first);
      if (name == null) return null;
      final axis = switch (words.length) {
        2 => words[1].toLowerCase(),
        _ => 'block',
      };
      if (!_axes.contains(axis)) return null;
      names.add(name);
      axes.add(axis);
    }
    if (names.isEmpty) return null;
    return (names: names.join(', '), axes: axes.join(', '));
  }

  /// `view-timeline` as its name, axis and inset lists.
  static ({String names, String axes, String insets})? viewTimelines(
    String text,
  ) {
    final names = <String>[];
    final axes = <String>[];
    final insets = <String>[];
    for (final item in _items(text)) {
      final words = _words(item);
      if (words.isEmpty) return null;
      final name = _name(words.first);
      if (name == null) return null;
      String? axis;
      final inset = <String>[];
      var insetDone = false;
      for (final word in words.skip(1)) {
        final lower = word.toLowerCase();
        if (_axes.contains(lower) && axis == null) {
          if (inset.isNotEmpty) insetDone = true;
          axis = lower;
          continue;
        }
        final part = switch (lower) {
          'auto' => 'auto',
          _ => _lengthPercentage(word),
        };
        if (part == null || insetDone || inset.length == 2) return null;
        inset.add(part);
      }
      names.add(name);
      axes.add(axis ?? 'block');
      insets.add(_inset(inset));
    }
    if (names.isEmpty) return null;
    return (
      names: names.join(', '),
      axes: axes.join(', '),
      insets: insets.join(', '),
    );
  }

  /// The `scroll-timeline` shorthand of [names] and [axes], or `''` when
  /// the lists differ in length.
  static String joinScrollTimeline(String names, String axes) {
    final nameItems = _items(names);
    final axisItems = _items(axes);
    if (nameItems.length != axisItems.length) return '';
    return [
      for (var index = 0; index < nameItems.length; index++)
        [
          nameItems[index],
          if (axisItems[index] != 'block') axisItems[index],
        ].join(' '),
    ].join(', ');
  }

  /// The `view-timeline` shorthand of [names], [axes] and [insets], or
  /// `''` when the lists differ in length.
  static String joinViewTimeline(String names, String axes, String insets) {
    final nameItems = _items(names);
    final axisItems = _items(axes);
    final insetItems = _items(insets);
    if (nameItems.length != axisItems.length ||
        nameItems.length != insetItems.length) {
      return '';
    }
    return [
      for (var index = 0; index < nameItems.length; index++)
        [
          nameItems[index],
          if (axisItems[index] != 'block') axisItems[index],
          if (insetItems[index] != 'auto') insetItems[index],
        ].join(' '),
    ].join(', ');
  }

  /// The longhand [longhand] of the shorthand [property] set to [value], or
  /// `null` when [property] is not one of these shorthands or [value] is
  /// not its value.
  static String? longhandOf(String property, String value, String longhand) {
    switch (property) {
      case 'animation-range':
        final (start, end) = ranges(value) ?? ('', '');
        if (start.isEmpty) return null;
        return switch (longhand) {
          'animation-range-start' => start,
          'animation-range-end' => end,
          _ => null,
        };
      case 'scroll-timeline':
        final parts = scrollTimelines(value);
        if (parts == null) return null;
        return switch (longhand) {
          'scroll-timeline-name' => parts.names,
          'scroll-timeline-axis' => parts.axes,
          _ => null,
        };
      case 'view-timeline':
        final parts = viewTimelines(value);
        if (parts == null) return null;
        return switch (longhand) {
          'view-timeline-name' => parts.names,
          'view-timeline-axis' => parts.axes,
          'view-timeline-inset' => parts.insets,
          _ => null,
        };
    }
    return null;
  }
}
