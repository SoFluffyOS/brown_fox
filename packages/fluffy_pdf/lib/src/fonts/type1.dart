import 'dart:typed_data';

import 'package:fluffy_pdf/src/fonts/encodings.dart';
import 'package:fluffy_pdf/src/fonts/font_program.dart';
import 'package:fluffy_pdf/src/graphics/path_buffer.dart';
import 'package:fluffy_pdf/src/syntax/lexer.dart';

/// A PostScript Type 1 font.
final class Type1Font implements FontProgram {
  Type1Font._();

  /// Reads [bytes], or returns null if they are no Type 1 font.
  static Type1Font? parse(Uint8List bytes) {
    final font = Type1Font._();
    final data = _withoutSegments(bytes);
    final split = _indexOf(data, 'eexec', 0);
    if (split < 0) return null;
    font._readClear(Uint8List.sublistView(data, 0, split));
    font._readPrivate(_decryptPrivate(data, split + 5));
    if (font._glyphs.isEmpty) return null;
    return font;
  }

  final List<Uint8List> _glyphs = [];
  final Map<String, int> _names = {};
  final Map<int, Uint8List> _subroutines = {};
  List<double> _matrix = const [0.001, 0, 0, 0.001, 0, 0];

  /// The glyph names of the font's own encoding, or null for the standard one.
  List<String>? builtInEncoding;

  @override
  int get glyphCount => _glyphs.length;

  /// Drops the headers of a PFB file.
  static Uint8List _withoutSegments(Uint8List bytes) {
    if (bytes.length < 6 || bytes[0] != 0x80) return bytes;
    final out = BytesBuilder(copy: false);
    var at = 0;
    while (at + 6 <= bytes.length && bytes[at] == 0x80 && bytes[at + 1] < 3) {
      final length =
          bytes[at + 2] |
          (bytes[at + 3] << 8) |
          (bytes[at + 4] << 16) |
          (bytes[at + 5] << 24);
      at += 6;
      final end = (at + length).clamp(at, bytes.length);
      out.add(Uint8List.sublistView(bytes, at, end));
      at = end;
    }
    return out.takeBytes();
  }

  static int _indexOf(Uint8List bytes, String word, int from) {
    final codes = word.codeUnits;
    for (var i = from; i + codes.length <= bytes.length; i++) {
      var n = 0;
      while (n < codes.length && bytes[i + n] == codes[n]) {
        n++;
      }
      if (n == codes.length) return i;
    }
    return -1;
  }

  static Uint8List _decrypt(Uint8List bytes, int key, int skip) {
    var state = key;
    final out = Uint8List(bytes.length);
    for (var i = 0; i < bytes.length; i++) {
      final cipher = bytes[i];
      out[i] = cipher ^ (state >> 8);
      state = ((cipher + state) * 52845 + 22719) & 0xFFFF;
    }
    return Uint8List.sublistView(out, skip.clamp(0, out.length));
  }

  static Uint8List _decryptPrivate(Uint8List bytes, int start) {
    var at = start;
    while (at < bytes.length && isPdfSpace(bytes[at])) {
      at++;
    }
    var isHex = at + 4 <= bytes.length;
    for (var i = at; i < at + 4 && i < bytes.length; i++) {
      if (hexDigit(bytes[i]) < 0) isHex = false;
    }
    if (!isHex) return _decrypt(Uint8List.sublistView(bytes, at), 55665, 4);
    final out = BytesBuilder(copy: false);
    var high = -1;
    for (; at < bytes.length; at++) {
      final digit = hexDigit(bytes[at]);
      if (digit < 0) continue;
      if (high < 0) {
        high = digit;
        continue;
      }
      out.addByte((high << 4) | digit);
      high = -1;
    }
    return _decrypt(out.takeBytes(), 55665, 4);
  }

  void _readClear(Uint8List bytes) {
    final matrixAt = _indexOf(bytes, '/FontMatrix', 0);
    if (matrixAt >= 0) {
      final lexer = Lexer(bytes, matrixAt + 11)..next();
      final values = <double>[];
      while (values.length < 6) {
        final token = lexer.next();
        if (token != Token.integer && token != Token.real) break;
        var value = lexer.numberValue;
        // The lexer leaves exponents, which only this matrix uses.
        if (lexer.position < bytes.length &&
            bytes[lexer.position] | 32 == 0x65) {
          lexer
            ..position = lexer.position + 1
            ..next();
          for (var n = lexer.numberValue; n < 0; n++) {
            value /= 10;
          }
        }
        values.add(value);
      }
      if (values.length == 6 && values[0] != 0) _matrix = values;
    }
    final encodingAt = _indexOf(bytes, '/Encoding', 0);
    if (encodingAt < 0) return;
    final lexer = Lexer(bytes, encodingAt + 9);
    if (lexer.next() == Token.keyword && lexer.keyword == 'StandardEncoding') {
      return;
    }
    final names = List<String>.filled(256, '');
    while (true) {
      final token = lexer.next();
      if (token == Token.end) break;
      if (token != Token.keyword) continue;
      final word = lexer.keyword;
      if (word == 'def' || word == 'readonly') break;
      if (word != 'dup') continue;
      if (lexer.next() != Token.integer) continue;
      final code = lexer.numberValue.toInt();
      if (lexer.next() != Token.name) continue;
      if (code >= 0 && code < 256) names[code] = lexer.nameValue;
    }
    builtInEncoding = [
      for (final name in names)
        switch (name) {
          '.notdef' => '',
          _ => name,
        },
    ];
  }

