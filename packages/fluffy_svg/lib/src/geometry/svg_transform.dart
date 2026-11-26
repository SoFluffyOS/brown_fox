import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_css/fluffy_css.dart';

/// A 2D affine transform `[a c e; b d f; 0 0 1]`.
final class Affine {
  /// The matrix `[a c e; b d f; 0 0 1]` of an SVG `transform`.
  const Affine(this.a, this.b, this.c, this.d, this.e, this.f);

  /// The matrix that moves nothing.
  static const Affine identity = Affine(1, 0, 0, 1, 0, 0);

  /// The x scale.
  final double a;

  /// The y skew.
  final double b;

  /// The x skew.
  final double c;

  /// The y scale.
  final double d;

  /// The x translation.
  final double e;

  /// The y translation.
  final double f;

  /// Whether this moves nothing.
  bool get isIdentity =>
      this == identity ||
      (a == 1 && b == 0 && c == 0 && d == 1 && e == 0 && f == 0);

  /// This transform applied after [other]: `this * other`.
  Affine multiply(Affine other) => Affine(
    a * other.a + c * other.b,
    b * other.a + d * other.b,
    a * other.c + c * other.d,
    b * other.c + d * other.d,
    a * other.e + c * other.f + e,
    b * other.e + d * other.f + f,
  );

  /// The transform that undoes this one, or `null` when it is singular.
  Affine? inverse() {
    final determinant = a * d - b * c;
    if (determinant.abs() < 1e-12) return null;
    return Affine(
      d / determinant,
      -b / determinant,
      -c / determinant,
      a / determinant,
      (c * f - d * e) / determinant,
      (b * e - a * f) / determinant,
    );
  }

  /// The point ([x], [y]) moved by this matrix.
  (double, double) apply(double x, double y) =>
      (a * x + c * y + e, b * x + d * y + f);

  /// The column-major 4x4 matrix `Canvas.transform` takes.
  Float64List toMatrix4() => Float64List.fromList([
    a,
    b,
    0,
    0,
    c,
    d,
    0,
    0,
    0,
    0,
    1,
    0,
    e,
    f,
    0,
    1,
  ]);

  /// A move by ([x], [y]).
  static Affine translate(double x, double y) => Affine(1, 0, 0, 1, x, y);

  /// A scale by [x] across and [y] down.
  static Affine scale(double x, double y) => Affine(x, 0, 0, y, 0, 0);

  /// A turn by [degrees] about the origin.
  static Affine rotate(double degrees) {
    final radians = degrees * math.pi / 180;
    final cosine = math.cos(radians);
    final sine = math.sin(radians);
    return Affine(cosine, sine, -sine, cosine, 0, 0);
  }

  /// Lists [parse] read since the process started; for tests.
  static int generalParses = 0;

  /// Parses an SVG `transform` attribute or a CSS `transform` value:
  /// `translate()`, `scale()`, `rotate()`, `skewX()`, `skewY()`, `matrix()`
  /// and the CSS axis forms. Unknown functions are skipped. Translations
  /// take `calc()`, `min()`, `max()` and `clamp()` of lengths and
  /// percentages, as CSS writes them.
  static Affine parse(
    String text, {
    double width = 0,
    double height = 0,
    double fontSize = 16,
    double rootFontSize = 16,
  }) {
    generalParses++;
    var result = identity;
    visitFunctions(
      text,
      fontSize: fontSize,
      rootFontSize: rootFontSize,
      (name, value, length) {
        result = result.multiply(step(name, value, length, width, height));
      },
    );
    return result;
  }

  /// The transform list of an SVG `transform`, `gradientTransform` or
  /// `patternTransform` attribute, which, unlike CSS, lets white space stand
  /// between a function's name and its parenthesis.
  static Affine parseAttribute(String text) =>
      _plainList(text) ?? parse(text.replaceAll(_spaceBeforeParenthesis, '('));

