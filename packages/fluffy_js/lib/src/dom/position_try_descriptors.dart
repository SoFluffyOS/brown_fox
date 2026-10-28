/// What an `@position-try` rule holds: the descriptors it takes, and how
/// `position-area` reads back.
abstract final class PositionTryDescriptors {
  /// The properties the rule takes, shorthands and longhands, flow-relative
  /// and physical.
  static const Set<String> names = {
    'top',
    'right',
    'bottom',
    'left',
    'inset',
    'inset-block',
    'inset-block-start',
    'inset-block-end',
    'inset-inline',
    'inset-inline-start',
    'inset-inline-end',
    'margin',
    'margin-top',
    'margin-right',
    'margin-bottom',
    'margin-left',
    'margin-block',
    'margin-block-start',
    'margin-block-end',
    'margin-inline',
    'margin-inline-start',
    'margin-inline-end',
    'width',
    'height',
    'min-width',
    'min-height',
    'max-width',
    'max-height',
    'block-size',
    'inline-size',
    'min-block-size',
    'min-inline-size',
    'max-block-size',
    'max-inline-size',
    'align-self',
    'justify-self',
    'place-self',
    'position-anchor',
    'position-area',
  };

  /// The name of the rule in [prelude], `@position-try --name`, or `null`
  /// when it is not a dashed identifier.
  static String? nameOf(String prelude) {
    final match = RegExp(
      r'^@position-try\s+(--[^\s,{}()]+)$',
      caseSensitive: false,
    ).firstMatch(prelude.trim());
    return match?.group(1);
  }

  /// [declarations] without what the rule does not take and the ones
  /// marked `!important`, which it does not allow when it is read.
  static List<(String, String)> read(List<(String, String)> declarations) => [
    for (final (name, value) in declarations)
      if (names.contains(name.toLowerCase()) && !_isImportant(value))
        (name, _value(name.toLowerCase(), value)),
  ];

  /// [declarations] without what the rule does not take.
  static List<(String, String)> keep(List<(String, String)> declarations) => [
    for (final (name, value) in declarations)
      if (names.contains(name.toLowerCase())) (name, value),
  ];

  static bool _isImportant(String value) =>
      RegExp(r'!\s*important\s*$', caseSensitive: false).hasMatch(value);

  static String _value(String name, String value) => switch (name) {
    'position-area' => area(value),
    _ => value,
  };

  static const Set<String> _horizontal = {
    'left',
    'right',
    'span-left',
    'span-right',
    'x-start',
    'x-end',
    'span-x-start',
    'span-x-end',
    'self-x-start',
    'self-x-end',
    'span-self-x-start',
    'span-self-x-end',
  };

  static const Set<String> _vertical = {
    'top',
    'bottom',
    'span-top',
    'span-bottom',
    'y-start',
    'y-end',
    'span-y-start',
    'span-y-end',
    'self-y-start',
    'self-y-end',
    'span-self-y-start',
    'span-self-y-end',
  };

  static const Set<String> _block = {
    'block-start',
    'block-end',
    'span-block-start',
    'span-block-end',
    'self-block-start',
    'self-block-end',
    'span-self-block-start',
    'span-self-block-end',
  };

  static const Set<String> _inline = {
    'inline-start',
    'inline-end',
    'span-inline-start',
    'span-inline-end',
    'self-inline-start',
    'self-inline-end',
    'span-self-inline-start',
    'span-self-inline-end',
  };

  /// A `position-area` value as it reads back: lower case, the horizontal
  /// keyword before the vertical one and the block before the inline one,
  /// `center` where the other keyword leaves it room, and `span-all` or a
  /// repeated `center` only when alone.
  static String area(String value) {
    final words = value.trim().toLowerCase().split(RegExp(r'\s+'));
    if (words.length != 2) return words.join(' ');
    final [first, second] = words;
    if (first == second && (first == 'center' || first == 'span-all')) {
      return first;
    }
    if (first == 'span-all') return second;
    if (second == 'span-all') return first;
    final firstRank = _rank(first, other: second);
    final secondRank = _rank(second, other: first);
    final swap =
        firstRank != null && secondRank != null && firstRank > secondRank;
    return switch (swap) {
      true => '$second $first',
      false => '$first $second',
    };
  }

  /// 0 for the keyword that goes first of a pair, the horizontal one or the
  /// block one, 1 for the one that goes second; `center` takes the place
  /// the other keyword leaves; `null` for keywords that keep the order they
  /// were written in.
  static int? _rank(String word, {required String other}) {
    if (_horizontal.contains(word) || _block.contains(word)) return 0;
    if (_vertical.contains(word) || _inline.contains(word)) return 1;
    if (word != 'center') return null;
    final partner = _rank(other, other: '');
    return switch (partner) {
      0 => 1,
      1 => 0,
      _ => null,
    };
  }
}