  void _readPrivate(Uint8List bytes) {
    var skip = 4;
    final skipAt = _indexOf(bytes, '/lenIV', 0);
    if (skipAt >= 0) {
      final lexer = Lexer(bytes, skipAt + 6);
      if (lexer.next() == Token.integer) skip = lexer.numberValue.toInt();
    }
    Uint8List charstring(int start, int length) {
      final end = (start + length).clamp(0, bytes.length);
      final data = Uint8List.sublistView(bytes, start.clamp(0, end), end);
      if (skip < 0) return data;
      return _decrypt(data, 4330, skip);
    }

    final charsAt = _indexOf(bytes, '/CharStrings', 0);
    final subrsAt = _indexOf(bytes, '/Subrs', 0);
    if (subrsAt >= 0) {
      final lexer = Lexer(bytes, subrsAt + 6);
      while (true) {
        final token = lexer.next();
        if (token == Token.end) break;
        if (token == Token.name) break;
        if (token != Token.keyword || lexer.keyword != 'dup') continue;
        if (lexer.next() != Token.integer) break;
        final index = lexer.numberValue.toInt();
        if (lexer.next() != Token.integer) break;
        final length = lexer.numberValue.toInt();
        // `RD` or `-|`, then one space, then the bytes.
        _skipWord(lexer);
        final start = lexer.position + 1;
        _subroutines[index] = charstring(start, length);
        lexer.position = start + length;
      }
    }
    if (charsAt < 0) return;
    final lexer = Lexer(bytes, charsAt + 12);
    while (true) {
      final token = lexer.next();
      if (token == Token.end) break;
      if (token == Token.keyword && lexer.keyword == 'end') break;
      if (token != Token.name) continue;
      final name = lexer.nameValue;
      if (lexer.next() != Token.integer) break;
      final length = lexer.numberValue.toInt();
      _skipWord(lexer);
      final start = lexer.position + 1;
      final data = charstring(start, length);
      lexer.position = start + length;
      if (_glyphs.isEmpty && name != '.notdef') _glyphs.add(Uint8List(0));
      if (name == '.notdef' && _glyphs.isNotEmpty) {
        _glyphs[0] = data;
        continue;
      }
      _names[name] = _glyphs.length;
      _glyphs.add(data);
    }
  }

  static void _skipWord(Lexer lexer) {
    lexer.skipSpace();
    while (lexer.position < lexer.end &&
        !isPdfSpace(lexer.bytes[lexer.position])) {
      lexer.position++;
    }
  }

  @override
  int glyphNamed(String name) => _names[name] ?? 0;

  @override
  double? advance(int glyph) {
    if (glyph < 0 || glyph >= glyphCount) return null;
    final run = _Type1Run(this, PathBuffer())..run(_glyphs[glyph], 0);
    return run.width * _matrix[0] * 1000;
  }

  @override
  void outline(int glyph, PathBuffer path) {
    if (glyph < 0 || glyph >= glyphCount) return;
    _Type1Run(this, path).run(_glyphs[glyph], 0);
  }
}

final class _Type1Run {
  _Type1Run(this.font, this.path)
    : a = font._matrix[0],
      b = font._matrix[1],
      c = font._matrix[2],
      d = font._matrix[3],
      e = font._matrix[4],
      f = font._matrix[5];

  final Type1Font font;
  final PathBuffer path;
  final double a, b, c, d, e, f;
  final Float64List _stack = Float64List(64);
  int _size = 0;
  final List<double> _postScript = [];
  final List<double> _flex = [];
  bool _isFlex = false;
  double _x = 0;
  double _y = 0;
  double _bearing = 0;
  double width = 0;

  void _move(double dx, double dy) {
    _x += dx;
    _y += dy;
    if (_isFlex) {
      _flex
        ..add(_x)
        ..add(_y);
      return;
    }
    path.moveTo(a * _x + c * _y + e, b * _x + d * _y + f);
  }

  void _line(double dx, double dy) {
    _x += dx;
    _y += dy;
    path.lineTo(a * _x + c * _y + e, b * _x + d * _y + f);
  }

