import 'dart:math' as math;

import 'package:fluffy_css/src/values/math_fold.dart';
import 'package:fluffy_css/src/values/named_colors.dart';
import 'package:fluffy_css/src/values/relative_color.dart';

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
    final written = value.substring(open + 1, value.length - 1);
    if (written.startsWith('from ')) {
      return RelativeColor.resolve(name, written, parse);
    }
    final inner = _withMathWorkedOut(written);
    return switch (name) {
      'rgb' || 'rgba' => _rgb(inner),
      'hsl' || 'hsla' => _hsl(inner),
      'hwb' => _hwb(inner),
      'oklab' => _oklab(inner, polar: false),
      'oklch' => _oklab(inner, polar: true),
      'lab' => _lab(inner, polar: false),
      'lch' => _lab(inner, polar: true),
      'color' => _colorFunction(inner),
      'light-dark' => parse(topLevelArguments(inner).first),
      'color-mix' => _mix(inner),
      _ => null,
    };
  }

  /// [inner] with each math function in it, such as `calc(20% + 30%)`,
  /// written as the number, percentage or angle it works out to, as CSS
  /// Values 4 lets any component of a color be one. A math function that
  /// does not work out to one is left, and the color with it.
  static String _withMathWorkedOut(String inner) {
    if (!inner.contains('(')) return inner;
    final out = StringBuffer();
    var index = 0;
    while (index < inner.length) {
      final open = inner.indexOf('(', index);
      if (open < 0) break;
      var start = open;
      while (start > index && _isNameUnit(inner.codeUnitAt(start - 1))) {
        start--;
      }
      final close = _closing(inner, open);
      if (close < 0) break;
      final call = inner.substring(start, close + 1);
      final worked = switch (MathFold.folds(inner.substring(start, open))) {
        true => _evaluate(call),
        false => null,
      };
      out.write(inner.substring(index, start));
      switch (worked) {
        case (:final value, :final unit):
          out.write('$value$unit');
        case null:
          out.write(call);
      }
      index = close + 1;
    }
    out.write(inner.substring(index));
    return out.toString();
  }

  /// What the math function [call] works out to in a color, where a
  /// percentage is of a fixed whole and so compares with another: `max(50%,
  /// 100%)` is 100%, which math in a length leaves for the layout.
  static ({double value, String unit})? _evaluate(String call) {
    if (!call.contains('%')) return MathFold.evaluate(call);
    final bare = MathFold.evaluate(call.replaceAll('%', ''));
    return switch (bare) {
      (:final value, unit: '') => (value: value, unit: '%'),
      _ => null,
    };
  }

  static bool _isNameUnit(int unit) =>
      (unit >= 0x61 && unit <= 0x7A) || unit == 0x2D;

  /// The offset of the parenthesis that closes the one at [open] in [text],
  /// or -1.
  static int _closing(String text, int open) {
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

  /// Splits [inner] on commas outside parentheses.
  static List<String> topLevelArguments(String inner) {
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
    final arguments = topLevelArguments(inner);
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
    return mixed(first.$1, firstShare / total, second.$1);
  }

  /// [first] mixed with [second], [share] of it [first]'s, as
  /// `color-mix()` mixes them.
  static int mixed(int first, double share, int second) {
    // Colors mix with their alpha premultiplied, so mixing with transparent
    // fades a color without turning it gray.
    final firstAlpha = ((first >> 24) & 0xFF) / 255;
    final secondAlpha = ((second >> 24) & 0xFF) / 255;
    final alpha = firstAlpha * share + secondAlpha * (1 - share);
    if (alpha <= 0) return 0;
    int channel(int shift) =>
        ((((first >> shift) & 0xFF) * firstAlpha * share +
                    ((second >> shift) & 0xFF) * secondAlpha * (1 - share)) /
                alpha)
            .round()
            .clamp(0, 255);
    return argb((alpha * 255).round(), channel(16), channel(8), channel(0));
  }

  /// The share of `currentcolor` and the other color of `color-mix()`
  /// [inner], its arguments, when one of the two is `currentcolor`.
  static (double, int)? currentMix(String inner) {
    final arguments = topLevelArguments(inner);
    if (arguments.length != 3 || !arguments.first.startsWith('in ')) {
      return null;
    }
    final pattern = RegExp(r'^(.*?)(?:\s+(\d+(?:\.\d+)?)%)?$');
    final parts = [
      for (final argument in arguments.skip(1)) pattern.firstMatch(argument),
    ];
    final first = parts[0];
    final second = parts[1];
    if (first == null || second == null) return null;
    final firstName = (first.group(1) ?? '').trim();
    final secondName = (second.group(1) ?? '').trim();
    final firstCurrent = firstName == 'currentcolor';
    if (firstCurrent == (secondName == 'currentcolor')) return null;
    final other = parse(switch (firstCurrent) {
      true => secondName,
      false => firstName,
    });
    if (other == null) return null;
    var firstShare = _number(first.group(2) ?? '');
    var secondShare = _number(second.group(2) ?? '');
    if (firstShare == null && secondShare == null) {
      firstShare = 50;
      secondShare = 50;
    }
    firstShare ??= 100 - secondShare!;
    secondShare ??= 100 - firstShare;
    final total = firstShare + secondShare;
    if (total <= 0) return null;
    final current = switch (firstCurrent) {
      true => firstShare / total,
      false => secondShare / total,
    };
    return (current, other);
  }

  static (int, double?)? _weighted(String text) {
    final match = RegExp(r'^(.*?)(?:\s+(\d+(?:\.\d+)?)%)?$').firstMatch(text);
    if (match == null) return null;
    final color = parse(match.group(1) ?? '');
    if (color == null) return null;
    return (color, _number(match.group(2) ?? ''));
  }

  static int? _hwb(String inner) {
    final parts = _components(inner);
    if (parts.length < 3) return null;
    final hue = _number(parts[0].replaceAll('deg', ''));
    final white = _number(parts[1].replaceAll('%', ''));
    final black = _number(parts[2].replaceAll('%', ''));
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

  // ───────────── perceptual color spaces ─────────────

  /// A component as a number: a percentage is [percentBase] at 100%.
  static double? _component(String part, double percentBase) {
    if (part == 'none') return 0;
    if (part.endsWith('%')) {
      final percent = _number(part.substring(0, part.length - 1));
      if (percent == null) return null;
      return percent / 100 * percentBase;
    }
    return _number(part);
  }

  /// A hue in degrees from a number or a number with a unit.
  static double? _hue(String part) {
    if (part == 'none') return 0;
    for (final (unit, factor) in const [
      ('deg', 1.0),
      ('grad', 0.9),
      ('rad', 180 / math.pi),
      ('turn', 360.0),
    ]) {
      if (part.endsWith(unit)) {
        final number = _number(
          part.substring(0, part.length - unit.length),
        );
        if (number == null) return null;
        return number * factor;
      }
    }
    return _number(part);
  }

  static int? _oklab(String inner, {required bool polar}) {
    final parts = _components(inner);
    if (parts.length < 3) return null;
    final lightness = _component(parts[0], 1);
    var first = _component(parts[1], 0.4);
    var second = switch (polar) {
      true => _hue(parts[2]),
      false => _component(parts[2], 0.4),
    };
    final alpha = _alpha(parts.skip(3).toList());
    if (lightness == null || first == null || second == null || alpha == null) {
      return null;
    }
    if (polar) {
      final chroma = first;
      final angle = second * math.pi / 180;
      first = chroma * math.cos(angle);
      second = chroma * math.sin(angle);
    }
    final l = (lightness + 0.3963377774 * first + 0.2158037573 * second);
    final m = (lightness - 0.1055613458 * first - 0.0638541728 * second);
    final n = (lightness - 0.0894841775 * first - 1.2914855480 * second);
    final cl = l * l * l;
    final cm = m * m * m;
    final cn = n * n * n;
    return _linearRgb(
      4.0767416621 * cl - 3.3077115913 * cm + 0.2309699292 * cn,
      -1.2684380046 * cl + 2.6097574011 * cm - 0.3413193965 * cn,
      -0.0041960863 * cl - 0.7034186147 * cm + 1.7076147010 * cn,
      alpha,
    );
  }

  static int? _lab(String inner, {required bool polar}) {
    final parts = _components(inner);
    if (parts.length < 3) return null;
    final lightness = _component(parts[0], 100);
    var first = _component(parts[1], switch (polar) {
      true => 150,
      false => 125,
    });
    var second = switch (polar) {
      true => _hue(parts[2]),
      false => _component(parts[2], 125),
    };
    final alpha = _alpha(parts.skip(3).toList());
    if (lightness == null || first == null || second == null || alpha == null) {
      return null;
    }
    if (polar) {
      final chroma = first;
      final angle = second * math.pi / 180;
      first = chroma * math.cos(angle);
      second = chroma * math.sin(angle);
    }
    const epsilon = 216 / 24389;
    const kappa = 24389 / 27;
    final fy = (lightness + 16) / 116;
    final fx = first / 500 + fy;
    final fz = fy - second / 200;
    final xr = switch (fx * fx * fx > epsilon) {
      true => fx * fx * fx,
      false => (116 * fx - 16) / kappa,
    };
    final yr = switch (lightness > kappa * epsilon) {
      true => fy * fy * fy,
      false => lightness / kappa,
    };
    final zr = switch (fz * fz * fz > epsilon) {
      true => fz * fz * fz,
      false => (116 * fz - 16) / kappa,
    };
    // D50 white point, then to linear sRGB.
    final x = xr * 0.96422;
    final y = yr;
    final z = zr * 0.82521;
    return _linearRgb(
      3.1338561 * x - 1.6168667 * y - 0.4906146 * z,
      -0.9787684 * x + 1.9161415 * y + 0.0334540 * z,
      0.0719453 * x - 0.2289914 * y + 1.4052427 * z,
      alpha,
    );
  }

  static int? _colorFunction(String inner) {
    final parts = _components(inner);
    if (parts.length < 4) return null;
    final space = parts.first;
    final values = <double>[];
    for (final part in parts.skip(1).take(3)) {
      final value = _component(part, 1);
      if (value == null) return null;
      values.add(value);
    }
    final alpha = _alpha(parts.skip(4).toList());
    if (alpha == null) return null;
    switch (space) {
      case 'srgb':
        return argb(
          alpha,
          _byte(values[0]),
          _byte(values[1]),
          _byte(values[2]),
        );
      case 'srgb-linear':
        return _linearRgb(values[0], values[1], values[2], alpha);
      case 'display-p3':
        final r = _decode(values[0]);
        final g = _decode(values[1]);
        final b = _decode(values[2]);
        final x = 0.4865709486 * r + 0.2656676932 * g + 0.1982172852 * b;
        final y = 0.2289745641 * r + 0.6917385218 * g + 0.0792869141 * b;
        final z = 0.0451133819 * g + 1.0439443689 * b;
        return _linearRgb(
          3.2409699419 * x - 1.5373831776 * y - 0.4986107603 * z,
          -0.9692436363 * x + 1.8759675015 * y + 0.0415550574 * z,
          0.0556300797 * x - 0.2039769589 * y + 1.0569715142 * z,
          alpha,
        );
    }
    return null;
  }

  static double _decode(double value) => switch (value.abs() <= 0.04045) {
    true => value / 12.92,
    false =>
      math.pow((value.abs() + 0.055) / 1.055, 2.4).toDouble() * value.sign,
  };

  static int _byte(double value) => (value * 255).round().clamp(0, 255);

  /// Gamma encodes linear sRGB and clips it to the gamut.
  static int _linearRgb(double r, double g, double b, int alpha) {
    int encode(double linear) {
      final clipped = linear.clamp(0.0, 1.0);
      final encoded = switch (clipped <= 0.0031308) {
        true => 12.92 * clipped,
        false => 1.055 * math.pow(clipped, 1 / 2.4) - 0.055,
      };
      return _byte(encoded);
    }

    return argb(alpha, encode(r), encode(g), encode(b));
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
    // The comma syntax takes three numbers or three percentages, never a
    // mix, as Chrome reads it; the space syntax takes either in any slot.
    final legacy = inner.contains(',');
    final percents = parts.take(3).where((part) => part.endsWith('%')).length;
    if (legacy && percents != 0 && percents != 3) return null;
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

  /// The CSS number [text] spells, held to the range Chrome keeps numbers
  /// in, so a channel of `1e3864` is full rather than infinite; `null` when
  /// it is none, as `NaN` and `Infinity` are not.
  static double? _number(String text) {
    final value = double.tryParse(text);
    if (value == null || value.isNaN) return null;
    if (!text.contains(_digit)) return null;
    return value.clamp(-_largest, _largest);
  }

  static final RegExp _digit = RegExp('[0-9]');

  /// The largest single-precision float, where Chrome holds CSS numbers.
  static const double _largest = 3.4028234663852886e38;

  static int? _channel(String part) {
    if (part.endsWith('%')) {
      final percent = _number(part.substring(0, part.length - 1));
      if (percent == null) return null;
      return (percent * 255 / 100).round().clamp(0, 255);
    }
    final number = _number(part);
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
      final percent = _number(token.substring(0, token.length - 1));
      if (percent == null) return null;
      return (percent * 255 / 100).round().clamp(0, 255);
    }
    final number = _number(token);
    if (number == null) return null;
    return (number * 255).round().clamp(0, 255);
  }

  static int? _hsl(String inner) {
    final parts = _components(inner);
    if (parts.length < 3) return null;
    final hueText = parts[0].replaceAll('deg', '');
    final hue = _number(hueText);
    final saturation = _number(parts[1].replaceAll('%', ''));
    final lightness = _number(parts[2].replaceAll('%', ''));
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
