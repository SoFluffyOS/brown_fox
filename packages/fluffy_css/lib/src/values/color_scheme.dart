/// The schemes a `color-scheme` value lists, as bits.
abstract final class ColorSchemeBits {
  static const int light = 1;
  static const int dark = 2;

  /// `only`: the page does not want a browser to darken it.
  static const int only = 4;

  /// [text] as `color-scheme` serializes: the schemes in the order written
  /// and `only` last, or `null` when it is not a value. `normal` stands
  /// alone.
  static const Set<String> _reserved = {
    'inherit',
    'initial',
    'unset',
    'revert',
    'revert-layer',
    'default',
  };

  static String? normalize(String text) {
    final words = text
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    if (words.isEmpty) return null;
    if (words.contains('normal')) {
      if (words.length == 1) return 'normal';
      return null;
    }
    var onlyCount = 0;
    final kept = <String>[];
    for (final word in words) {
      if (word == 'only') {
        onlyCount++;
        continue;
      }
      if (_reserved.contains(word)) return null;
      kept.add(word);
    }
    if (kept.isEmpty || onlyCount > 1) return null;
    if (onlyCount == 1) kept.add('only');
    return kept.join(' ');
  }

  /// The bits of a normalized `color-scheme` value; `0` for `normal` and
  /// for a list of names that are no scheme.
  static int bitsOf(String normalized) {
    var bits = 0;
    for (final word in normalized.split(' ')) {
      bits |= switch (word) {
        'light' => light,
        'dark' => dark,
        'only' => only,
        _ => 0,
      };
    }
    return bits;
  }
}
