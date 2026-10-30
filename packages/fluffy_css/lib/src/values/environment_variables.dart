/// The `env()` values of a desktop page, as Chrome has them outside an
/// installed app: no safe-area or keyboard inset, every other name unknown.
abstract final class EnvironmentVariables {
  static const Set<String> _zero = {
    'safe-area-inset-top',
    'safe-area-inset-right',
    'safe-area-inset-bottom',
    'safe-area-inset-left',
    'safe-area-max-inset-top',
    'safe-area-max-inset-right',
    'safe-area-max-inset-bottom',
    'safe-area-max-inset-left',
    'keyboard-inset-top',
    'keyboard-inset-right',
    'keyboard-inset-bottom',
    'keyboard-inset-left',
    'keyboard-inset-width',
    'keyboard-inset-height',
  };

  /// Whether [text] calls `env()`.
  static bool usedIn(String text) => _next(text, 0) >= 0;

  /// [text] with every `env()` replaced by its value or its fallback;
  /// `null` when one names an unknown value and has no fallback, which makes
  /// the declaration invalid where it is computed.
  static String? substitute(String text, [int depth = 0]) {
    if (depth > 8) return null;
    var start = _next(text, 0);
    if (start < 0) return text;
    final output = StringBuffer();
    var cursor = 0;
    while (start >= 0) {
      output.write(text.substring(cursor, start));
      final open = start + 3;
      final close = _closingParen(text, open);
      if (close < 0) return null;
      final inner = text.substring(open + 1, close);
      final comma = _topLevelComma(inner);
      final name = switch (comma < 0) {
        true => inner,
        false => inner.substring(0, comma),
      }.trim().toLowerCase();
      final replacement = switch ((_zero.contains(name), comma < 0)) {
        (true, _) => '0px',
        (false, true) => null,
        (false, false) => substitute(
          inner.substring(comma + 1).trim(),
          depth + 1,
        ),
      };
      if (replacement == null) return null;
      output.write(replacement);
      cursor = close + 1;
      start = _next(text, cursor);
    }
    output.write(text.substring(cursor));
    return output.toString();
  }

  /// Where the next `env(` call starts at or after [from], any case, not
  /// as the end of a longer name; `-1` when there is none.
  static int _next(String text, int from) {
    if (from + 3 >= text.length) return -1;
    var paren = text.indexOf('(', from + 3);
    while (paren >= 0) {
      final start = paren - 3;
      final isEnv =
          (text.codeUnitAt(start) | 0x20) == 0x65 &&
          (text.codeUnitAt(start + 1) | 0x20) == 0x6E &&
          (text.codeUnitAt(start + 2) | 0x20) == 0x76;
      final endsName = start > 0 && _isNameUnit(text.codeUnitAt(start - 1));
      if (isEnv && !endsName) return start;
      paren = text.indexOf('(', paren + 1);
    }
    return -1;
  }

  static bool _isNameUnit(int unit) =>
      (unit >= 0x61 && unit <= 0x7A) ||
      (unit >= 0x41 && unit <= 0x5A) ||
      (unit >= 0x30 && unit <= 0x39) ||
      unit == 0x2D ||
      unit == 0x5F ||
      unit >= 0x80;

  static int _closingParen(String text, int open) {
    var depth = 0;
    for (var index = open; index < text.length; index++) {
      switch (text.codeUnitAt(index)) {
        case 0x28:
          depth++;
        case 0x29:
          depth--;
          if (depth == 0) return index;
      }
    }
    return -1;
  }

  static int _topLevelComma(String text) {
    var depth = 0;
    for (var index = 0; index < text.length; index++) {
      switch (text.codeUnitAt(index)) {
        case 0x28:
          depth++;
        case 0x29:
          depth--;
        case 0x2C:
          if (depth == 0) return index;
      }
    }
    return -1;
  }
}
