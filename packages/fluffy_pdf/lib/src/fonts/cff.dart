import 'dart:typed_data';

import 'package:fluffy_pdf/src/fonts/charstring.dart';
import 'package:fluffy_pdf/src/fonts/encodings.dart';
import 'package:fluffy_pdf/src/fonts/font_data.dart';
import 'package:fluffy_pdf/src/fonts/font_program.dart';
import 'package:fluffy_pdf/src/graphics/path_buffer.dart';

final List<String> _standardStrings = [
  for (final name in cffStringData.split(' '))
    switch (name) {
      '-' => '.notdef',
      _ => name,
    },
];

/// The part of a font that a group of glyphs shares.
typedef _Private = ({
  List<Uint8List> locals,
  double defaultWidth,
  double nominalWidth,
  List<double>? matrix,
});

/// A font in the Compact Font Format.
final class CffFont implements FontProgram {
  CffFont._(this._bytes);

  /// Reads [bytes], or returns null if they are no CFF font.
  static CffFont? parse(Uint8List bytes) {
    if (bytes.length < 8) return null;
    final font = CffFont._(bytes);
    try {
      if (!font._read()) return null;
    } on RangeError {
      return null;
    }
    return font;
  }

  final Uint8List _bytes;
  List<Uint8List> _strings = const [];
  List<Uint8List> _globals = const [];
  List<Uint8List> _charstrings = const [];
  List<_Private> _privates = const [];
  Uint8List? _select;
  List<double> _matrix = const [0.001, 0, 0, 0.001, 0, 0];

  /// Whether glyphs are chosen by CID rather than by name.
  bool isCid = false;

  /// The name or CID of each glyph, as a string number.
  late Int32List _charset;

  /// The glyph of each code in the font's own encoding.
  final Uint16List builtInEncoding = Uint16List(256);

  @override
  int get glyphCount => _charstrings.length;

  int _at = 0;

  int _u8() => _bytes[_at++];
  int _u16() {
    final value = (_bytes[_at] << 8) | _bytes[_at + 1];
    _at += 2;
    return value;
  }

  List<Uint8List> _indexAt(int offset) {
    _at = offset;
    final count = _u16();
    if (count == 0) return const [];
    final size = _u8();
    if (size < 1 || size > 4) return const [];
    final offsets = _at;
    int read(int i) {
      var value = 0;
      for (var n = 0; n < size; n++) {
        value = (value << 8) | _bytes[offsets + i * size + n];
      }
      return value;
    }

    final data = offsets + (count + 1) * size - 1;
    final items = <Uint8List>[];
    var from = read(0);
    for (var i = 1; i <= count; i++) {
      final to = read(i);
      final start = (data + from).clamp(0, _bytes.length);
      final end = (data + to).clamp(start, _bytes.length);
      items.add(Uint8List.sublistView(_bytes, start, end));
      from = to;
    }
    _at = data + from;
    return items;
  }

  static Map<int, List<double>> _dict(Uint8List bytes) {
    final entries = <int, List<double>>{};
    var operands = <double>[];
    var at = 0;
    while (at < bytes.length) {
      final byte = bytes[at++];
      switch (byte) {
        case <= 21:
          var key = byte;
          if (byte == 12 && at < bytes.length) key = 1200 + bytes[at++];
          entries[key] = operands;
          operands = [];
        case 28 when at + 1 < bytes.length:
          final value = (bytes[at] << 8) | bytes[at + 1];
          operands.add(((value ^ 0x8000) - 0x8000).toDouble());
          at += 2;
        case 29 when at + 3 < bytes.length:
          final value = ByteData.sublistView(bytes).getInt32(at);
          operands.add(value.toDouble());
          at += 4;
        case 30:
          final text = StringBuffer();
          var isDone = false;
          while (!isDone && at < bytes.length) {
            final pair = bytes[at++];
            for (final nibble in [pair >> 4, pair & 15]) {
              if (nibble == 15) {
                isDone = true;
                break;
              }
              text.write(
                const [
                  '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', //
                  '.', 'E', 'E-', '', '-', '',
                ][nibble],
              );
            }
          }
          operands.add(double.tryParse(text.toString()) ?? 0);
        case >= 32 && <= 246:
          operands.add((byte - 139).toDouble());
        case >= 247 && <= 250 when at < bytes.length:
          operands.add(((byte - 247) * 256 + bytes[at++] + 108).toDouble());
        case >= 251 && <= 254 when at < bytes.length:
          operands.add((-(byte - 251) * 256 - bytes[at++] - 108).toDouble());
      }
    }
    return entries;
  }

