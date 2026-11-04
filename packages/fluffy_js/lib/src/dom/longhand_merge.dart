import 'dart:math' as math;

/// Writes a declaration block's longhands as their shorthand where every one
/// of them is set with the same priority, as Chrome serializes a block:
/// `margin-top` to `margin-left` as `margin: 1px 2px`.
abstract final class LonghandMerge {
  static const List<(String, List<String>)> _sides = [
    ('margin', ['margin-top', 'margin-right', 'margin-bottom', 'margin-left']),
    (
      'padding',
      ['padding-top', 'padding-right', 'padding-bottom', 'padding-left'],
    ),
    ('inset', ['top', 'right', 'bottom', 'left']),
    (
      'border-width',
      [
        'border-top-width',
        'border-right-width',
        'border-bottom-width',
        'border-left-width',
      ],
    ),
    (
      'border-style',
      [
        'border-top-style',
        'border-right-style',
        'border-bottom-style',
        'border-left-style',
      ],
    ),
    (
      'border-color',
      [
        'border-top-color',
        'border-right-color',
        'border-bottom-color',
        'border-left-color',
      ],
    ),
  ];

  static const List<(String, List<String>)> _pairs = [
    ('overflow', ['overflow-x', 'overflow-y']),
    ('gap', ['row-gap', 'column-gap']),
  ];

  static const String _important = '!important';

  /// [declarations] with each complete family of longhands in its
  /// shorthand, at the place of the first of them.
  static List<(String, String)> apply(List<(String, String)> declarations) {
    if (declarations.length < 2) return declarations;
    var out = declarations;
    for (final (shorthand, longhands) in _sides) {
      out = _merge(out, shorthand, longhands, _fourSides);
    }
    for (final (shorthand, longhands) in _pairs) {
      out = _merge(out, shorthand, longhands, _two);
    }
    return out;
  }

  static List<(String, String)> _merge(
    List<(String, String)> list,
    String shorthand,
    List<String> longhands,
    String Function(List<String>) write,
  ) {
    final at = List<int>.filled(longhands.length, -1);
    for (var index = 0; index < list.length; index++) {
      final slot = longhands.indexOf(list[index].$1);
      if (slot >= 0) at[slot] = index;
    }
    if (at.contains(-1)) return list;
    final values = <String>[];
    bool? important;
    for (final index in at) {
      final raw = list[index].$2;
      final flagged = raw.endsWith(_important);
      if (important != null && important != flagged) return list;
      important = flagged;
      final value = switch (flagged) {
        true => raw.substring(0, raw.length - _important.length).trimRight(),
        false => raw,
      };
      // A value that waits on a variable has no shorthand to be written in.
      if (value.contains('var(')) return list;
      values.add(value);
    }
    final first = at.reduce(math.min);
    final text = switch (important) {
      true => '${write(values)} $_important',
      _ => write(values),
    };
    return [
      for (var index = 0; index < list.length; index++)
        if (index == first)
          (shorthand, text)
        else if (!at.contains(index))
          list[index],
    ];
  }

  static String _fourSides(List<String> sides) {
    final [top, right, bottom, left] = sides;
    if (left != right) return '$top $right $bottom $left';
    if (bottom != top) return '$top $right $bottom';
    if (right != top) return '$top $right';
    return top;
  }

  static String _two(List<String> pair) {
    final [first, second] = pair;
    if (first == second) return first;
    return '$first $second';
  }
}
