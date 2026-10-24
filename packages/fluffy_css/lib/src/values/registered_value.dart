import 'package:fluffy_css/src/values/css_value.dart';
import 'package:fluffy_css/src/values/value_parser.dart';

/// What a length resolves against when a registered custom property
/// computes.
typedef LengthBasis = ({
  double fontSize,
  double rootFontSize,
  double viewportWidth,
  double viewportHeight,
});

/// The computed values of custom properties registered with `@property`:
/// a value of the registered syntax computes the way a standard property of
/// that type does, as `getComputedStyle` reports it.
abstract final class RegisteredValue {
  static final RegExp _dimension = RegExp(
    r'^([+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)([a-zA-Z%]*)$',
  );

  /// [text] computed for [syntax], or `null` when it does not match, which
  /// makes the property take its initial value.
  static String? compute(String syntax, String text, LengthBasis basis) {
    final value = text.trim();
    final grammar = syntax.trim();
    if (grammar == '*') return value;
    for (final alternative in grammar.split('|')) {
      final result = _component(alternative.trim(), value, basis);
      if (result != null) return result;
    }
    return null;
  }

  static String? _component(String component, String text, LengthBasis basis) {
    final (base, separator) = switch (component) {
      final list when list.endsWith('+') => (
        list.substring(0, list.length - 1),
        ' ',
      ),
      final list when list.endsWith('#') => (
        list.substring(0, list.length - 1),
        ', ',
      ),
      _ => (component, ''),
    };
    if (separator.isEmpty) return _single(base, text, basis);
    final parts = [
      for (final token in ValueParser.tokens(text))
        if (token != ',') token,
    ];
    if (parts.isEmpty) return null;
    final computed = <String>[];
    for (final part in parts) {
      final value = _single(base, part, basis);
      if (value == null) return null;
      computed.add(value);
    }
    return computed.join(separator);
  }

  static String? _single(String type, String text, LengthBasis basis) {
    switch (type) {
      case '<length>':
        final length = ValueParser.length(text);
        if (length == null || length.percent != 0) return null;
        if (length.math != null) return text;
        return '${format(_px(length, basis))}px';
      case '<percentage>':
        final length = ValueParser.length(text);
        if (length == null || length.math != null) return null;
        if (_px(length, basis) != 0) return null;
        final isZero = length.percent == 0 && !text.contains('%');
        if (isZero) return null;
        return '${format(length.percent)}%';
      case '<length-percentage>':
        final length = ValueParser.length(text);
        if (length == null) return null;
        if (length.math != null) return text;
        final px = _px(length, basis);
        final percent = length.percent;
        if (percent == 0) return '${format(px)}px';
        if (px == 0) return '${format(percent)}%';
        final sign = switch (px < 0) {
          true => '-',
          false => '+',
        };
        return 'calc(${format(percent)}% $sign ${format(px.abs())}px)';
      case '<number>':
        final number = ValueParser.number(text);
        if (number == null) return null;
        return format(number.number);
      case '<integer>':
        final number = ValueParser.number(text);
        if (number == null) return null;
        final isCalc = text.toLowerCase().startsWith('calc(');
        final whole = number.number == number.number.roundToDouble();
        if (!isCalc && !whole) return null;
        return format(number.number.roundToDouble());
      case '<color>':
        final color = ValueParser.color(text);
        if (color == null) return null;
        if (color.kind == ValueKind.currentColor) return 'currentcolor';
        return serializeColor(color.number.toInt());
      case '<angle>':
        return _unit(text, const {
          'deg': 1,
          'grad': 0.9,
          'rad': 57.29577951308232,
          'turn': 360,
        }, 'deg');
      case '<time>':
        return _unit(text, const {'s': 1, 'ms': 0.001}, 's');
      case '<resolution>':
        return _unit(text, const {
          'dppx': 1,
          'x': 1,
          'dpi': 1 / 96,
          'dpcm': 2.54 / 96,
        }, 'dppx');
      case '<custom-ident>':
        final reserved = switch (text.toLowerCase()) {
          'initial' || 'inherit' || 'unset' || 'revert' || 'default' => true,
          _ => false,
        };
        if (reserved || text.contains(RegExp(r'\s'))) return null;
        return text;
      case '<string>':
        final quoted =
            text.length >= 2 &&
            (text.startsWith('"') || text.startsWith("'")) &&
            text.endsWith(text[0]);
        if (!quoted) return null;
        return '"${text.substring(1, text.length - 1)}"';
      case '<url>' || '<image>' || '<transform-function>' || '<transform-list>':
        return text;
    }
    if (type.startsWith('<')) return null;
    return switch (text == type) {
      true => text,
      false => null,
    };
  }

  static double _px(CssValue length, LengthBasis basis) => length.resolvePx(
    fontSize: basis.fontSize,
    rootFontSize: basis.rootFontSize,
    viewportWidth: basis.viewportWidth,
    viewportHeight: basis.viewportHeight,
  );

  /// A dimension with one of [units], in the canonical [unit].
  static String? _unit(String text, Map<String, double> units, String unit) {
    final match = _dimension.firstMatch(text.trim().toLowerCase());
    if (match == null) return null;
    final value = double.tryParse(match.group(1) ?? '');
    final scale = units[match.group(2) ?? ''];
    if (value == null || scale == null) return null;
    return '${format(value * scale)}$unit';
  }

  /// A number the way browsers print one: at most six significant digits,
  /// without trailing zeros.
  static String format(double value) {
    if (value == value.roundToDouble() && value.abs() < 1e15) {
      return value.round().toString();
    }
    final short = double.parse(value.toStringAsPrecision(6));
    if (short == short.roundToDouble()) return short.round().toString();
    return short.toString();
  }

  /// `rgb()` or `rgba()`, as computed colors serialize.
  static String serializeColor(int argb) {
    final alpha = (argb >> 24) & 0xFF;
    final red = (argb >> 16) & 0xFF;
    final green = (argb >> 8) & 0xFF;
    final blue = argb & 0xFF;
    if (alpha == 255) return 'rgb($red, $green, $blue)';
    final opacity = (alpha / 255 * 1000).round() / 1000;
    return 'rgba($red, $green, $blue, ${format(opacity)})';
  }
}