  void _curveTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x,
    double y,
  ) {
    _x = x;
    _y = y;
    path.cubicTo(
      a * x1 + c * y1 + e,
      b * x1 + d * y1 + f,
      a * x2 + c * y2 + e,
      b * x2 + d * y2 + f,
      a * x + c * y + e,
      b * x + d * y + f,
    );
  }

  void _curve(double p, double q, double r, double s, double t, double u) {
    final x1 = _x + p;
    final y1 = _y + q;
    final x2 = x1 + r;
    final y2 = y1 + s;
    _curveTo(x1, y1, x2, y2, x2 + t, y2 + u);
  }

  /// Returns true once the glyph is complete.
  bool run(Uint8List code, int depth) {
    if (depth > 12) return true;
    final s = _stack;
    var at = 0;
    while (at < code.length) {
      final op = code[at++];
      if (op >= 32) {
        if (_size >= 60) return true;
        if (op < 247) {
          s[_size++] = (op - 139).toDouble();
        } else if (op < 251) {
          if (at >= code.length) return true;
          s[_size++] = ((op - 247) * 256 + code[at++] + 108).toDouble();
        } else if (op < 255) {
          if (at >= code.length) return true;
          s[_size++] = (-(op - 251) * 256 - code[at++] - 108).toDouble();
        } else {
          if (at + 4 > code.length) return true;
          s[_size++] = ByteData.sublistView(code).getInt32(at).toDouble();
          at += 4;
        }
        continue;
      }
      switch (op) {
        case 13:
          _bearing = _x = s[0];
          width = s[1];
          _size = 0;
        case 21:
          _move(s[0], s[1]);
          _size = 0;
        case 22:
          _move(s[0], 0);
          _size = 0;
        case 4:
          _move(0, s[0]);
          _size = 0;
        case 5:
          _line(s[0], s[1]);
          _size = 0;
        case 6:
          _line(s[0], 0);
          _size = 0;
        case 7:
          _line(0, s[0]);
          _size = 0;
        case 8:
          _curve(s[0], s[1], s[2], s[3], s[4], s[5]);
          _size = 0;
        case 30:
          _curve(0, s[0], s[1], s[2], s[3], 0);
          _size = 0;
        case 31:
          _curve(s[0], 0, s[1], s[2], 0, s[3]);
          _size = 0;
        case 9:
          path.close();
          _size = 0;
        case 10:
          if (_size == 0) return true;
          final target = font._subroutines[s[--_size].toInt()];
          if (target == null) continue;
          if (run(target, depth + 1)) return true;
        case 11:
          return false;
        case 14:
          return true;
        case 12:
          if (at >= code.length) return true;
          if (_escape(code[at++], depth)) return true;
        default:
          _size = 0;
      }
    }
    return false;
  }

  bool _escape(int op, int depth) {
    final s = _stack;
    switch (op) {
      case 6:
        final [_, dx, dy, base, mark, ...] = s;
        final bearing = s[0];
        final keep = width;
        final origin = _bearing;
        for (final (code, isMark) in [(base, false), (mark, true)]) {
          final glyph = font.glyphNamed(standardEncoding[code.toInt() & 255]);
          if (glyph == 0) continue;
          final part = PathBuffer();
          _Type1Run(font, part).run(font._glyphs[glyph], depth + 1);
          var x = 0.0;
          var y = 0.0;
          if (isMark) {
            x = origin - bearing + dx;
            y = dy;
          }
          path.addPath(part, 1, 0, 0, 1, a * x + c * y, b * x + d * y);
        }
        width = keep;
        return true;
      case 7:
        _bearing = _x = s[0];
        _y = s[1];
        width = s[2];
        _size = 0;
      case 12:
        if (_size < 2) return true;
        _size--;
        s[_size - 1] = s[_size - 1] / s[_size];
      case 16:
        _callOther();
      case 17:
        if (_postScript.isEmpty) {
          s[_size++] = 0;
        } else {
          s[_size++] = _postScript.removeLast();
        }
      case 33:
        _x = s[0];
        _y = s[1];
        _size = 0;
      default:
        _size = 0;
    }
    return false;
  }

  void _callOther() {
    final s = _stack;
    if (_size < 2) {
      _size = 0;
      return;
    }
    final kind = s[--_size].toInt();
    final count = s[--_size].toInt().clamp(0, _size);
    _postScript.clear();
    switch (kind) {
      case 1:
        _isFlex = true;
        _flex.clear();
      case 0:
        _isFlex = false;
        if (_flex.length >= 14) {
          final p = _flex;
          _curveTo(p[2], p[3], p[4], p[5], p[6], p[7]);
          _curveTo(p[8], p[9], p[10], p[11], p[12], p[13]);
        }
        _postScript
          ..add(_y)
          ..add(_x);
      case 2:
        break;
      case 3:
        _postScript.add(3);
      default:
        for (var i = 0; i < count; i++) {
          _postScript.add(s[_size - 1 - i]);
        }
    }
    _size -= count;
  }
}