  /// [text] read as a list of functions whose arguments are plain numbers,
  /// as nearly every `transform` attribute is, without the regular
  /// expressions [parse] reads units and math functions with; `null` when
  /// something else is there.
  static Affine? _plainList(String text) {
    final length = text.length;
    final arguments = <double>[];
    var result = identity;
    var at = 0;
    while (true) {
      at = _afterSpaces(text, at, commas: true);
      if (at >= length) return result;
      final nameStart = at;
      while (at < length && _isLetter(text.codeUnitAt(at))) {
        at++;
      }
      if (at == nameStart) return null;
      final name = text.substring(nameStart, at).toLowerCase();
      at = _afterSpaces(text, at, commas: false);
      if (at >= length || text.codeUnitAt(at) != 0x28) return null;
      at++;
      arguments.clear();
      while (true) {
        at = _afterSpaces(text, at, commas: true);
        if (at >= length) return null;
        if (text.codeUnitAt(at) == 0x29) break;
        final end = _plainNumberEnd(text, at);
        if (end < 0) return null;
        final number = double.tryParse(text.substring(at, end));
        if (number == null) return null;
        // A number past the range of a float makes the list an error, which
        // Chrome draws as no transform.
        if (!(number.abs() <= _floatMax)) return identity;
        arguments.add(number);
        at = end;
      }
      at++;
      double value(int index, double fallback) =>
          switch (index < arguments.length) {
            true => arguments[index],
            false => fallback,
          };
      double plainLength(int index, double basis) => value(index, 0);
      final known = _plainFunctions.contains(name);
      if (!known) return null;
      result = result.multiply(step(name, value, plainLength, 0, 0));
    }
  }

  /// The largest single-precision float, past which Chrome reads no number.
  static const double _floatMax = 3.4028234663852886e38;

  static const Set<String> _plainFunctions = {
    'translate',
    'scale',
    'rotate',
    'skewx',
    'skewy',
    'matrix',
  };

  static bool _isLetter(int unit) =>
      (unit >= 0x61 && unit <= 0x7a) || (unit >= 0x41 && unit <= 0x5a);

  static int _afterSpaces(String text, int from, {required bool commas}) {
    var at = from;
    while (at < text.length) {
      final unit = text.codeUnitAt(at);
      final space =
          unit == 0x20 ||
          unit == 0x09 ||
          unit == 0x0A ||
          unit == 0x0D ||
          unit == 0x0C ||
          (commas && unit == 0x2C);
      if (!space) break;
      at++;
    }
    return at;
  }

  /// Where the plain number at [from] ends, or -1 when there is none or a
  /// unit follows it.
  static int _plainNumberEnd(String text, int from) {
    final length = text.length;
    var at = from;
    if (at < length) {
      final sign = text.codeUnitAt(at);
      if (sign == 0x2B || sign == 0x2D) at++;
    }
    var digits = 0;
    while (at < length && _isDigit(text.codeUnitAt(at))) {
      at++;
      digits++;
    }
    if (at < length && text.codeUnitAt(at) == 0x2E) {
      at++;
      while (at < length && _isDigit(text.codeUnitAt(at))) {
        at++;
        digits++;
      }
    }
    if (digits == 0) return -1;
    if (at < length && (text.codeUnitAt(at) | 0x20) == 0x65) {
      var exponent = at + 1;
      if (exponent < length) {
        final sign = text.codeUnitAt(exponent);
        if (sign == 0x2B || sign == 0x2D) exponent++;
      }
      final exponentStart = exponent;
      while (exponent < length && _isDigit(text.codeUnitAt(exponent))) {
        exponent++;
      }
      if (exponent == exponentStart) return -1;
      at = exponent;
    }
    final unitFollows =
        at < length &&
        (_isLetter(text.codeUnitAt(at)) || text.codeUnitAt(at) == 0x25);
    if (unitFollows) return -1;
    return at;
  }