  static int? _int(Map<int, List<double>> dict, int key) => switch (dict[key]) {
    [final value, ...] => value.toInt(),
    _ => null,
  };

  bool _read() {
    _indexAt(_bytes[2]);
    final tops = _indexAt(_at);
    if (tops.isEmpty) return false;
    final top = _dict(tops.first);
    _strings = _indexAt(_at);
    _globals = _indexAt(_at);
    final charstrings = _int(top, 17);
    if (charstrings == null) return false;
    _charstrings = _indexAt(charstrings);
    if (_charstrings.isEmpty) return false;
    isCid = top.containsKey(1230);
    final matrix = top[1207];
    if (matrix != null && matrix.length == 6) _matrix = matrix;
    _readCharset(_int(top, 15) ?? 0);
    if (!isCid) {
      // Here the matrix of the font is the only one, not one of two.
      _privates = [_private(top..remove(1207))];
      _readEncoding(_int(top, 16) ?? 0);
      return true;
    }
    final fonts = [
      for (final data in _indexAt(_int(top, 1236) ?? 0)) _dict(data),
    ];
    _privates = [for (final font in fonts) _private(font)];
    if (matrix == null && _privates.any((part) => part.matrix != null)) {
      _matrix = const [1, 0, 0, 1, 0, 0];
    }
    _readSelect(_int(top, 1237) ?? 0);
    return _privates.isNotEmpty;
  }

  _Private _private(Map<int, List<double>> dict) {
    final matrix = switch (dict[1207]) {
      final value? when value.length == 6 => value,
      _ => null,
    };
    final range = dict[18];
    if (range == null || range.length < 2) {
      return (
        locals: const [],
        defaultWidth: 0,
        nominalWidth: 0,
        matrix: matrix,
      );
    }
    final size = range[0].toInt();
    final offset = range[1].toInt();
    final end = (offset + size).clamp(0, _bytes.length);
    final private = _dict(
      Uint8List.sublistView(_bytes, offset.clamp(0, end), end),
    );
    final locals = switch (_int(private, 19)) {
      final value? when offset + value + 2 < _bytes.length => _indexAt(
        offset + value,
      ),
      _ => const <Uint8List>[],
    };
    return (
      locals: locals,
      defaultWidth: private[20]?.firstOrNull ?? 0,
      nominalWidth: private[21]?.firstOrNull ?? 0,
      matrix: matrix,
    );
  }

  void _readCharset(int offset) {
    final count = glyphCount;
    _charset = Int32List(count);
    if (offset <= 2) {
      final predefined = switch (offset) {
        1 => cffExpertData.split(' '),
        2 => cffExpertSubsetData.split(' '),
        _ => null,
      };
      for (var glyph = 1; glyph < count; glyph++) {
        _charset[glyph] = switch (predefined) {
          null => glyph,
          final names when glyph < names.length => _standardStrings.indexOf(
            names[glyph],
          ),
          _ => 0,
        };
      }
      return;
    }
    _at = offset;
    final format = _u8();
    var glyph = 1;
    if (format == 0) {
      while (glyph < count) {
        _charset[glyph++] = _u16();
      }
      return;
    }
    while (glyph < count) {
      final first = _u16();
      final left = switch (format) {
        1 => _u8(),
        _ => _u16(),
      };
      for (var i = 0; i <= left && glyph < count; i++) {
        _charset[glyph++] = first + i;
      }
    }
  }

