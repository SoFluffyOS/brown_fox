import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Where parsed path data goes: lines, curves and closes, in absolute
/// coordinates, arcs as cubic curves.
abstract interface class SvgPathSink {
  /// A new command of the path data starts; the segments until the next
  /// one belong to it (an arc gives several curves).
  void command();
  void moveTo(double x, double y);
  void lineTo(double x, double y);
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  );
  void quadraticBezierTo(double x1, double y1, double x2, double y2);
  void close();
}

final class _UiPathSink implements SvgPathSink {
  _UiPathSink(this.path);

  final ui.Path path;

  @override
  void command() {}

  @override
  void moveTo(double x, double y) => path.moveTo(x, y);

  @override
  void lineTo(double x, double y) => path.lineTo(x, y);

  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) => path.cubicTo(x1, y1, x2, y2, x3, y3);

  @override
  void quadraticBezierTo(double x1, double y1, double x2, double y2) =>
      path.quadraticBezierTo(x1, y1, x2, y2);

  @override
  void close() => path.close();
}

/// Turns SVG path data (`M10 10 L20 20 C... A... Z`) into a `ui.Path`.
/// Malformed data keeps what parsed before the error, as browsers do.
abstract final class SvgPathParser {
  /// The path of the path data [data].
  static ui.Path parse(String data) {
    final path = ui.Path();
    parseInto(data, _UiPathSink(path));
    return path;
  }

  /// The path the data [text] holds from [start] to [end], or `null` when
  /// it holds an `&` there (see [parseRange]).
  static ui.Path? parseSpan(String text, int start, int end) {
    final path = ui.Path();
    if (parseRange(text, start, end, _UiPathSink(path))) return path;
    return null;
  }

  /// Parses [data] into [sink].
  static void parseInto(String data, SvgPathSink sink) =>
      parseRange(data, 0, data.length, sink);