  static bool _isDigit(int unit) => unit >= 0x30 && unit <= 0x39;

  static final RegExp _spaceBeforeParenthesis = RegExp(r'\s+\(');

  /// Calls [visit] with each function of the transform list [text], in
  /// order: its name in lower case, its arguments as numbers through
  /// `value`, with a fallback for one left out, and as lengths through
  /// `length`, percentages of a basis and em of [fontSize]. Translations
  /// take `calc()`, `min()`, `max()` and `clamp()` of lengths and
  /// percentages, as CSS writes them; `none` is an infinite length.
  static void visitFunctions(
    String text,
    void Function(
      String name,
      double Function(int index, double fallback) value,
      double Function(int index, double basis) length,
    )
    visit, {
    double fontSize = 16,
    double rootFontSize = 16,
  }) {
    for (final (name, inner) in _functions(text)) {
      final arguments = _arguments(inner);
      double value(int index, double fallback) {
        if (index >= arguments.length) return fallback;
        return _number(arguments[index]);
      }

      // Lengths in translate: percentages are of the box, em of the font.
      double length(int index, double basis) {
        if (index >= arguments.length) return 0;
        final token = arguments[index];
        final hasMath = token.contains('(');
        if (hasMath) {
          return _mathLength(token, basis, fontSize, rootFontSize);
        }
        if (token.endsWith('%')) {
          return (double.tryParse(token.substring(0, token.length - 1)) ?? 0) *
              basis /
              100;
        }
        if (token.endsWith('rem')) {
          return (double.tryParse(token.substring(0, token.length - 3)) ?? 0) *
              rootFontSize;
        }
        if (token.endsWith('em')) {
          return (double.tryParse(token.substring(0, token.length - 2)) ?? 0) *
              fontSize;
        }
        if (token.toLowerCase() == 'none') return double.infinity;
        return _number(token);
      }

      visit(name, value, length);
    }
  }

  /// One transform function [name] (lower case), reading its arguments
  /// through [value], with a fallback for one left out, and its lengths
  /// through [length], against the box [width] or [height].
  static Affine step(
    String name,
    double Function(int index, double fallback) value,
    double Function(int index, double basis) length,
    double width,
    double height,
  ) => switch (name) {
    'translate' => translate(length(0, width), length(1, height)),
    'translate3d' => translate(length(0, width), length(1, height)),
    'translatex' => translate(length(0, width), 0),
    'translatey' => translate(0, length(0, height)),
    'scale3d' => scale(value(0, 1), value(1, 1)),
    'matrix3d' => Affine(
      value(0, 1),
      value(1, 0),
      value(4, 0),
      value(5, 1),
      value(12, 0),
      value(13, 0),
    ),
    'scale' => scale(value(0, 1), value(1, value(0, 1))),
    'scalex' => scale(value(0, 1), 1),
    'scaley' => scale(1, value(0, 1)),
    'rotate' ||
    'rotatez' => _rotateAbout(value(0, 0), value(1, 0), value(2, 0)),
    'skewx' => Affine(1, 0, math.tan(value(0, 0) * math.pi / 180), 1, 0, 0),
    'skewy' => Affine(1, math.tan(value(0, 0) * math.pi / 180), 0, 1, 0, 0),
    'matrix' => Affine(
      value(0, 1),
      value(1, 0),
      value(2, 0),
      value(3, 1),
      value(4, 0),
      value(5, 0),
    ),
    _ => identity,
  };

  static Affine _rotateAbout(double degrees, double cx, double cy) {
    if (cx == 0 && cy == 0) return rotate(degrees);
    return translate(
      cx,
      cy,
    ).multiply(rotate(degrees)).multiply(translate(-cx, -cy));
  }

