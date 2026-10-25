import 'dart:math' as math;

/// Relative colour syntax, `rgb(from <color> r g b / alpha)`: the origin
/// colour's channels in the function's own space, named by keywords that
/// the components may use as they are or inside `calc()`.
abstract final class RelativeColor {
  /// The colour [name]`(`[inner]`)`, where [inner] starts with `from`, or
  /// `null` when it does not parse. [parse] reads the origin and the
  /// resolved absolute colour.
  static int? resolve(String name, String inner, int? Function(String) parse) {
    final tokens = _tokens(inner.substring(4));
    if (tokens.length < 4) return null;
    final origin = parse(tokens.first);
    if (origin == null) return null;
    final channels = _channels(name, origin);
    if (channels == null) return null;
    final rest = tokens.sublist(1);
    final hasAlpha = rest.length == 5 && rest[3] == '/';
    if (rest.length != 3 && !hasAlpha) return null;
    final parts = <String>[];
    for (final token in [...rest.take(3), if (hasAlpha) rest[4]]) {
      final part = _component(token, channels);
      if (part == null) return null;
      parts.add(part);
    }
    final alpha = switch (hasAlpha) {
      true => parts[3],
      false => _number(channels['alpha'] ?? 1),
    };
    final base = switch (name) {
      'rgba' => 'rgb',
      'hsla' => 'hsl',
      _ => name,
    };
    return parse('$base(${parts[0]} ${parts[1]} ${parts[2]} / $alpha)');
  }

  /// Splits on spaces and `/` outside parentheses.
  static List<String> _tokens(String text) {
    final tokens = <String>[];
    final current = StringBuffer();
    var depth = 0;
    void flush() {
      if (current.isEmpty) return;
      tokens.add(current.toString());
      current.clear();
    }

    for (var index = 0; index < text.length; index++) {
      final char = text[index];
      final atTop = depth == 0;
      switch (char) {
        case '(':
          depth++;
          current.write(char);
        case ')':
          depth--;
          current.write(char);
        case ' ' || '\t' || '\n' when atTop:
          flush();
        case '/' when atTop:
          flush();
          tokens.add('/');
        default:
          current.write(char);
      }
    }
    flush();
    return tokens;
  }

  /// A component: a channel keyword, a `calc()` over channel keywords, or a
  /// literal the absolute colour function reads itself.
  static String? _component(String token, Map<String, double> channels) {
    if (channels[token] case final value?) return _number(value);
    if (token.startsWith('calc(') && token.endsWith(')')) {
      final value = _Calc(
        token.substring(5, token.length - 1),
        channels,
      ).evaluate();
      if (value == null) return null;
      return _number(value);
    }
    final isLiteral = token == 'none' || RegExp(r'^[-+]?[\d.]').hasMatch(token);
    return switch (isLiteral) {
      true => token,
      false => null,
    };
  }

  static String _number(double value) {
    if (value.abs() < 1e-9) return '0';
    return value.toStringAsFixed(6);
  }

  /// The channels of [argb] in the space of the function [name].
  static Map<String, double>? _channels(String name, int argb) {
    final alpha = ((argb >> 24) & 0xFF) / 255;
    final red = ((argb >> 16) & 0xFF) / 255;
    final green = ((argb >> 8) & 0xFF) / 255;
    final blue = (argb & 0xFF) / 255;
    switch (name) {
      case 'rgb' || 'rgba':
        return {
          'r': red * 255,
          'g': green * 255,
          'b': blue * 255,
          'alpha': alpha,
        };
      case 'hsl' || 'hsla':
        final (hue, saturation, lightness) = _hsl(red, green, blue);
        return {'h': hue, 's': saturation, 'l': lightness, 'alpha': alpha};
      case 'hwb':
        final (hue, _, _) = _hsl(red, green, blue);
        final white = math.min(red, math.min(green, blue));
        final black = 1 - math.max(red, math.max(green, blue));
        return {'h': hue, 'w': white * 100, 'b': black * 100, 'alpha': alpha};
      case 'oklab' || 'oklch':
        final (l, a, b) = _oklab(red, green, blue);
        return _labChannels(name == 'oklch', l, a, b, alpha);
      case 'lab' || 'lch':
        final (l, a, b) = _lab(red, green, blue);
        return _labChannels(name == 'lch', l, a, b, alpha);
    }
    return null;
  }