  /// Parses the path data [text] holds from [start] to [end] into [sink],
  /// as a document's attribute lies in its source, without copying it out.
  /// False when the data stopped at an `&`, which may be a character
  /// reference: the caller then parses the decoded value instead.
  static bool parseRange(String text, int start, int end, SvgPathSink sink) {
    final path = sink;
    final reader = _Reader(text, start, end);
    var x = 0.0;
    var y = 0.0;
    var startX = 0.0;
    var startY = 0.0;
    var lastControlX = 0.0;
    var lastControlY = 0.0;
    var previous = 0;
    var command = 0;
    final v = reader.values;
    while (true) {
      reader.skipSeparators();
      if (reader.atEnd) return true;
      final letter = reader.peekCommand();
      // Data must start with a moveto, or it is an error from the start.
      final startsWrong =
          command == 0 && letter != _upperM && letter != _lowerM;
      if (startsWrong) return reader.complete;
      if (letter != 0) {
        command = letter;
        reader.advance();
      } else if (command == 0) {
        return reader.complete;
      } else if (command == _upperM) {
        command = _upperL;
      } else if (command == _lowerM) {
        command = _lowerL;
      } else if (command == _upperZ || command == _lowerZ) {
        return reader.complete;
      }
      sink.command();
      // Lower-case letters are 0x20 above their capitals.
      final relative = command >= 0x61;
      final upper = command & ~0x20;
      final dx = switch (relative) {
        true => x,
        false => 0.0,
      };
      final dy = switch (relative) {
        true => y,
        false => 0.0,
      };
      switch (upper) {
        case _upperM:
          if (!reader.numbers(2)) return reader.complete;
          x = v[0] + dx;
          y = v[1] + dy;
          path.moveTo(x, y);
          startX = x;
          startY = y;
        case _upperL:
          if (!reader.numbers(2)) return reader.complete;
          x = v[0] + dx;
          y = v[1] + dy;
          path.lineTo(x, y);
        case _upperH:
          if (!reader.numbers(1)) return reader.complete;
          x = v[0] + dx;
          path.lineTo(x, y);
        case _upperV:
          if (!reader.numbers(1)) return reader.complete;
          y = v[0] + dy;
          path.lineTo(x, y);
        case _upperC:
          if (!reader.numbers(6)) return reader.complete;
          path.cubicTo(
            v[0] + dx,
            v[1] + dy,
            v[2] + dx,
            v[3] + dy,
            v[4] + dx,
            v[5] + dy,
          );
          lastControlX = v[2] + dx;
          lastControlY = v[3] + dy;
          x = v[4] + dx;
          y = v[5] + dy;
        case _upperS:
          if (!reader.numbers(4)) return reader.complete;
          final afterCurve = previous == _upperC || previous == _upperS;
          final c1x = switch (afterCurve) {
            true => 2 * x - lastControlX,
            false => x,
          };
          final c1y = switch (afterCurve) {
            true => 2 * y - lastControlY,
            false => y,
          };
          path.cubicTo(c1x, c1y, v[0] + dx, v[1] + dy, v[2] + dx, v[3] + dy);
          lastControlX = v[0] + dx;
          lastControlY = v[1] + dy;
          x = v[2] + dx;
          y = v[3] + dy;
        case _upperQ:
          if (!reader.numbers(4)) return reader.complete;
          path.quadraticBezierTo(v[0] + dx, v[1] + dy, v[2] + dx, v[3] + dy);
          lastControlX = v[0] + dx;
          lastControlY = v[1] + dy;
          x = v[2] + dx;
          y = v[3] + dy;
        case _upperT:
          if (!reader.numbers(2)) return reader.complete;
          final afterQuad = previous == _upperQ || previous == _upperT;
          final cx = switch (afterQuad) {
            true => 2 * x - lastControlX,
            false => x,
          };
          final cy = switch (afterQuad) {
            true => 2 * y - lastControlY,
            false => y,
          };
          path.quadraticBezierTo(cx, cy, v[0] + dx, v[1] + dy);
          lastControlX = cx;
          lastControlY = cy;
          x = v[0] + dx;
          y = v[1] + dy;
        case _upperA:
          if (!reader.numbers(3)) return reader.complete;
          final rx = v[0];
          final ry = v[1];
          final rotation = v[2];
          final large = reader.flag();
          final sweep = reader.flag();
          final arcRead = large >= 0 && sweep >= 0 && reader.numbers(2);
          if (!arcRead) return reader.complete;
          final ex = v[0] + dx;
          final ey = v[1] + dy;
          _arc(path, x, y, rx, ry, rotation, large == 1, sweep == 1, ex, ey);
          x = ex;
          y = ey;
        case _upperZ:
          path.close();
          x = startX;
          y = startY;
        default:
          return reader.complete;
      }
      previous = upper;
    }
  }

  static const int _upperA = 0x41;
  static const int _upperC = 0x43;
  static const int _upperH = 0x48;
  static const int _upperL = 0x4C;
  static const int _upperM = 0x4D;
  static const int _upperQ = 0x51;
  static const int _upperS = 0x53;
  static const int _upperT = 0x54;
  static const int _upperV = 0x56;
  static const int _upperZ = 0x5A;
  static const int _lowerL = 0x6C;
  static const int _lowerM = 0x6D;
  static const int _lowerZ = 0x7A;

