import 'package:fluffy_css/src/values/properties.dart';

/// What `anchor()` and `anchor-size()` come to in a box that is not
/// absolutely positioned, where they name no anchor.
abstract final class AnchorFallbacks {
  /// The properties that may hold `anchor()` or `anchor-size()`.
  static const List<int> props = [
    Prop.top,
    Prop.right,
    Prop.bottom,
    Prop.left,
    Prop.width,
    Prop.height,
    Prop.minWidth,
    Prop.minHeight,
    Prop.maxWidth,
    Prop.maxHeight,
    Prop.marginTop,
    Prop.marginRight,
    Prop.marginBottom,
    Prop.marginLeft,
  ];

  /// Whether [prop] may hold an anchor function.
  static bool isAnchorProp(int prop) => switch (prop) {
    Prop.top ||
    Prop.right ||
    Prop.bottom ||
    Prop.left ||
    Prop.width ||
    Prop.height ||
    Prop.minWidth ||
    Prop.minHeight ||
    Prop.maxWidth ||
    Prop.maxHeight ||
    Prop.marginTop ||
    Prop.marginRight ||
    Prop.marginBottom ||
    Prop.marginLeft => true,
    _ => false,
  };

  /// Whether [text] holds an anchor function.
  static bool holds(String text) {
    final lower = text.toLowerCase();
    return lower.contains('anchor(') || lower.contains('anchor-size(');
  }

  /// [text] with each anchor function replaced by its fallback, or `null`
  /// when one has none and the value is not valid.
  static String? substitute(String text) {
    final lower = text.toLowerCase();
    final out = StringBuffer();
    var index = 0;
    while (index < text.length) {
      final start = _nextFunction(lower, index);
      if (start < 0) {
        out.write(text.substring(index));
        break;
      }
      out.write(text.substring(index, start));
      final open = text.indexOf('(', start);
      final close = _closing(text, open);
      if (close < 0) return null;
      final comma = _topLevelComma(text, open + 1, close);
      if (comma < 0) return null;
      final fallback = substitute(text.substring(comma + 1, close).trim());
      if (fallback == null) return null;
      out.write(fallback);
      index = close + 1;
    }
    return out.toString();
  }

  static int _nextFunction(String lower, int from) {
    var index = from;
    while (true) {
      final found = lower.indexOf('anchor', index);
      if (found < 0) return -1;
      index = found + 6;
      final named = switch (lower.startsWith('anchor-size(', found)) {
        true => true,
        false => lower.startsWith('anchor(', found),
      };
      if (!named) continue;
      final before = switch (found) {
        0 => 0x20,
        _ => lower.codeUnitAt(found - 1),
      };
      final inName =
          before == 0x2D ||
          before == 0x5F ||
          (before >= 0x30 && before <= 0x39) ||
          (before >= 0x61 && before <= 0x7A);
      if (!inName) return found;
    }
  }

  static int _closing(String text, int open) {
    var depth = 0;
    for (var index = open; index < text.length; index++) {
      switch (text[index]) {
        case '(':
          depth++;
        case ')':
          depth--;
          if (depth == 0) return index;
      }
    }
    return -1;
  }

  static int _topLevelComma(String text, int from, int to) {
    var depth = 0;
    for (var index = from; index < to; index++) {
      switch (text[index]) {
        case '(':
          depth++;
        case ')':
          depth--;
        case ',' when depth == 0:
          return index;
      }
    }
    return -1;
  }
}
