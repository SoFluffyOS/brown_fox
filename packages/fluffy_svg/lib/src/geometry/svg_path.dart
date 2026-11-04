import 'dart:math' as math;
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
  static ui.Path parse(String data) {
    final path = ui.Path();
    parseInto(data, _UiPathSink(path));
    return path;
  }

  /// Parses [data] into [sink].
  static void parseInto(String data, SvgPathSink sink) {
    final path = sink;
    final reader = _Reader(data);
    var x = 0.0;
    var y = 0.0;
    var startX = 0.0;
    var startY = 0.0;
    var lastControlX = 0.0;
    var lastControlY = 0.0;
    var previous = '';
    var command = '';
    while (true) {
      reader.skipSeparators();
      if (reader.atEnd) break;
      final letter = reader.peekCommand();
      if (letter != null) {
        command = letter;
        reader.advance();
      } else if (command.isEmpty) {
        break;
      } else if (command == 'M') {
        command = 'L';
      } else if (command == 'm') {
        command = 'l';
      } else if (command == 'Z' || command == 'z') {
        break;
      }
      sink.command();
      final relative = command.toLowerCase() == command;
      final upper = command.toUpperCase();
      switch (upper) {
        case 'M':
          final nx = reader.number();
          final ny = reader.number();
          if (nx == null || ny == null) return;
          x = switch (relative) {
            true => x + nx,
            false => nx,
          };
          y = switch (relative) {
            true => y + ny,
            false => ny,
          };
          path.moveTo(x, y);
          startX = x;
          startY = y;
        case 'L':
          final nx = reader.number();
          final ny = reader.number();
          if (nx == null || ny == null) return;
          x = switch (relative) {
            true => x + nx,
            false => nx,
          };
          y = switch (relative) {
            true => y + ny,
            false => ny,
          };
          path.lineTo(x, y);
        case 'H':
          final nx = reader.number();
          if (nx == null) return;
          x = switch (relative) {
            true => x + nx,
            false => nx,
          };
          path.lineTo(x, y);
        case 'V':
          final ny = reader.number();
          if (ny == null) return;
          y = switch (relative) {
            true => y + ny,
            false => ny,
          };
          path.lineTo(x, y);
        case 'C':
          final v = reader.numbers(6);
          if (v == null) return;
          final dx = switch (relative) {
            true => x,
            false => 0.0,
          };
          final dy = switch (relative) {
            true => y,
            false => 0.0,
          };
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
        case 'S':
          final v = reader.numbers(4);
          if (v == null) return;
          final dx = switch (relative) {
            true => x,
            false => 0.0,
          };
          final dy = switch (relative) {
            true => y,
            false => 0.0,
          };
          final afterCurve = previous == 'C' || previous == 'S';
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
        case 'Q':
          final v = reader.numbers(4);
          if (v == null) return;
          final dx = switch (relative) {
            true => x,
            false => 0.0,
          };
          final dy = switch (relative) {
            true => y,
            false => 0.0,
          };
          path.quadraticBezierTo(v[0] + dx, v[1] + dy, v[2] + dx, v[3] + dy);
          lastControlX = v[0] + dx;
          lastControlY = v[1] + dy;
          x = v[2] + dx;
          y = v[3] + dy;
        case 'T':
          final v = reader.numbers(2);
          if (v == null) return;
          final dx = switch (relative) {
            true => x,
            false => 0.0,
          };
          final dy = switch (relative) {
            true => y,
            false => 0.0,
          };
          final afterQuad = previous == 'Q' || previous == 'T';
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
        case 'A':
          final rx = reader.number();
          final ry = reader.number();
          final rotation = reader.number();
          final large = reader.flag();
          final sweep = reader.flag();
          final nx = reader.number();
          final ny = reader.number();
          if (rx == null ||
              ry == null ||
              rotation == null ||
              large == null ||
              sweep == null ||
              nx == null ||
              ny == null) {
            return;
          }
          final ex = switch (relative) {
            true => x + nx,
            false => nx,
          };
          final ey = switch (relative) {
            true => y + ny,
            false => ny,
          };
          _arc(path, x, y, rx, ry, rotation, large, sweep, ex, ey);
          x = ex;
          y = ey;
        case 'Z':
          path.close();
          x = startX;
          y = startY;
        default:
          return;
      }
      previous = upper;
    }
    return;
  }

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
  _Reader(this.text);

  final String text;
  var index = 0;

  bool get atEnd => index >= text.length;

  void advance() => index++;

  void skipSeparators() {
    while (index < text.length) {
      final unit = text.codeUnitAt(index);
      if (unit == 0x20 ||
          unit == 0x2C ||
          unit == 0x09 ||
          unit == 0x0A ||
          unit == 0x0D ||
          unit == 0x0C) {
        index++;
        continue;
      }
      break;
    }
  }

  /// The command letter at the cursor, or `null` when a number is next.
  String? peekCommand() {
    final unit = text.codeUnitAt(index);
    final isLetter =
        (unit >= 0x41 && unit <= 0x5A) || (unit >= 0x61 && unit <= 0x7A);
    if (!isLetter) return null;
    final letter = text[index];
    if (letter == 'e' || letter == 'E') return null;
    return letter;
  }

  double? number() {
    skipSeparators();
    final start = index;
    if (index < text.length && (text[index] == '-' || text[index] == '+')) {
      index++;
    }
    var digits = 0;
    while (index < text.length && _isDigit(text.codeUnitAt(index))) {
      index++;
      digits++;
    }
    if (index < text.length && text[index] == '.') {
      index++;
      while (index < text.length && _isDigit(text.codeUnitAt(index))) {
        index++;
        digits++;
      }
    }
    if (digits == 0) {
      index = start;
      return null;
    }
    if (index < text.length && (text[index] == 'e' || text[index] == 'E')) {
      final save = index;
      index++;
      if (index < text.length && (text[index] == '-' || text[index] == '+')) {
        index++;
      }
      var exponent = 0;
      while (index < text.length && _isDigit(text.codeUnitAt(index))) {
        index++;
        exponent++;
      }
      if (exponent == 0) index = save;
    }
    return double.tryParse(text.substring(start, index));
  }

  List<double>? numbers(int count) {
    final values = <double>[];
    for (var at = 0; at < count; at++) {
      final value = number();
      if (value == null) return null;
      values.add(value);
    }
    return values;
  }

  /// An arc flag, which may be glued to what follows: `a1 1 0 00.5.5`.
  bool? flag() {
    skipSeparators();
    if (index >= text.length) return null;
    final char = text[index];
    if (char != '0' && char != '1') return null;
    index++;
    return char == '1';
  }

  static bool _isDigit(int unit) => unit >= 0x30 && unit <= 0x39;
}
