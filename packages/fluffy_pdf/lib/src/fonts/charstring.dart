import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/graphics/path_buffer.dart';

/// Runs the Type 2 charstrings of CFF fonts.
final class Type2Interpreter {
  Type2Interpreter({
    required this.path,
    required this.globals,
    required this.locals,
    required this.a,
    required this.b,
    required this.c,
    required this.d,
    required this.e,
    required this.f,
    this.accent,
  });

  final PathBuffer path;
  final List<Uint8List> globals;
  final List<Uint8List> locals;

  /// The font matrix, applied to every point.
  final double a, b, c, d, e, f;

  /// The charstring of the glyph with a code of StandardEncoding, for the
  /// old way of building accented letters.
  final Uint8List? Function(int code)? accent;

  final Float64List _stack = Float64List(513);
  final Float64List _transient = Float64List(32);
  int _size = 0;
  int _hints = 0;
  double _x = 0;
  double _y = 0;
  bool _isOpen = false;
  bool _hasWidth = false;
  int _steps = 0;

  /// What the charstring adds to the nominal width, or null.
  double? widthDelta;

  void run(Uint8List code) => _run(code, 0);

  void _move() {
    if (_isOpen) path.close();
    _isOpen = true;
    path.moveTo(a * _x + c * _y + e, b * _x + d * _y + f);
  }

  void _line(double dx, double dy) {
    _x += dx;
    _y += dy;
    path.lineTo(a * _x + c * _y + e, b * _x + d * _y + f);
  }

  void _curve(
    double dx1,
    double dy1,
    double dx2,
    double dy2,
    double dx3,
    double dy3,
  ) {
    final x1 = _x + dx1;
    final y1 = _y + dy1;
    final x2 = x1 + dx2;
    final y2 = y1 + dy2;
    _x = x2 + dx3;
    _y = y2 + dy3;
    path.cubicTo(
      a * x1 + c * y1 + e,
      b * x1 + d * y1 + f,
      a * x2 + c * y2 + e,
      b * x2 + d * y2 + f,
      a * _x + c * _y + e,
      b * _x + d * _y + f,
    );
  }

  /// Takes the width off the bottom of the stack if there is one more
  /// argument than the first operator needs. Returns where the rest starts.
  int _width(bool hasExtra) {
    if (_hasWidth) return 0;
    _hasWidth = true;
    if (!hasExtra) return 0;
    widthDelta = _stack[0];
    return 1;
  }

  static int _bias(int count) => switch (count) {
    < 1240 => 107,
    < 33900 => 1131,
    _ => 32768,
  };

