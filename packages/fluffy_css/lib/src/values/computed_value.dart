import 'dart:math' as math;

import 'package:fluffy_css/src/values/css_color.dart';
import 'package:fluffy_css/src/values/named_colors.dart';
import 'package:fluffy_css/src/values/shorthand_order.dart';
import 'package:fluffy_css/src/values/specified_value.dart';

/// Values the way `getComputedStyle` writes them: colors resolved to
/// `rgb()`, lengths in pixels, a transform as its matrix, and a shadow with
/// its color first.
abstract final class ComputedValue {
  /// [argb] as `rgb()` or `rgba()`.
  static String color(int argb) {
    final alpha = (argb >> 24) & 0xFF;
    final red = (argb >> 16) & 0xFF;
    final green = (argb >> 8) & 0xFF;
    final blue = argb & 0xFF;
    if (alpha == 255) return 'rgb($red, $green, $blue)';
    return 'rgba($red, $green, $blue, ${_alpha(alpha)})';
  }

  static String _alpha(int alpha) {
    for (final places in const [2, 3]) {
      final written = double.parse((alpha / 255).toStringAsFixed(places));
      if ((written * 255).round() == alpha) return _number(written);
    }
    return _number(alpha / 255);
  }

  /// [number] with up to six significant digits and no trailing zeros.
  static String _number(double number) {
    if (number == number.truncateToDouble() && number.abs() < 1e15) {
      return number.toInt().toString();
    }
    final text = number.toStringAsPrecision(6);
    if (text.contains('e')) {
      final parts = text.split('e');
      var mantissa = parts[0];
      if (mantissa.contains('.')) {
        mantissa = mantissa.replaceFirst(RegExp(r'0+$'), '');
        mantissa = mantissa.replaceFirst(RegExp(r'\.$'), '');
      }
      return '${mantissa}e${parts[1]}';
    }
    var end = text.length;
    while (end > 0 && text.codeUnitAt(end - 1) == 0x30) {
      end--;
    }
    if (end > 0 && text.codeUnitAt(end - 1) == 0x2E) end--;
    return text.substring(0, end);
  }

  static final RegExp _colorToken = RegExp(
    r'''url\([^)]*\)|"[^"]*"|'[^']*'|#[0-9a-fA-F]{3,8}(?![\w-])|'''
    r'(?:rgba?|hsla?|hwb)\([^()]*\)|[A-Za-z][A-Za-z-]*|,\s*',
  );

  /// [text] with every color in it, whether a name, a hex number or a color
  /// function, written as `rgb()`; `currentcolor` is [currentColor].
  static String colors(String text, {required int currentColor}) {
    return text.replaceAllMapped(_colorToken, (match) {
      final token = match.group(0) ?? '';
      final lower = token.toLowerCase();
      if (token.startsWith(',')) return ', ';
      if (lower.startsWith('url(') ||
          token.startsWith('"') ||
          token.startsWith("'")) {
        return token;
      }
      if (lower == 'currentcolor') return color(currentColor);
      if (lower == 'transparent') return 'rgba(0, 0, 0, 0)';
      final isNamed = namedColors.containsKey(lower);
      final isColor =
          isNamed ||
          lower.startsWith('#') ||
          lower.startsWith(RegExp(r'(rgb|rgba|hsl|hsla|hwb)\('));
      if (!isColor) return token;
      final argb = CssColor.parse(lower);
      if (argb == null) return token;
      return color(argb);
    });
  }

  /// The shadows in [specified] as a computed style lists them: the color,
  /// then the lengths in pixels with a blur radius always, then `inset`.
  static String shadows(
    String specified, {
    required int currentColor,
    required double fontSize,
    required bool text,
  }) {
    if (specified == 'none') return specified;
    final layers = <String>[];
    for (final layer in ShorthandOrder.split(specified, commas: true)) {
      String? colorText;
      var inset = false;
      final lengths = <String>[];
      for (final token in ShorthandOrder.split(layer)) {
        final lower = token.toLowerCase();
        if (lower == 'inset') {
          inset = true;
          continue;
        }
        final px = _lengthPx(lower, fontSize);
        if (px != null) {
          lengths.add('${_number(px)}px');
          continue;
        }
        colorText = colors(token, currentColor: currentColor);
      }
      if (lengths.length < 2) return specified;
      while (lengths.length < 3) {
        lengths.add('0px');
      }
      if (!text && lengths.length < 4) lengths.add('0px');
      layers.add(
        [
          colorText ?? color(currentColor),
          ...lengths,
          if (inset) 'inset',
        ].join(' '),
      );
    }
    return layers.join(', ');
  }

  static final RegExp _length = RegExp(
    r'^([+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?)(px|em|rem|pt|pc|cm|mm|in|q)?$',
  );

