import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/src/dom/style_longhands.dart';

/// The animation shorthands of a declaration block kept as Chrome keeps
/// them: `animation`, `animation-range`, `scroll-timeline` and
/// `view-timeline` are stored as their longhands, which `animation` also
/// resets the timeline and the range of, and written as a shorthand only
/// where every longhand is there and the shorthand can say them all.
abstract final class StyleAnimations {
  static const _animation = [
    'animation-duration',
    'animation-timing-function',
    'animation-delay',
    'animation-iteration-count',
    'animation-direction',
    'animation-fill-mode',
    'animation-play-state',
    'animation-name',
    'animation-timeline',
    'animation-range-start',
    'animation-range-end',
  ];

  /// The longhands of each shorthand here, in the order they are stored.
  static const Map<String, List<String>> longhands = {
    'animation': _animation,
    'animation-range': ['animation-range-start', 'animation-range-end'],
    'scroll-timeline': ['scroll-timeline-name', 'scroll-timeline-axis'],
    'view-timeline': [
      'view-timeline-name',
      'view-timeline-axis',
      'view-timeline-inset',
    ],
  };

  static const Set<String> _members = {
    ..._animation,
    'scroll-timeline-name',
    'scroll-timeline-axis',
    'view-timeline-name',
    'view-timeline-axis',
    'view-timeline-inset',
  };

  static const Set<String> _keywords = {
    'initial',
    'inherit',
    'unset',
    'revert',
    'revert-layer',
  };

  static const String _important = '!important';

  /// Whether [name] is a shorthand kept as its longhands.
  static bool isShorthand(String name) => longhands.containsKey(name);

  /// Whether [name] is a longhand of one of them.
  static bool isLonghand(String name) => _members.contains(name);

  /// Whether a value is held back to be substituted, which no longhand can
  /// be read from yet.
  static bool _pending(String value) => value.contains('var(');

  /// The longhands [name] set to [value] stands for, as `(longhand, text)`
  /// pairs, or `null` when [name] is not one of the shorthands or [value]
  /// is not something to split. [value] is the canonical text of the
  /// shorthand, without a priority.
  static List<(String, String)>? expand(String name, String value) {
    final names = longhands[name];
    if (names == null || _pending(value)) return null;
    if (_keywords.contains(value.toLowerCase())) {
      return [for (final longhand in names) (longhand, value.toLowerCase())];
    }
    if (name == 'animation') return _expandAnimation(value);
    final parts = <(String, String)>[];
    for (final longhand in names) {
      final part = TimelineValues.longhandOf(name, value, longhand);
      if (part == null) return null;
      parts.add((longhand, part));
    }
    return parts;
  }

  static List<(String, String)>? _expandAnimation(String value) {
    final layers = [
      for (final layer in StyleLonghands.splitCommas(value))
        StyleLonghands.splitWords(layer),
    ];
    if (layers.any((words) => words.length != 8)) return null;
    return [
      for (var index = 0; index < 8; index++)
        (
          _animation[index],
          [for (final words in layers) words[index]].join(', '),
        ),
      ('animation-timeline', 'auto'),
      ('animation-range-start', 'normal'),
      ('animation-range-end', 'normal'),
    ];
  }

  /// [text] split from its trailing priority: the value and whether it was
  /// `!important`.
  static (String, bool) split(String text) {
    final end = text.trimRight();
    if (!end.endsWith(_important)) return (text, false);
    return (end.substring(0, end.length - _important.length).trimRight(), true);
  }

  /// [value] with the priority [important] marks.
  static String withPriority(String value, {required bool important}) =>
      switch (important) {
        true => '$value $_important',
        false => value,
      };

  /// The value of the shorthand [name] over [declarations], `''` when it
  /// has none to write, or `null` when [name] is not one of them. Its
  /// longhands must all be there, with the same priority.
  static String? shorthandValue(
    List<(String, String)> declarations,
    String name,
  ) => _group(declarations, name)?.$1;