  bool _run(Uint8List code, int depth) {
    if (depth > 12) return true;
    final stack = _stack;
    var at = 0;
    while (at < code.length) {
      if (++_steps > 200000) return true;
      final op = code[at++];
      if (op >= 32 || op == 28) {
        if (_size >= 512) return true;
        if (op == 28) {
          if (at + 2 > code.length) return true;
          final value = (code[at] << 8) | code[at + 1];
          stack[_size++] = ((value ^ 0x8000) - 0x8000).toDouble();
          at += 2;
        } else if (op < 247) {
          stack[_size++] = (op - 139).toDouble();
        } else if (op < 251) {
          if (at >= code.length) return true;
          stack[_size++] = ((op - 247) * 256 + code[at++] + 108).toDouble();
        } else if (op < 255) {
          if (at >= code.length) return true;
          stack[_size++] = (-(op - 251) * 256 - code[at++] - 108).toDouble();
        } else {
          if (at + 4 > code.length) return true;
          final high = (code[at] << 8) | code[at + 1];
          final low = (code[at + 2] << 8) | code[at + 3];
          stack[_size++] = ((high ^ 0x8000) - 0x8000) + low / 65536;
          at += 4;
        }
        continue;
      }
      switch (op) {
        case 1 || 3 || 18 || 23:
          _width(_size.isOdd);
          _hints += _size >> 1;
          _size = 0;
        case 19 || 20:
          _width(_size.isOdd);
          _hints += _size >> 1;
          _size = 0;
          at += (_hints + 7) >> 3;
        case 21:
          // Some fonts leave numbers below the ones that count.
          _width(_size > 2);
          if (_size < 2) return true;
          _x += stack[_size - 2];
          _y += stack[_size - 1];
          _move();
          _size = 0;
        case 22:
          _width(_size > 1);
          if (_size == 0) return true;
          _x += stack[_size - 1];
          _move();
          _size = 0;
        case 4:
          _width(_size > 1);
          if (_size == 0) return true;
          _y += stack[_size - 1];
          _move();
          _size = 0;
        case 5:
          for (var i = 0; i + 1 < _size; i += 2) {
            _line(stack[i], stack[i + 1]);
          }
          _size = 0;
        case 6 || 7:
          var isHorizontal = op == 6;
          for (var i = 0; i < _size; i++) {
            if (isHorizontal) {
              _line(stack[i], 0);
            } else {
              _line(0, stack[i]);
            }
            isHorizontal = !isHorizontal;
          }
          _size = 0;
        case 8:
          _curves(0, _size);
          _size = 0;
        case 24:
          final end = _curves(0, _size - 2);
          _line(stack[end], stack[end + 1]);
          _size = 0;
        case 25:
          var i = 0;
          for (; i + 7 < _size; i += 2) {
            _line(stack[i], stack[i + 1]);
          }
          _curves(i, _size);
          _size = 0;
        case 26:
          var i = 0;
          var first = 0.0;
          if (_size.isOdd) first = stack[i++];
          for (; i + 3 < _size; i += 4) {
            _curve(
              first,
              stack[i],
              stack[i + 1],
              stack[i + 2],
              0,
              stack[i + 3],
            );
            first = 0;
          }
          _size = 0;
        case 27:
          var i = 0;
          var first = 0.0;
          if (_size.isOdd) first = stack[i++];
          for (; i + 3 < _size; i += 4) {
            _curve(
              stack[i],
              first,
              stack[i + 1],
              stack[i + 2],
              stack[i + 3],
              0,
            );
            first = 0;
          }
          _size = 0;
        case 30 || 31:
          _alternating(op == 31);
          _size = 0;
        case 10 || 29:
          if (_size == 0) return true;
          final list = switch (op) {
            10 => locals,
            _ => globals,
          };
          final index = stack[--_size].toInt() + _bias(list.length);
          if (index < 0 || index >= list.length) return true;
          if (_run(list[index], depth + 1)) return true;
        case 11:
          return false;
        case 14:
          final i = _width(_size == 1 || _size == 5);
          if (_isOpen) path.close();
          _isOpen = false;
          final lookup = accent;
          if (_size - i >= 4 && lookup != null) {
            _accented(
              lookup,
              stack[i],
              stack[i + 1],
              stack[i + 2],
              stack[i + 3],
            );
          }
          return true;
        case 12:
          if (at >= code.length) return true;
          _escape(code[at++]);
        default:
          _size = 0;
      }
    }
    if (depth == 0 && _isOpen) path.close();
    return false;
  }

  void _accented(
    Uint8List? Function(int code) lookup,
    double dx,
    double dy,
    double base,
    double mark,
  ) {
    for (final (code, x, y) in [(base, 0.0, 0.0), (mark, dx, dy)]) {
      final charstring = lookup(code.toInt());
      if (charstring == null) continue;
      final part = Type2Interpreter(
        path: path,
        globals: globals,
        locals: locals,
        a: a,
        b: b,
        c: c,
        d: d,
        e: e,
        f: f,
      );
      part._x = x;
      part._y = y;
      part.run(charstring);
    }
  }

  int _curves(int from, int to) {
    final stack = _stack;
    var i = from;
    for (; i + 5 < to; i += 6) {
      _curve(
        stack[i],
        stack[i + 1],
        stack[i + 2],
        stack[i + 3],
        stack[i + 4],
        stack[i + 5],
      );
    }
    return i;
  }