  /// Adds an elliptical arc as cubic curves, following the SVG
  /// endpoint-to-center conversion.
  static void _arc(
    SvgPathSink path,
    double x1,
    double y1,
    double radiusX,
    double radiusY,
    double degrees,
    bool large,
    bool sweep,
    double x2,
    double y2,
  ) {
    if (x1 == x2 && y1 == y2) return;
    var rx = radiusX.abs();
    var ry = radiusY.abs();
    if (rx == 0 || ry == 0) {
      path.lineTo(x2, y2);
      return;
    }
    final phi = degrees * math.pi / 180;
    final cosPhi = math.cos(phi);
    final sinPhi = math.sin(phi);
    final dx = (x1 - x2) / 2;
    final dy = (y1 - y2) / 2;
    final x1p = cosPhi * dx + sinPhi * dy;
    final y1p = -sinPhi * dx + cosPhi * dy;
    final lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry);
    if (lambda > 1) {
      final scale = math.sqrt(lambda);
      rx *= scale;
      ry *= scale;
    }
    final rx2 = rx * rx;
    final ry2 = ry * ry;
    final numerator = rx2 * ry2 - rx2 * y1p * y1p - ry2 * x1p * x1p;
    final denominator = rx2 * y1p * y1p + ry2 * x1p * x1p;
    var factor = switch (denominator == 0) {
      true => 0.0,
      false => math.sqrt(math.max(0, numerator / denominator)),
    };
    if (large == sweep) factor = -factor;
    final cxp = factor * rx * y1p / ry;
    final cyp = -factor * ry * x1p / rx;
    final cx = cosPhi * cxp - sinPhi * cyp + (x1 + x2) / 2;
    final cy = sinPhi * cxp + cosPhi * cyp + (y1 + y2) / 2;
    double angle(double ux, double uy, double vx, double vy) {
      final dot = ux * vx + uy * vy;
      final length =
          math.sqrt(ux * ux + uy * uy) * math.sqrt(vx * vx + vy * vy);
      var result = math.acos((dot / length).clamp(-1.0, 1.0));
      if (ux * vy - uy * vx < 0) result = -result;
      return result;
    }

    final theta = angle(1, 0, (x1p - cxp) / rx, (y1p - cyp) / ry);
    var delta = angle(
      (x1p - cxp) / rx,
      (y1p - cyp) / ry,
      (-x1p - cxp) / rx,
      (-y1p - cyp) / ry,
    );
    if (!sweep && delta > 0) delta -= 2 * math.pi;
    if (sweep && delta < 0) delta += 2 * math.pi;
    final segments = (delta.abs() / (math.pi / 2)).ceil().clamp(1, 16);
    final step = delta / segments;
    final k = 4 / 3 * math.tan(step / 4);
    var start = theta;
    for (var index = 0; index < segments; index++) {
      final end = start + step;
      final cosStart = math.cos(start);
      final sinStart = math.sin(start);
      final cosEnd = math.cos(end);
      final sinEnd = math.sin(end);
      double px(double ux, double uy) =>
          cosPhi * rx * ux - sinPhi * ry * uy + cx;
      double py(double ux, double uy) =>
          sinPhi * rx * ux + cosPhi * ry * uy + cy;
      path.cubicTo(
        px(cosStart - k * sinStart, sinStart + k * cosStart),
        py(cosStart - k * sinStart, sinStart + k * cosStart),
        px(cosEnd + k * sinEnd, sinEnd - k * cosEnd),
        py(cosEnd + k * sinEnd, sinEnd - k * cosEnd),
        px(cosEnd, sinEnd),
        py(cosEnd, sinEnd),
      );
      start = end;
    }
  }
}

final class _Reader {
  /// The largest single-precision float, past which Chrome reads no number.
  static const double _floatMax = 3.4028234663852886e38;

  _Reader(this.text, this.index, this.length);

  final String text;

  /// Where the data ends in [text].
  final int length;
  var index = 0;

  /// The numbers [numbers] read last.
  final Float64List values = Float64List(6);

  bool get atEnd => index >= length;

  /// True unless reading stopped at an `&` (see [SvgPathParser.parseRange]).
  bool get complete => index >= length || text.codeUnitAt(index) != 0x26;

  void advance() => index++;

  void skipSeparators() {
    index = _afterSeparators(index);
  }

  /// Where the separators from [from] end. The cursor is kept in locals
  /// while a number is read: a field written for every character cost
  /// the parser a third of its time.
  int _afterSeparators(int from) {
    final text = this.text;
    final length = this.length;
    var at = from;
    while (at < length) {
      final unit = text.codeUnitAt(at);
      if (unit == 0x20 ||
          unit == 0x2C ||
          unit == 0x09 ||
          unit == 0x0A ||
          unit == 0x0D ||
          unit == 0x0C) {
        at++;
        continue;
      }
      break;
    }
    return at;
  }