  /// Whether every longhand of the shorthand [name] is set as `!important`.
  static bool isImportant(List<(String, String)> declarations, String name) =>
      _group(declarations, name)?.$2 ?? false;

  /// The text of the shorthand [name] and its priority, or `null` when
  /// [name] is not one or a longhand of it is missing or its priority
  /// differs; the text is `''` when the shorthand cannot write the values.
  static (String, bool)? _group(
    List<(String, String)> declarations,
    String name,
  ) {
    final names = longhands[name];
    if (names == null) return null;
    final values = <String, String>{};
    bool? important;
    for (final (declared, text) in declarations) {
      if (!names.contains(declared)) continue;
      final (value, flagged) = split(text);
      if (important != null && important != flagged) return ('', false);
      important = flagged;
      values[declared] = value;
    }
    if (values.length != names.length) return ('', false);
    final flagged = important ?? false;
    final first = values[names.first] ?? '';
    final sameKeyword =
        _keywords.contains(first) &&
        names.every((longhand) => values[longhand] == first);
    if (sameKeyword) return (first, flagged);
    if (names.any((longhand) => _keywords.contains(values[longhand]))) {
      return ('', flagged);
    }
    String of(String longhand) => values[longhand] ?? '';
    final written = switch (name) {
      'animation' => _joinAnimation(values),
      'animation-range' => TimelineValues.joinRange(
        of('animation-range-start'),
        of('animation-range-end'),
      ),
      'scroll-timeline' => TimelineValues.joinScrollTimeline(
        of('scroll-timeline-name'),
        of('scroll-timeline-axis'),
      ),
      _ => TimelineValues.joinViewTimeline(
        of('view-timeline-name'),
        of('view-timeline-axis'),
        of('view-timeline-inset'),
      ),
    };
    return (written, flagged);
  }

  static bool _allOf(String list, String initial) => [
    for (final item in StyleLonghands.splitCommas(list)) item,
  ].every((item) => item == initial);

  /// `animation` over [values], or `''` when its timeline or range is not
  /// the initial one, which the shorthand resets and cannot write.
  static String _joinAnimation(Map<String, String> values) {
    final resets =
        _allOf(values['animation-timeline'] ?? '', 'auto') &&
        _allOf(values['animation-range-start'] ?? '', 'normal') &&
        _allOf(values['animation-range-end'] ?? '', 'normal');
    if (!resets) return '';
    final lists = [
      for (var index = 0; index < 8; index++)
        StyleLonghands.splitCommas(values[_animation[index]] ?? ''),
    ];
    final count = lists.first.length;
    if (lists.any((list) => list.length != count)) return '';
    return [
      for (var layer = 0; layer < count; layer++)
        [for (final list in lists) list[layer]].join(' '),
    ].join(', ');
  }

  /// [declarations] with each shorthand written where its longhands are
  /// all set and it can say them, at the place of the first of them, and
  /// the other longhands as they are.
  static List<(String, String)> group(List<(String, String)> declarations) {
    final tried = <String>{};
    final written = <String>{};
    final out = <(String, String)>[];
    for (final (name, text) in declarations) {
      if (written.contains(name)) continue;
      if (_members.contains(name)) {
        for (final MapEntry(key: shorthand, value: names)
            in longhands.entries) {
          if (!names.contains(name) || !tried.add(shorthand)) continue;
          final (value, important) =
              _group(declarations, shorthand) ?? ('', false);
          if (value.isEmpty) continue;
          out.add((shorthand, withPriority(value, important: important)));
          written.addAll(names);
          break;
        }
        if (written.contains(name)) continue;
      }
      out.add((name, text));
    }
    return out;
  }

  /// Whether [declarations] hold a longhand [group] could write as a
  /// shorthand.
  static bool involves(List<(String, String)> declarations) {
    for (final (name, _) in declarations) {
      if (_members.contains(name)) return true;
    }
    return false;
  }
}