  /// [token] as a number of pixels, or `null` when it is not a length that
  /// needs no box to work out.
  static double? _lengthPx(String token, double fontSize) {
    final match = _length.firstMatch(token);
    if (match == null) return null;
    final value = double.tryParse(match.group(1) ?? '');
    if (value == null) return null;
    final unit = match.group(2) ?? '';
    if (unit.isEmpty && value != 0) return null;
    return switch (unit) {
      'em' => value * fontSize,
      'rem' => value * 16,
      'pt' => value * 96 / 72,
      'pc' => value * 16,
      'cm' => value * 96 / 2.54,
      'mm' => value * 96 / 25.4,
      'in' => value * 96,
      'q' => value * 96 / 101.6,
      _ => value,
    };
  }

  static double? _angle(String token) {
    final match = RegExp(
      r'^([+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?)(deg|rad|grad|turn)?$',
    ).firstMatch(token);
    if (match == null) return null;
    final value = double.tryParse(match.group(1) ?? '');
    if (value == null) return null;
    final unit = match.group(2) ?? '';
    if (unit.isEmpty && value != 0) return null;
    return switch (unit) {
      'rad' => value,
      'grad' => value * math.pi / 200,
      'turn' => value * 2 * math.pi,
      _ => value * math.pi / 180,
    };
  }

  /// The matrix of the transform list [specified], as `matrix()` or
  /// `matrix3d()`, or `null` when it needs the box to work out and there is
  /// none: translations in percentages are of the border box [width] by
  /// [height].
  static String? transform(
    String specified, {
    required double fontSize,
    double? width,
    double? height,
  }) {
    if (specified == 'none') return specified;
    var matrix = _identity();
    var threeD = false;
    for (final call in ShorthandOrder.split(specified)) {
      final open = call.indexOf('(');
      if (open <= 0 || !call.endsWith(')')) return null;
      final name = call.substring(0, open).toLowerCase();
      final args = ShorthandOrder.split(
        call.substring(open + 1, call.length - 1).replaceAll(',', ' '),
      );
      double? length(int index, [double? basis]) {
        if (index >= args.length) return 0;
        final token = args[index].toLowerCase();
        if (basis != null && token.endsWith('%')) {
          final percent = double.tryParse(token.substring(0, token.length - 1));
          if (percent == null) return null;
          return percent * basis / 100;
        }
        return _lengthPx(token, fontSize);
      }

      double? number(int index, double fallback) {
        if (index >= args.length) return fallback;
        final token = args[index];
        if (!token.endsWith('%')) return double.tryParse(token);
        final percent = double.tryParse(token.substring(0, token.length - 1));
        if (percent == null) return null;
        return percent / 100;
      }

      double? angle(int index) {
        if (index >= args.length) return 0;
        return _angle(args[index].toLowerCase());
      }

      List<double>? step;
      switch (name) {
        case 'translate':
          final x = length(0, width);
          final y = length(1, height);
          if (x == null || y == null) return null;
          step = _translate(x, y, 0);
        case 'translatex':
          final x = length(0, width);
          if (x == null) return null;
          step = _translate(x, 0, 0);
        case 'translatey':
          final y = length(0, height);
          if (y == null) return null;
          step = _translate(0, y, 0);
        case 'translatez':
          final z = length(0);
          if (z == null) return null;
          threeD = true;
          step = _translate(0, 0, z);
        case 'translate3d':
          final x = length(0, width);
          final y = length(1, height);
          final z = length(2);
          if (x == null || y == null || z == null) return null;
          threeD = true;
          step = _translate(x, y, z);
        case 'scale':
          final x = number(0, 1);
          final y = number(1, x ?? 1);
          if (x == null || y == null) return null;
          step = _scale(x, y, 1);
        case 'scalex':
          final x = number(0, 1);
          if (x == null) return null;
          step = _scale(x, 1, 1);
        case 'scaley':
          final y = number(0, 1);
          if (y == null) return null;
          step = _scale(1, y, 1);
        case 'scalez':
          final z = number(0, 1);
          if (z == null) return null;
          threeD = true;
          step = _scale(1, 1, z);
        case 'scale3d':
          final x = number(0, 1);
          final y = number(1, 1);
          final z = number(2, 1);
          if (x == null || y == null || z == null) return null;
          threeD = true;
          step = _scale(x, y, z);
        case 'rotate' || 'rotatez':
          final radians = angle(0);
          if (radians == null) return null;
          step = _rotate(0, 0, 1, radians);
        case 'rotatex' || 'rotatey':
          final radians = angle(0);
          if (radians == null) return null;
          threeD = true;
          step = switch (name) {
            'rotatex' => _rotate(1, 0, 0, radians),
            _ => _rotate(0, 1, 0, radians),
          };
        case 'rotate3d':
          final x = number(0, 0);
          final y = number(1, 0);
          final z = number(2, 0);
          final radians = angle(3);
          if (x == null || y == null || z == null || radians == null) {
            return null;
          }
          threeD = true;
          step = _rotate(x, y, z, radians);
        case 'skew':
          final x = angle(0);
          final y = angle(1);
          if (x == null || y == null) return null;
          step = _skew(x, y);
        case 'skewx':
          final x = angle(0);
          if (x == null) return null;
          step = _skew(x, 0);
        case 'skewy':
          final y = angle(0);
          if (y == null) return null;
          step = _skew(0, y);
        case 'perspective':
          final distance = length(0);
          if (distance == null) return null;
          threeD = true;
          step = _perspective(distance);
        case 'matrix':
          final values = [for (final arg in args) double.tryParse(arg)];
          if (values.length != 6 || values.contains(null)) return null;
          final [a, b, c, d, e, f] = [for (final value in values) value ?? 0];
          step = [a, b, 0, 0, c, d, 0, 0, 0, 0, 1, 0, e, f, 0, 1];
        case 'matrix3d':
          final values = [for (final arg in args) double.tryParse(arg)];
          if (values.length != 16 || values.contains(null)) return null;
          threeD = true;
          step = [for (final value in values) value ?? 0];
        default:
          return null;
      }
      matrix = _multiply(matrix, step);
    }
    String written(double value) {
      final clean = switch (value.abs() < 1e-10) {
        true => 0.0,
        false => value,
      };
      return _number(clean);
    }

    if (threeD) {
      return 'matrix3d(${matrix.map(written).join(', ')})';
    }
    final [a, b, _, _, c, d, _, _, _, _, _, _, e, f, _, _] = matrix;
    return 'matrix(${[a, b, c, d, e, f].map(written).join(', ')})';
  }

