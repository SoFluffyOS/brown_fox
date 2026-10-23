import 'dart:math' as math;

import 'package:fluffy_css/src/values/named_colors.dart';

/// Parses CSS color syntax into ARGB integers.
abstract final class CssColor {
  /// The ARGB value of [text], or `null` when it is not a color. `currentcolor`
  /// is not a value and returns `null` too; callers test for it first.
  static int? parse(String text) {
    final value = text.trim().toLowerCase();
    if (value.isEmpty) return null;
    if (value.codeUnitAt(0) == 0x23) return _hex(value.substring(1));
    if (namedColors[value] case final named?) return named;
    final open = value.indexOf('(');
    if (open < 0 || !value.endsWith(')')) return null;
    final name = value.substring(0, open);
    final inner = value.substring(open + 1, value.length - 1);
    return switch (name) {
      'rgb' || 'rgba' => _rgb(inner),
      'hsl' || 'hsla' => _hsl(inner),
      'hwb' => _hwb(inner),
      'light-dark' => parse(_topLevelArguments(inner).first),
      'color-mix' => _mix(inner),
      _ => null,
    };
  }

  /// Splits [inner] on commas outside parentheses.
  static List<String> _topLevelArguments(String inner) {
    final parts = <String>[];
    var depth = 0;
    var start = 0;
    for (var index = 0; index < inner.length; index++) {
      switch (inner.codeUnitAt(index)) {
        case 0x28:
          depth++;
        case 0x29:
          depth--;
        case 0x2C when depth == 0:
          parts.add(inner.substring(start, index).trim());
          start = index + 1;
      }
    }
    parts.add(inner.substring(start).trim());
    return parts;
  }

  /// `color-mix(in srgb, a 30%, b)`, mixed in sRGB whatever the space named.
  static int? _mix(String inner) {
    final arguments = _topLevelArguments(inner);
    if (arguments.length != 3 || !arguments.first.startsWith('in ')) {
      return null;
    }
    final first = _weighted(arguments[1]);
    final second = _weighted(arguments[2]);
    if (first == null || second == null) return null;
    var firstShare = first.$2;
    var secondShare = second.$2;
    if (firstShare == null && secondShare == null) {
      firstShare = 50;
      secondShare = 50;
    }
    firstShare ??= 100 - secondShare!;
    secondShare ??= 100 - firstShare;
    final total = firstShare + secondShare;
    if (total <= 0) return null;
    final mix = firstShare / total;
    int channel(int shift) =>
        (((first.$1 >> shift) & 0xFF) * mix +
                ((second.$1 >> shift) & 0xFF) * (1 - mix))
            .round();
    final alpha = channel(24);
    return argb(alpha, channel(16), channel(8), channel(0));
  }

  static (int, double?)? _weighted(String text) {
    final match = RegExp(r'^(.*?)(?:\s+(\d+(?:\.\d+)?)%)?$').firstMatch(text);
    if (match == null) return null;
    final color = parse(match.group(1) ?? '');
    if (color == null) return null;
    return (color, double.tryParse(match.group(2) ?? ''));
  }

  static int? _hwb(String inner) {
    final parts = _components(inner);
    if (parts.length < 3) return null;
    final hue = double.tryParse(parts[0].replaceAll('deg', ''));
    final white = double.tryParse(parts[1].replaceAll('%', ''));
    final black = double.tryParse(parts[2].replaceAll('%', ''));
    if (hue == null || white == null || black == null) return null;
    var whiteShare = white / 100;
    var blackShare = black / 100;
    final sum = whiteShare + blackShare;
    if (sum > 1) {
      whiteShare /= sum;
      blackShare /= sum;
    }
    final pure = _hsl('${hue}deg 100% 50%');
    if (pure == null) return null;
    int channel(int shift) {
      final base = ((pure >> shift) & 0xFF) / 255;
      return ((base * (1 - whiteShare - blackShare) + whiteShare) * 255)
          .round()
          .clamp(0, 255);
    }

    return argb(255, channel(16), channel(8), channel(0));
  }