  void _readEncoding(int offset) {
    if (offset <= 1) {
      final names = switch (offset) {
        0 => standardEncoding,
        _ => macExpertEncoding,
      };
      for (var code = 0; code < 256; code++) {
        if (names[code].isNotEmpty) {
          builtInEncoding[code] = glyphNamed(names[code]);
        }
      }
      return;
    }
    _at = offset;
    final format = _u8();
    final count = _u8();
    var glyph = 1;
    if (format & 127 == 0) {
      for (var i = 0; i < count; i++) {
        builtInEncoding[_u8()] = glyph++;
      }
    } else {
      for (var i = 0; i < count; i++) {
        final first = _u8();
        final left = _u8();
        for (var n = 0; n <= left && first + n < 256; n++) {
          builtInEncoding[first + n] = glyph++;
        }
      }
    }
    if (format & 128 == 0) return;
    for (var i = _u8(); i > 0; i--) {
      final code = _u8();
      final name = _u16();
      final at = _charset.indexOf(name);
      if (at > 0) builtInEncoding[code] = at;
    }
  }

  void _readSelect(int offset) {
    if (offset == 0) return;
    final select = Uint8List(glyphCount);
    _at = offset;
    if (_u8() == 0) {
      for (var glyph = 0; glyph < select.length; glyph++) {
        select[glyph] = _u8();
      }
    } else {
      final ranges = _u16();
      var first = _u16();
      for (var i = 0; i < ranges; i++) {
        final font = _u8();
        final next = _u16();
        select.fillRange(
          first.clamp(0, select.length),
          next.clamp(first.clamp(0, select.length), select.length),
          font,
        );
        first = next;
      }
    }
    _select = select;
  }

  String _string(int id) {
    if (id < _standardStrings.length) return _standardStrings[id];
    final own = id - _standardStrings.length;
    if (own >= _strings.length) return '';
    return String.fromCharCodes(_strings[own]);
  }

  late final Map<String, int> _names = {
    for (var glyph = glyphCount - 1; glyph > 0; glyph--)
      _string(_charset[glyph]): glyph,
  };

  @override
  int glyphNamed(String name) {
    if (isCid) return 0;
    return _names[name] ?? 0;
  }

  late final Map<int, int> _cids = {
    for (var glyph = glyphCount - 1; glyph >= 0; glyph--)
      _charset[glyph]: glyph,
  };

  /// The glyph with the character identifier [cid], or 0.
  int glyphOfCid(int cid) {
    if (!isCid) return cid;
    return _cids[cid] ?? 0;
  }

  _Private _privateOf(int glyph) {
    final index = _select?[glyph] ?? 0;
    if (index >= _privates.length) return _privates.first;
    return _privates[index];
  }

  @override
  double? advance(int glyph) {
    if (glyph < 0 || glyph >= glyphCount) return null;
    final private = _privateOf(glyph);
    final delta = _interpret(glyph, PathBuffer(), private);
    final width = switch (delta) {
      null => private.defaultWidth,
      _ => private.nominalWidth + delta,
    };
    return width * _matrix[0] * (private.matrix?[0] ?? 1) * 1000;
  }

  @override
  void outline(int glyph, PathBuffer path) {
    if (glyph < 0 || glyph >= glyphCount) return;
    _interpret(glyph, path, _privateOf(glyph));
  }

  double? _interpret(int glyph, PathBuffer path, _Private private) {
    var [a, b, c, d, e, f] = _matrix;
    if (private.matrix case [
      final pa,
      final pb,
      final pc,
      final pd,
      final pe,
      final pf,
    ]) {
      final [ma, mb, mc, md, me, mf] = _matrix;
      a = pa * ma + pb * mc;
      b = pa * mb + pb * md;
      c = pc * ma + pd * mc;
      d = pc * mb + pd * md;
      e = pe * ma + pf * mc + me;
      f = pe * mb + pf * md + mf;
    }
    final interpreter = Type2Interpreter(
      path: path,
      globals: _globals,
      locals: private.locals,
      a: a,
      b: b,
      c: c,
      d: d,
      e: e,
      f: f,
      accent: (code) {
        final index = glyphNamed(standardEncoding[code & 255]);
        if (index == 0) return null;
        return _charstrings[index];
      },
    );
    interpreter.run(_charstrings[glyph]);
    return interpreter.widthDelta;
  }
}