  /// The command letter at the cursor, or 0 when a number is next.
  int peekCommand() {
    final unit = text.codeUnitAt(index);
    final isLetter =
        (unit >= 0x41 && unit <= 0x5A) || (unit >= 0x61 && unit <= 0x7A);
    if (!isLetter || unit == 0x45 || unit == 0x65) return 0;
    return unit;
  }

  /// Reads [count] numbers into [values]; false when one is missing.
  bool numbers(int count) {
    for (var at = 0; at < count; at++) {
      final value = number();
      if (value.isNaN) return false;
      values[at] = value;
    }
    return true;
  }

  /// Exact powers of ten, the most a double holds without rounding.
  static final Float64List _powers = Float64List.fromList([
    for (var power = 0; power <= 22; power++) math.pow(10.0, power).toDouble(),
  ]);

  /// The number at the cursor, or NaN when there is none (a nullable
  /// double would be allocated for each of the thousands a path holds).
  double number() {
    final text = this.text;
    final length = this.length;
    final start = _afterSeparators(index);
    var at = start;
    var negative = false;
    if (at < length) {
      final sign = text.codeUnitAt(at);
      if (sign == 0x2D || sign == 0x2B) {
        negative = sign == 0x2D;
        at++;
      }
    }
    // The digits as a whole number and how many follow the point: a
    // mantissa of at most 15 digits over an exact power of ten rounds once,
    // as parsing the text does.
    var mantissa = 0;
    var digits = 0;
    var significant = 0;
    var fraction = 0;
    while (at < length) {
      final unit = text.codeUnitAt(at);
      if (unit < 0x30 || unit > 0x39) break;
      if (significant < 18) {
        mantissa = mantissa * 10 + (unit - 0x30);
        if (mantissa != 0) significant++;
      } else {
        fraction--;
      }
      at++;
      digits++;
    }
    if (at < length && text.codeUnitAt(at) == 0x2E) {
      at++;
      while (at < length) {
        final unit = text.codeUnitAt(at);
        if (unit < 0x30 || unit > 0x39) break;
        if (significant < 18) {
          mantissa = mantissa * 10 + (unit - 0x30);
          if (mantissa != 0) significant++;
          fraction++;
        }
        at++;
        digits++;
      }
    }
    if (digits == 0) {
      index = start;
      return double.nan;
    }
    var exponent = 0;
    var hasExponent = false;
    if (at < length) {
      final unit = text.codeUnitAt(at);
      if (unit == 0x65 || unit == 0x45) {
        final save = at;
        at++;
        var exponentNegative = false;
        if (at < length) {
          final sign = text.codeUnitAt(at);
          if (sign == 0x2D || sign == 0x2B) {
            exponentNegative = sign == 0x2D;
            at++;
          }
        }
        var exponentDigits = 0;
        while (at < length) {
          final digit = text.codeUnitAt(at);
          if (digit < 0x30 || digit > 0x39) break;
          if (exponent < 10000) exponent = exponent * 10 + (digit - 0x30);
          at++;
          exponentDigits++;
        }
        if (exponentDigits == 0) {
          at = save;
          exponent = 0;
        }
        hasExponent = exponentDigits > 0;
        if (exponentNegative) exponent = -exponent;
      }
    }
    index = at;
    final scale = exponent - fraction;
    final exact = significant <= 15 && scale.abs() <= 22 && !hasExponent;
    if (!exact) {
      final value = double.tryParse(text.substring(start, at)) ?? double.nan;
      // A number past the range of a float is an error, as Chrome reads it.
      return switch (value.abs() <= _floatMax) {
        true => value,
        false => double.nan,
      };
    }
    final whole = mantissa.toDouble();
    final magnitude = switch (scale < 0) {
      true => whole / _powers[-scale],
      false => whole * _powers[scale],
    };
    return switch (negative) {
      true => -magnitude,
      false => magnitude,
    };
  }

  /// An arc flag, which may be glued to what follows: `a1 1 0 00.5.5`.
  /// 1 or 0, or -1 when no flag is there.
  int flag() {
    skipSeparators();
    if (index >= length) return -1;
    final unit = text.codeUnitAt(index);
    if (unit != 0x30 && unit != 0x31) return -1;
    index++;
    return unit - 0x30;
  }
}