  /// The functions of a transform list as name (lower case) and the text
  /// between its parentheses, nested ones included.
  static List<(String, String)> _functions(String text) {
    final out = <(String, String)>[];
    var index = 0;
    while (index < text.length) {
      final open = text.indexOf('(', index);
      if (open < 0) break;
      var start = open;
      while (start > index && _isNameUnit(text.codeUnitAt(start - 1))) {
        start--;
      }
      final close = _closing(text, open);
      out.add((
        text.substring(start, open).toLowerCase(),
        text.substring(open + 1, close),
      ));
      index = close + 1;
    }
    return out;
  }

  /// The index of the parenthesis closing the one at [open], or the end.
  static int _closing(String text, int open) {
    var depth = 0;
    for (var index = open; index < text.length; index++) {
      final unit = text.codeUnitAt(index);
      if (unit == 0x28) depth++;
      if (unit == 0x29) depth--;
      if (depth == 0) return index;
    }
    return text.length;
  }

  static bool _isNameUnit(int unit) =>
      (unit >= 0x61 && unit <= 0x7a) ||
      (unit >= 0x41 && unit <= 0x5a) ||
      (unit >= 0x30 && unit <= 0x39) ||
      unit == 0x2d;

  static final RegExp _numberToken = RegExp(
    r'[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?[a-z%]*',
  );

  /// The arguments of one function: numbers with their units, as SVG lets
  /// them run together (`10-5`), and nested math functions kept whole.
  static List<String> _arguments(String inner) {
    final out = <String>[];
    var index = 0;
    void plain(String part) {
      for (final match in _numberToken.allMatches(part)) {
        out.add(match.group(0) ?? '');
      }
      if (part.trim().toLowerCase() == 'none') out.add('none');
    }

    while (index < inner.length) {
      final open = inner.indexOf('(', index);
      if (open < 0) break;
      var start = open;
      while (start > index && _isNameUnit(inner.codeUnitAt(start - 1))) {
        start--;
      }
      plain(inner.substring(index, start));
      final close = _closing(inner, open);
      out.add(inner.substring(start, math.min(close + 1, inner.length)));
      index = close + 1;
    }
    if (index < inner.length) plain(inner.substring(index));
    return out;
  }

  /// A math function of lengths and percentages in pixels, percentages of
  /// [basis].
  static double _mathLength(
    String token,
    double basis,
    double fontSize,
    double rootFontSize,
  ) {
    final parsed = ValueParser.length(token);
    if (parsed == null) return 0;
    if (parsed.math case final expression?) {
      return expression.resolved(fontSize, rootFontSize, 0, 0).evaluate(basis);
    }
    return parsed.percent * basis / 100 +
        parsed.resolvePx(
          fontSize: fontSize,
          rootFontSize: rootFontSize,
          viewportWidth: 0,
          viewportHeight: 0,
        );
  }

  static final RegExp _numberWithUnit = RegExp(
    r'^([+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)([a-z%]*)$',
  );

  static double _number(String token) {
    final match = _numberWithUnit.firstMatch(token);
    if (match == null) return _mathNumber(token);
    final number = double.tryParse(match.group(1) ?? '') ?? 0;
    return angleOrNumber(number, match.group(2) ?? '');
  }

  /// A math function of angles or numbers, such as
  /// `calc(-11deg + -1 * 6deg * 0)`, in degrees or as a number; 0 for one
  /// that does not come to either.
  static double _mathNumber(String token) {
    if (!MathFold.startsMath(token)) return 0;
    final result = MathFold.evaluate(token);
    if (result == null) return 0;
    return switch (result.unit) {
      '' || 'deg' => result.value,
      '%' => result.value / 100,
      _ => 0,
    };
  }

  /// [number] in degrees when [unit] is an angle unit, else as it is.
  static double angleOrNumber(double number, String unit) => switch (unit) {
    'rad' => number * 180 / math.pi,
    'turn' => number * 360,
    'grad' => number * 0.9,
    '%' => number / 100,
    _ => number,
  };
}