  static List<double> _identity() => [
    1, 0, 0, 0, //
    0, 1, 0, 0,
    0, 0, 1, 0,
    0, 0, 0, 1,
  ];

  static List<double> _translate(double x, double y, double z) => [
    1, 0, 0, 0, //
    0, 1, 0, 0,
    0, 0, 1, 0,
    x, y, z, 1,
  ];

  static List<double> _scale(double x, double y, double z) => [
    x, 0, 0, 0, //
    0, y, 0, 0,
    0, 0, z, 0,
    0, 0, 0, 1,
  ];

  static List<double> _skew(double x, double y) => [
    1, math.tan(y), 0, 0, //
    math.tan(x), 1, 0, 0,
    0, 0, 1, 0,
    0, 0, 0, 1,
  ];

  static List<double> _perspective(double distance) => [
    1, 0, 0, 0, //
    0, 1, 0, 0,
    0,
    0,
    1,
    switch (distance == 0) {
      true => 0.0,
      false => -1 / distance,
    },
    0, 0, 0, 1,
  ];

  static List<double> _rotate(double x, double y, double z, double radians) {
    final length = math.sqrt(x * x + y * y + z * z);
    if (length == 0) return _identity();
    final ux = x / length;
    final uy = y / length;
    final uz = z / length;
    final sin = math.sin(radians / 2);
    final cos = math.cos(radians / 2);
    final qx = ux * sin;
    final qy = uy * sin;
    final qz = uz * sin;
    final qw = cos;
    return [
      1 - 2 * (qy * qy + qz * qz), 2 * (qx * qy + qz * qw),
      2 * (qx * qz - qy * qw), 0, //
      2 * (qx * qy - qz * qw), 1 - 2 * (qx * qx + qz * qz),
      2 * (qy * qz + qx * qw), 0,
      2 * (qx * qz + qy * qw), 2 * (qy * qz - qx * qw),
      1 - 2 * (qx * qx + qy * qy), 0,
      0, 0, 0, 1,
    ];
  }

  /// [left] then [right], both column-major, as the transform list applies
  /// them: the later function acts first on a point.
  static List<double> _multiply(List<double> left, List<double> right) {
    final out = List<double>.filled(16, 0);
    for (var column = 0; column < 4; column++) {
      for (var row = 0; row < 4; row++) {
        var sum = 0.0;
        for (var k = 0; k < 4; k++) {
          sum += left[k * 4 + row] * right[column * 4 + k];
        }
        out[column * 4 + row] = sum;
      }
    }
    return out;
  }

  /// A family list with its names as a computed style writes them.
  static String families(String specified) {
    String doubled(String name) {
      final single =
          name.length >= 2 && name.startsWith("'") && name.endsWith("'");
      if (!single) return name;
      return '"${name.substring(1, name.length - 1).replaceAll('"', r'\"')}"';
    }

    final names = [
      for (final name in ShorthandOrder.split(specified, commas: true))
        doubled(name.trim()),
    ];
    return SpecifiedValue.families(names.join(', '));
  }

  static final RegExp _url = RegExp(
    r'''url\(\s*(?:"([^"]*)"|'([^']*)'|([^)]*?))\s*\)''',
  );

  /// [text] with each `url()` made absolute against [base] and written with
  /// double quotes.
  static String urls(String text, Uri? base) {
    return text.replaceAllMapped(_url, (match) {
      final target = match.group(1) ?? match.group(2) ?? match.group(3) ?? '';
      final resolved = switch (base) {
        final Uri root when target.isNotEmpty => _resolve(root, target),
        _ => target,
      };
      return 'url("${resolved.replaceAll('"', r'\"')}")';
    });
  }

  static String _resolve(Uri base, String target) {
    try {
      return base.resolve(target).toString();
    } on FormatException {
      return target;
    }
  }
}
