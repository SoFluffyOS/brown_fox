import 'package:fluffy_css/fluffy_css.dart';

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

  static const Map<String, List<String>> _texts = {
    'font': [
      'font-style',
      'font-variant-caps',
      'font-weight',
      'font-stretch',
      'font-size',
      'line-height',
      'font-family',
    ],
    'transition': [
      'transition-property',
      'transition-duration',
      'transition-timing-function',
      'transition-delay',
      'transition-behavior',
    ],
  };

  /// The longhand names [property] stands for; itself when it is none of
  /// the shorthands handled here.
  static List<String> namesOf(String property) =>
      _boxes[property] ??
      _pairs[property] ??
      _texts[property] ??
      TimelineValues.longhands[property] ??
      _border(property) ??
      [property];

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
    if (property == 'font') return _fontPart(value, longhand);
    if (property == 'transition') return _transitionPart(value, longhand);
    if (TimelineValues.longhands.containsKey(property)) {
      return TimelineValues.longhandOf(property, value, longhand);
    }
    final parts = splitWords(value);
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

  static const _fontSizes = {
    'xx-small',
    'x-small',
    'small',
    'medium',
    'large',
    'x-large',
    'xx-large',
    'xxx-large',
    'larger',
    'smaller',
  };

  static const _stretches = {
    'ultra-condensed',
    'extra-condensed',
    'condensed',
    'semi-condensed',
    'semi-expanded',
    'expanded',
    'extra-expanded',
    'ultra-expanded',
  };

  static final RegExp _angle = RegExp(
    r'^[+-]?(?:\d+\.?\d*|\.\d+)(?:deg|grad|rad|turn)$',
    caseSensitive: false,
  );

  /// What `font: ...` gives [longhand]: the words before the size are the
  /// style, the small-caps variant, the weight and the stretch, in any order;
  /// after it come the line height and the family.
  static String? _fontPart(String value, String longhand) {
    final parts = splitWords(value);
    final sizeAt = parts.indexWhere(
      (part) =>
          _fontSizes.contains(part.toLowerCase()) ||
          (RegExp(r'^[+-]?[\d.]+[a-zA-Z%]+$').hasMatch(part) &&
              !_angle.hasMatch(part)),
    );
    if (sizeAt < 0) return null;
    var style = 'normal';
    var caps = 'normal';
    var weight = 'normal';
    var stretch = 'normal';
    for (var index = 0; index < sizeAt; index++) {
      final part = parts[index];
      final lower = part.toLowerCase();
      switch (lower) {
        case 'normal':
          break;
        case 'italic' || 'oblique':
          style = part;
          final next = switch (index + 1 < sizeAt) {
            true => parts[index + 1],
            false => '',
          };
          if (lower == 'oblique' && _angle.hasMatch(next)) {
            style = '$part $next';
            index++;
          }
        case 'small-caps':
          caps = part;
        case 'bold' || 'bolder' || 'lighter':
          weight = part;
        default:
          if (_stretches.contains(lower)) {
            stretch = part;
          } else if (RegExp(r'^[\d.]+$').hasMatch(part)) {
            weight = part;
          }
      }
    }
    var lineHeight = 'normal';
    var familyAt = sizeAt + 1;
    if (familyAt + 1 < parts.length && parts[familyAt] == '/') {
      lineHeight = parts[familyAt + 1];
      familyAt += 2;
    }
    final family = parts.sublist(familyAt).join(' ');
    return switch (longhand) {
      'font-style' => style,
      'font-variant-caps' => caps,
      'font-weight' => weight,
      'font-stretch' => stretch,
      'font-size' => parts[sizeAt],
      'line-height' => lineHeight,
      'font-family' => family,
      _ => null,
    };
  }

  static final RegExp _time = RegExp(r'^[+-]?[\d.]+m?s$');

  static const _easings = {
    'ease',
    'ease-in',
    'ease-out',
    'ease-in-out',
    'linear',
    'step-start',
    'step-end',
  };

  /// What `transition: ...` gives [longhand]: one entry for each of the
  /// comma-separated layers.
  static String? _transitionPart(String value, String longhand) {
    final layers = splitCommas(value);
    final out = <String>[];
    for (final layer in layers) {
      var property = 'all';
      String? duration;
      String? delay;
      var easing = 'ease';
      var behavior = 'normal';
      for (final part in splitWords(layer)) {
        final lower = part.toLowerCase();
        if (_time.hasMatch(part)) {
          if (duration == null) {
            duration = part;
          } else {
            delay = part;
          }
        } else if (_easings.contains(lower) || part.contains('(')) {
          easing = part;
        } else if (lower == 'allow-discrete') {
          behavior = lower;
        } else {
          property = part;
        }
      }
      out.add(switch (longhand) {
        'transition-property' => property,
        'transition-duration' => duration ?? '0s',
        'transition-timing-function' => easing,
        'transition-delay' => delay ?? '0s',
        'transition-behavior' => behavior,
        _ => '',
      });
    }
    return out.join(', ');
  }

  /// [value] split at top-level commas.
  static List<String> splitCommas(String value) {
    final parts = <String>[];
    var depth = 0;
    var start = 0;
    for (var index = 0; index < value.length; index++) {
      final unit = value.codeUnitAt(index);
      if (unit == 0x28) depth++;
      if (unit == 0x29) depth--;
      if (unit == 0x2C && depth == 0) {
        parts.add(value.substring(start, index).trim());
        start = index + 1;
      }
    }
    parts.add(value.substring(start).trim());
    return parts;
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
  static List<String> splitWords(String value) {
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