  void _alternating(bool startsHorizontal) {
    final stack = _stack;
    var isHorizontal = startsHorizontal;
    for (var i = 0; i + 3 < _size; i += 4) {
      final left = _size - i;
      var last = 0.0;
      if (left == 5) last = stack[i + 4];
      if (isHorizontal) {
        _curve(stack[i], 0, stack[i + 1], stack[i + 2], last, stack[i + 3]);
      } else {
        _curve(0, stack[i], stack[i + 1], stack[i + 2], stack[i + 3], last);
      }
      isHorizontal = !isHorizontal;
    }
  }

  void _escape(int op) {
    final s = _stack;
    void unary(double Function(double x) apply) {
      if (_size > 0) s[_size - 1] = apply(s[_size - 1]);
    }

    void binary(double Function(double x, double y) apply) {
      if (_size < 2) return;
      _size--;
      s[_size - 1] = apply(s[_size - 1], s[_size]);
    }

    double flag(bool value) => switch (value) {
      true => 1,
      false => 0,
    };
    switch (op) {
      case 34:
        _curve(s[0], 0, s[1], s[2], s[3], 0);
        _curve(s[4], 0, s[5], -s[2], s[6], 0);
        _size = 0;
      case 35:
        _curves(0, 12);
        _size = 0;
      case 36:
        final dy = s[1] + s[3] + s[7];
        _curve(s[0], s[1], s[2], s[3], s[4], 0);
        _curve(s[5], 0, s[6], s[7], s[8], -dy);
        _size = 0;
      case 37:
        final dx = s[0] + s[2] + s[4] + s[6] + s[8];
        final dy = s[1] + s[3] + s[5] + s[7] + s[9];
        _curve(s[0], s[1], s[2], s[3], s[4], s[5]);
        if (dx.abs() > dy.abs()) {
          _curve(s[6], s[7], s[8], s[9], s[10], -dy);
        } else {
          _curve(s[6], s[7], s[8], s[9], -dx, s[10]);
        }
        _size = 0;
      case 3:
        binary((x, y) => flag(x != 0 && y != 0));
      case 4:
        binary((x, y) => flag(x != 0 || y != 0));
      case 5:
        unary((x) => flag(x == 0));
      case 9:
        unary((x) => x.abs());
      case 10:
        binary((x, y) => x + y);
      case 11:
        binary((x, y) => x - y);
      case 12:
        binary((x, y) => x / y);
      case 14:
        unary((x) => -x);
      case 15:
        binary((x, y) => flag(x == y));
      case 18:
        if (_size > 0) _size--;
      case 20:
        if (_size < 2) return;
        _size -= 2;
        _transient[s[_size + 1].toInt() & 31] = s[_size];
      case 21:
        unary((x) => _transient[x.toInt() & 31]);
      case 22:
        if (_size < 4) return;
        _size -= 3;
        if (s[_size + 1] > s[_size + 2]) s[_size - 1] = s[_size];
      case 23:
        s[_size++] = 0.5;
      case 24:
        binary((x, y) => x * y);
      case 26:
        unary((x) => math.sqrt(x.abs()));
      case 27:
        if (_size == 0) return;
        s[_size] = s[_size - 1];
        _size++;
      case 28:
        if (_size < 2) return;
        final top = s[_size - 1];
        s[_size - 1] = s[_size - 2];
        s[_size - 2] = top;
      case 29:
        if (_size < 2) return;
        final index = s[_size - 1].toInt().clamp(0, _size - 2);
        s[_size - 1] = s[_size - 2 - index];
      case 30:
        if (_size < 2) return;
        _size -= 2;
        final shift = s[_size + 1].toInt();
        final count = s[_size].toInt();
        if (count <= 0 || count > _size) return;
        final part = s.sublist(_size - count, _size);
        for (var i = 0; i < count; i++) {
          s[_size - count + (i + shift) % count] = part[i];
        }
      default:
        _size = 0;
    }
  }
}
