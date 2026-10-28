/// The longhands of the box-like shorthands, which `element.style` lists and
/// answers one by one after a script set the shorthand.
abstract final class StyleLonghands {
  static const _sides = ['top', 'right', 'bottom', 'left'];

  static final Map<String, List<String>> _boxes = {
    'margin': [for (final side in _sides) 'margin-$side'],
    'padding': [for (final side in _sides) 'padding-$side'],
    'inset': _sides,
    'border-width': [for (final side in _sides) 'border-$side-width'],
    'border-style': [for (final side in _sides) 'border-$side-style'],
    'border-color': [for (final side in _sides) 'border-$side-color'],
  };

  static const Map<String, List<String>> _pairs = {
    'gap': ['row-gap', 'column-gap'],
    'overflow': ['overflow-x', 'overflow-y'],
    'inset-block': ['inset-block-start', 'inset-block-end'],
    'inset-inline': ['inset-inline-start', 'inset-inline-end'],
    'margin-block': ['margin-block-start', 'margin-block-end'],
    'margin-inline': ['margin-inline-start', 'margin-inline-end'],
    'padding-block': ['padding-block-start', 'padding-block-end'],
    'padding-inline': ['padding-inline-start', 'padding-inline-end'],
    'place-self': ['align-self', 'justify-self'],
  };

  /// The longhand names [property] stands for; itself when it is none of
  /// the shorthands handled here.
  static List<String> namesOf(String property) =>
      _boxes[property] ?? _pairs[property] ?? _border(property) ?? [property];

  static List<String>? _border(String property) {
    if (property == 'border') {
      return [
        for (final part in const ['width', 'style', 'color'])
          for (final side in _sides) 'border-$side-$part',
      ];
    }
    for (final side in _sides) {
      if (property == 'border-$side') {
        return [
          for (final part in const ['width', 'style', 'color'])
            'border-$side-$part',
        ];
      }
    }
    return null;
  }

  /// The value [longhand] takes from the shorthand [property] set to
  /// [value], or `null` when [property] does not cover it.
  static String? valueOf(String property, String value, String longhand) {
    final names = namesOf(property);
    final position = names.indexOf(longhand);
    if (position < 0 || names.length == 1) return null;
    final parts = _split(value);
    if (parts.isEmpty) return null;
    if (_boxes.containsKey(property)) {
      return switch ((parts.length, position)) {
        (1, _) => parts[0],
        (2, 0 || 2) => parts[0],
        (2, _) => parts[1],
        (3, 0) => parts[0],
        (3, 1 || 3) => parts[1],
        (3, _) => parts[2],
        (_, _) when position < parts.length => parts[position],
        _ => null,
      };
    }
    if (_pairs.containsKey(property)) {
      return switch (parts.length) {
        1 => parts[0],
        _ => parts[position.clamp(0, 1)],
      };
    }
    return _borderPart(parts, longhand);
  }

  static const _styles = {
    'none',
    'hidden',
    'dotted',
    'dashed',
    'solid',
    'double',
    'groove',
    'ridge',
    'inset',
    'outset',
  };

  static String? _borderPart(List<String> parts, String longhand) {
    var width = 'medium';
    var style = 'none';
    var color = 'currentcolor';
    for (final part in parts) {
      final lower = part.toLowerCase();
      final isWidth =
          RegExp(r'^[-+]?[\d.]').hasMatch(lower) ||
          lower == 'thin' ||
          lower == 'medium' ||
          lower == 'thick';
      if (_styles.contains(lower)) {
        style = lower;
        continue;
      }
      if (isWidth) {
        width = part;
        continue;
      }
      color = part;
    }
    if (longhand.endsWith('-width')) return width;
    if (longhand.endsWith('-style')) return style;
    return color;
  }

  /// [value] split at top-level spaces.
  static List<String> _split(String value) {
    final parts = <String>[];
    var depth = 0;
    var start = 0;
    final text = value.trim();
    for (var index = 0; index <= text.length; index++) {
      final atEnd = index == text.length;
      final unit = switch (atEnd) {
        true => 0x20,
        false => text.codeUnitAt(index),
      };
      if (unit == 0x28) depth++;
      if (unit == 0x29) depth--;
      final splits =
          depth == 0 && (unit == 0x20 || unit == 0x09 || unit == 0x0A);
      if (!splits) continue;
      if (index > start) parts.add(text.substring(start, index));
      start = index + 1;
    }
    return parts;
  }
}