  static Map<String, double> _labChannels(
    bool polar,
    double lightness,
    double a,
    double b,
    double alpha,
  ) {
    if (!polar) return {'l': lightness, 'a': a, 'b': b, 'alpha': alpha};
    final chroma = math.sqrt(a * a + b * b);
    final hue = (math.atan2(b, a) * 180 / math.pi + 360) % 360;
    return {'l': lightness, 'c': chroma, 'h': hue, 'alpha': alpha};
  }

  /// Hue in degrees, saturation and lightness out of 100.
  static (double, double, double) _hsl(double r, double g, double b) {
    final high = math.max(r, math.max(g, b));
    final low = math.min(r, math.min(g, b));
    final lightness = (high + low) / 2;
    final chroma = high - low;
    if (chroma == 0) return (0, 0, lightness * 100);
    final saturation = chroma / (1 - (2 * lightness - 1).abs());
    final sector = switch (high) {
      _ when high == r => ((g - b) / chroma) % 6,
      _ when high == g => (b - r) / chroma + 2,
      _ => (r - g) / chroma + 4,
    };
    return ((sector * 60 + 360) % 360, saturation * 100, lightness * 100);
  }

  static double _linear(double value) => switch (value <= 0.04045) {
    true => value / 12.92,
    false => math.pow((value + 0.055) / 1.055, 2.4).toDouble(),
  };

  static double _cbrt(double value) => switch (value < 0) {
    true => -math.pow(-value, 1 / 3).toDouble(),
    false => math.pow(value, 1 / 3).toDouble(),
  };

  static (double, double, double) _oklab(
    double red,
    double green,
    double blue,
  ) {
    final r = _linear(red);
    final g = _linear(green);
    final b = _linear(blue);
    final l = _cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    final m = _cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    final s = _cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    return (
      0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
      1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
      0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
    );
  }

  /// CIE Lab against the D50 white, as `lab()` reads it.
  static (double, double, double) _lab(double red, double green, double blue) {
    final r = _linear(red);
    final g = _linear(green);
    final b = _linear(blue);
    final x = (0.4360747 * r + 0.3850649 * g + 0.1430804 * b) / 0.96422;
    final y = 0.2225045 * r + 0.7168786 * g + 0.0606169 * b;
    final z = (0.0139322 * r + 0.0971045 * g + 0.7141733 * b) / 0.82521;
    const epsilon = 216 / 24389;
    const kappa = 24389 / 27;
    double f(double t) => switch (t > epsilon) {
      true => _cbrt(t),
      false => (kappa * t + 16) / 116,
    };
    final fx = f(x);
    final fy = f(y);
    final fz = f(z);
    return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz));
  }
}

/// `calc()` arithmetic over numbers and channel keywords.
final class _Calc {
  _Calc(this._text, this._channels);

  final String _text;
  final Map<String, double> _channels;
  var _index = 0;

  double? evaluate() {
    final value = _sum();
    _skipSpaces();
    if (_index != _text.length) return null;
    return value;
  }

  void _skipSpaces() {
    while (_index < _text.length && _text[_index] == ' ') {
      _index++;
    }
  }

  double? _sum() {
    var value = _product();
    while (value != null) {
      _skipSpaces();
      if (_index >= _text.length) return value;
      final operator = _text[_index];
      if (operator != '+' && operator != '-') return value;
      _index++;
      final right = _product();
      if (right == null) return null;
      value = switch (operator) {
        '+' => value + right,
        _ => value - right,
      };
    }
    return null;
  }

  double? _product() {
    var value = _factor();
    while (value != null) {
      _skipSpaces();
      if (_index >= _text.length) return value;
      final operator = _text[_index];
      if (operator != '*' && operator != '/') return value;
      _index++;
      final right = _factor();
      if (right == null) return null;
      value = switch (operator) {
        '*' => value * right,
        _ => switch (right == 0) {
          true => null,
          false => value / right,
        },
      };
    }
    return null;
  }

  double? _factor() {
    _skipSpaces();
    if (_index >= _text.length) return null;
    final char = _text[_index];
    if (char == '(') {
      _index++;
      final value = _sum();
      _skipSpaces();
      if (_index >= _text.length || _text[_index] != ')') return null;
      _index++;
      return value;
    }
    if (char == '-') {
      _index++;
      final value = _factor();
      if (value == null) return null;
      return -value;
    }
    final match = RegExp(
      r'\d*\.?\d+(?:e[-+]?\d+)?|[a-z]+',
    ).matchAsPrefix(_text, _index);
    if (match == null) return null;
    final word = match.group(0) ?? '';
    _index = match.end;
    return _channels[word] ?? double.tryParse(word);
  }
}