  static int argb(int alpha, int red, int green, int blue) =>
      (alpha << 24) | (red << 16) | (green << 8) | blue;

  static int? _hex(String digits) {
    final length = digits.length;
    if (length != 3 && length != 4 && length != 6 && length != 8) return null;
    final value = int.tryParse(digits, radix: 16);
    if (value == null) return null;
    switch (length) {
      case 3:
        return argb(
          255,
          ((value >> 8) & 0xF) * 17,
          ((value >> 4) & 0xF) * 17,
          (value & 0xF) * 17,
        );
      case 4:
        return argb(
          (value & 0xF) * 17,
          ((value >> 12) & 0xF) * 17,
          ((value >> 8) & 0xF) * 17,
          ((value >> 4) & 0xF) * 17,
        );
      case 6:
        return 0xFF000000 | value;
    }
    return ((value & 0xFF) << 24) | (value >> 8);
  }

  static List<String> _components(String inner) => inner
      .replaceAll('/', ' / ')
      .split(RegExp(r'[\s,]+'))
      .where((part) => part.isNotEmpty)
      .toList();

  static int? _rgb(String inner) {
    final parts = _components(inner);
    if (parts.length < 3) return null;
    final channels = <int>[];
    for (final part in parts.take(3)) {
      final channel = _channel(part);
      if (channel == null) return null;
      channels.add(channel);
    }
    final alpha = _alpha(parts.skip(3).toList());
    if (alpha == null) return null;
    return argb(alpha, channels[0], channels[1], channels[2]);
  }

  static int? _channel(String part) {
    if (part.endsWith('%')) {
      final percent = double.tryParse(part.substring(0, part.length - 1));
      if (percent == null) return null;
      return (percent * 255 / 100).round().clamp(0, 255);
    }
    final number = double.tryParse(part);
    if (number == null) return null;
    return number.round().clamp(0, 255);
  }

  static int? _alpha(List<String> rest) {
    if (rest.isEmpty) return 255;
    final token = switch (rest.first == '/') {
      true => rest.skip(1).firstOrNull,
      false => rest.first,
    };
    if (token == null) return null;
    if (token.endsWith('%')) {
      final percent = double.tryParse(token.substring(0, token.length - 1));
      if (percent == null) return null;
      return (percent * 255 / 100).round().clamp(0, 255);
    }
    final number = double.tryParse(token);
    if (number == null) return null;
    return (number * 255).round().clamp(0, 255);
  }

  static int? _hsl(String inner) {
    final parts = _components(inner);
    if (parts.length < 3) return null;
    final hueText = parts[0].replaceAll('deg', '');
    final hue = double.tryParse(hueText);
    final saturation = double.tryParse(parts[1].replaceAll('%', ''));
    final lightness = double.tryParse(parts[2].replaceAll('%', ''));
    if (hue == null || saturation == null || lightness == null) return null;
    final alpha = _alpha(parts.skip(3).toList());
    if (alpha == null) return null;
    final s = (saturation / 100).clamp(0.0, 1.0);
    final l = (lightness / 100).clamp(0.0, 1.0);
    final chroma = (1 - (2 * l - 1).abs()) * s;
    final sector = (((hue % 360) + 360) % 360) / 60;
    final x = chroma * (1 - (sector % 2 - 1).abs());
    final (r1, g1, b1) = switch (sector.floor()) {
      0 => (chroma, x, 0.0),
      1 => (x, chroma, 0.0),
      2 => (0.0, chroma, x),
      3 => (0.0, x, chroma),
      4 => (x, 0.0, chroma),
      _ => (chroma, 0.0, x),
    };
    final match = l - chroma / 2;
    int channel(double value) => math.min(255, ((value + match) * 255).round());
    return argb(alpha, channel(r1), channel(g1), channel(b1));
  }
}
