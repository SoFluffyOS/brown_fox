import 'dart:math' as math;
import 'dart:typed_data';

/// Interleaved samples of 8 bits.
typedef RawImage = ({Uint8List bytes, int width, int height, int components});

/// The size and the number of components of a JPEG file.
({int width, int height, int components})? readJpegHeader(Uint8List bytes) {
  var at = 0;
  while (at + 1 < bytes.length &&
      !(bytes[at] == 0xFF && bytes[at + 1] == 0xD8)) {
    at++;
  }
  at += 2;
  while (at + 9 < bytes.length) {
    if (bytes[at] != 0xFF) {
      at++;
      continue;
    }
    final marker = bytes[at + 1];
    if (marker == 0xFF) {
      at++;
      continue;
    }
    final isFrame =
        marker >= 0xC0 &&
        marker <= 0xCF &&
        marker != 0xC4 &&
        marker != 0xC8 &&
        marker != 0xCC;
    if (isFrame) {
      return (
        height: (bytes[at + 5] << 8) | bytes[at + 6],
        width: (bytes[at + 7] << 8) | bytes[at + 8],
        components: bytes[at + 9],
      );
    }
    if (marker == 0xD8 ||
        marker == 0x01 ||
        (marker >= 0xD0 && marker <= 0xD7)) {
      at += 2;
      continue;
    }
    at += 2 + ((bytes[at + 2] << 8) | bytes[at + 3]);
  }
  return null;
}

/// Decodes a baseline or progressive JPEG file.
///
/// Photos in RGB and gray go to the platform's decoder. This one is for what
/// that cannot do: inks, unusual color spaces and `/Decode` arrays. CMYK
/// comes out with 255 as full ink.
RawImage? decodeJpeg(Uint8List bytes, {int? colorTransform}) {
  final decoder = _JpegDecoder(bytes);
  try {
    decoder.read();
  } on RangeError {
    // Cut files show what was read.
  }
  return decoder.finish(colorTransform);
}

const List<int> _zigzag = [
  0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5, //
  12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14, 21, 28,
  35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51,
  58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63,
];

final class _Huffman {
  _Huffman(Uint8List counts, this.symbols) {
    var code = 0;
    var index = 0;
    for (var size = 1; size <= 16; size++) {
      firstCode[size] = code;
      firstIndex[size] = index;
      for (var i = 0; i < counts[size - 1]; i++) {
        if (size <= 9) {
          final start = code << (9 - size);
          final end = start + (1 << (9 - size));
          for (var at = start; at < end && at < 512; at++) {
            fast[at] = (symbols[index] << 4) | size;
          }
        }
        code++;
        index++;
      }
      lastCode[size] = code;
      code <<= 1;
    }
  }

  final Uint8List symbols;
  final Uint16List fast = Uint16List(512);
  final Int32List firstCode = Int32List(18);
  final Int32List lastCode = Int32List(18);
  final Int32List firstIndex = Int32List(18);
}

final class _Component {
  _Component(this.id, this.h, this.v, this.table);

  final int id;
  final int h;
  final int v;
  final int table;
  int blocksWide = 0;
  int blocksHigh = 0;
  int stride = 0;
  late Int16List coefficients;
  _Huffman? dc;
  _Huffman? ac;
  int predictor = 0;
  late Uint8List pixels;
}

final class _JpegDecoder {
  _JpegDecoder(this.bytes);

  final Uint8List bytes;
  int _at = 0;
  final List<Uint16List> _quantizers = List.generate(4, (_) => Uint16List(64));
  final List<_Huffman?> _dcTables = List.filled(4, null);
  final List<_Huffman?> _acTables = List.filled(4, null);
  final List<_Component> _components = [];
  int _width = 0;
  int _height = 0;
  int _maxH = 1;
  int _maxV = 1;
  bool _isProgressive = false;
  int _restart = 0;
  int _adobe = -1;

  int _buffer = 0;
  int _bits = 0;
  int _run = 0;

  int _u16() {
    final value = (bytes[_at] << 8) | bytes[_at + 1];
    _at += 2;
    return value;
  }

  void read() {
    while (_at + 1 < bytes.length) {
      if (bytes[_at] != 0xFF) {
        _at++;
        continue;
      }
      final marker = bytes[_at + 1];
      if (marker == 0xFF) {
        _at++;
        continue;
      }
      _at += 2;
      if (marker == 0xD9) return;
      if (marker == 0 || marker == 1 || (marker >= 0xD0 && marker <= 0xD8)) {
        continue;
      }
      final end = _at + ((bytes[_at] << 8) | bytes[_at + 1]);
      _at += 2;
      switch (marker) {
        case 0xC0 || 0xC1 || 0xC2:
          _isProgressive = marker == 0xC2;
          _frame();
        case 0xC4:
          _huffmanTables(end);
        case 0xDB:
          _quantizerTables(end);
        case 0xDD:
          _restart = _u16();
        case 0xEE:
          if (end - _at >= 12 && bytes[_at] == 0x41 && bytes[_at + 1] == 0x64) {
            _adobe = bytes[_at + 11];
          }
        case 0xDA:
          _scan();
          continue;
      }
      _at = end;
    }
  }

  void _frame() {
    _at++;
    _height = _u16();
    _width = _u16();
    final count = bytes[_at++];
    _components.clear();
    for (var i = 0; i < count; i++) {
      final id = bytes[_at];
      final sampling = bytes[_at + 1];
      final h = math.max(1, sampling >> 4);
      final v = math.max(1, sampling & 15);
      _components.add(_Component(id, h, v, bytes[_at + 2] & 3));
      _at += 3;
      _maxH = math.max(_maxH, h);
      _maxV = math.max(_maxV, v);
    }
    if (_width * _height > 1 << 28) throw RangeError('too large');
    final wide = (_width + 8 * _maxH - 1) ~/ (8 * _maxH);
    final high = (_height + 8 * _maxV - 1) ~/ (8 * _maxV);
    for (final part in _components) {
      part
        ..blocksWide = (_width * part.h + 8 * _maxH - 1) ~/ (8 * _maxH)
        ..blocksHigh = (_height * part.v + 8 * _maxV - 1) ~/ (8 * _maxV)
        ..stride = wide * part.h
        ..coefficients = Int16List(wide * part.h * high * part.v * 64);
    }
  }

  void _huffmanTables(int end) {
    while (_at < end) {
      final kind = bytes[_at++];
      final counts = Uint8List.sublistView(bytes, _at, _at + 16);
      _at += 16;
      final total = counts.fold(0, (sum, count) => sum + count);
      final table = _Huffman(
        counts,
        Uint8List.sublistView(bytes, _at, _at + total),
      );
      _at += total;
      if (kind >> 4 == 0) {
        _dcTables[kind & 3] = table;
      } else {
        _acTables[kind & 3] = table;
      }
    }
  }

  void _quantizerTables(int end) {
    while (_at < end) {
      final kind = bytes[_at++];
      final table = _quantizers[kind & 3];
      for (var i = 0; i < 64; i++) {
        if (kind >> 4 == 0) {
          table[_zigzag[i]] = bytes[_at++];
        } else {
          table[_zigzag[i]] = _u16();
        }
      }
    }
  }

  void _fill() {
    while (_bits <= 16) {
      var byte = 0;
      if (_at < bytes.length) {
        byte = bytes[_at];
        if (byte == 0xFF) {
          final next = switch (_at + 1 < bytes.length) {
            true => bytes[_at + 1],
            false => 0xD9,
          };
          // Stay on a marker and read zeros.
          if (next == 0) {
            _at += 2;
          } else {
            byte = 0;
          }
        } else {
          _at++;
        }
      }
      _buffer = ((_buffer << 8) | byte) & 0xFFFFFFFF;
      _bits += 8;
    }
  }

  int _take(int count) {
    if (count == 0) return 0;
    if (_bits < count) _fill();
    _bits -= count;
    return (_buffer >> _bits) & ((1 << count) - 1);
  }

  int _signed(int count) {
    if (count == 0) return 0;
    final value = _take(count);
    if (value >= 1 << (count - 1)) return value;
    return value - (1 << count) + 1;
  }

  int _symbol(_Huffman table) {
    if (_bits < 16) _fill();
    final entry = table.fast[(_buffer >> (_bits - 9)) & 511];
    if (entry != 0) {
      _bits -= entry & 15;
      return entry >> 4;
    }
    for (var size = 10; size <= 16; size++) {
      final code = (_buffer >> (_bits - size)) & ((1 << size) - 1);
      if (code < table.lastCode[size]) {
        _bits -= size;
        final index = table.firstIndex[size] + code - table.firstCode[size];
        if (index >= table.symbols.length || index < 0) return 0;
        return table.symbols[index];
      }
    }
    _bits -= 16;
    return 0;
  }

  void _scan() {
    final count = bytes[_at++];
    final parts = <_Component>[];
    for (var i = 0; i < count; i++) {
      final id = bytes[_at++];
      final tables = bytes[_at++];
      for (final part in _components) {
        if (part.id != id) continue;
        part
          ..dc = _dcTables[(tables >> 4) & 3]
          ..ac = _acTables[tables & 3]
          ..predictor = 0;
        parts.add(part);
        break;
      }
    }
    final start = bytes[_at++];
    final end = bytes[_at++];
    final approximation = bytes[_at++];
    final high = approximation >> 4;
    final low = approximation & 15;
    if (parts.isEmpty) return;
    _buffer = _bits = _run = 0;

    void block(_Component part, int column, int row) {
      final at = (row * part.stride + column) * 64;
      if (at + 64 > part.coefficients.length) return;
      if (!_isProgressive) return _baseline(part, at);
      if (start == 0) return _dcScan(part, at, high, low);
      if (high == 0) return _acFirst(part, at, start, end, low);
      _acRefine(part, at, start, end, low);
    }

    final single = switch (parts) {
      [final only] => only,
      _ => null,
    };
    final wide = switch (single) {
      null => (_width + 8 * _maxH - 1) ~/ (8 * _maxH),
      final part => part.blocksWide,
    };
    final tall = switch (single) {
      null => (_height + 8 * _maxV - 1) ~/ (8 * _maxV),
      final part => part.blocksHigh,
    };
    final total = wide * tall;
    for (var unit = 0; unit < total; unit++) {
      if (_restart > 0 && unit > 0 && unit % _restart == 0) {
        if (!_nextRestart()) return;
        for (final part in parts) {
          part.predictor = 0;
        }
      }
      final column = unit % wide;
      final row = unit ~/ wide;
      if (single != null) {
        block(single, column, row);
        continue;
      }
      for (final part in parts) {
        for (var v = 0; v < part.v; v++) {
          for (var h = 0; h < part.h; h++) {
            block(part, column * part.h + h, row * part.v + v);
          }
        }
      }
    }
  }

  bool _nextRestart() {
    _buffer = _bits = _run = 0;
    while (_at + 1 < bytes.length) {
      if (bytes[_at] == 0xFF) {
        final marker = bytes[_at + 1];
        if (marker >= 0xD0 && marker <= 0xD7) {
          _at += 2;
          return true;
        }
        if (marker != 0 && marker != 0xFF) return false;
      }
      _at++;
    }
    return false;
  }

  void _baseline(_Component part, int at) {
    final dc = part.dc;
    final ac = part.ac;
    if (dc == null || ac == null) return;
    final out = part.coefficients;
    part.predictor += _signed(_symbol(dc) & 15);
    out[at] = part.predictor;
    for (var k = 1; k < 64;) {
      final symbol = _symbol(ac);
      final size = symbol & 15;
      final run = symbol >> 4;
      if (size == 0) {
        if (run < 15) return;
        k += 16;
        continue;
      }
      k += run;
      if (k > 63) return;
      out[at + _zigzag[k++]] = _signed(size);
    }
  }

  void _dcScan(_Component part, int at, int high, int low) {
    if (high != 0) {
      if (_take(1) == 1) part.coefficients[at] |= 1 << low;
      return;
    }
    final dc = part.dc;
    if (dc == null) return;
    part.predictor += _signed(_symbol(dc) & 15);
    part.coefficients[at] = part.predictor << low;
  }

  void _acFirst(_Component part, int at, int start, int end, int low) {
    if (_run > 0) {
      _run--;
      return;
    }
    final ac = part.ac;
    if (ac == null) return;
    for (var k = start; k <= end;) {
      final symbol = _symbol(ac);
      final size = symbol & 15;
      final run = symbol >> 4;
      if (size == 0) {
        if (run < 15) {
          _run = (1 << run) - 1 + _take(run);
          return;
        }
        k += 16;
        continue;
      }
      k += run;
      if (k > 63) return;
      part.coefficients[at + _zigzag[k++]] = _signed(size) << low;
    }
  }

  void _acRefine(_Component part, int at, int start, int end, int low) {
    final ac = part.ac;
    if (ac == null) return;
    final out = part.coefficients;
    final bit = 1 << low;
    void refine(int index) {
      if (_take(1) == 0 || out[index] & bit != 0) return;
      if (out[index] > 0) {
        out[index] += bit;
      } else {
        out[index] -= bit;
      }
    }

    var k = start;
    if (_run == 0) {
      while (k <= end) {
        final symbol = _symbol(ac);
        var run = symbol >> 4;
        var value = 0;
        if (symbol & 15 == 0) {
          if (run < 15) {
            _run = (1 << run) + _take(run);
            break;
          }
        } else {
          value = switch (_take(1)) {
            1 => bit,
            _ => -bit,
          };
        }
        while (k <= end) {
          final index = at + _zigzag[k++];
          if (out[index] != 0) {
            refine(index);
            continue;
          }
          if (run == 0) {
            if (value != 0) out[index] = value;
            break;
          }
          run--;
        }
      }
    }
    if (_run > 0) {
      for (; k <= end; k++) {
        final index = at + _zigzag[k];
        if (out[index] != 0) refine(index);
      }
      _run--;
    }
  }

  static final Float64List _cosines = Float64List.fromList([
    for (var x = 0; x < 8; x++)
      for (var u = 0; u < 8; u++)
        math.cos((2 * x + 1) * u * math.pi / 16) *
            switch (u) {
              0 => math.sqrt(1 / 8),
              _ => 0.5,
            },
  ]);

  void _transform(_Component part) {
    final width = part.stride * 8;
    final rows = part.coefficients.length ~/ 64 ~/ part.stride;
    final pixels = Uint8List(width * rows * 8);
    final quantizer = _quantizers[part.table];
    final source = part.coefficients;
    final temporary = Float64List(64);
    final cosines = _cosines;
    for (var row = 0; row < rows; row++) {
      for (var column = 0; column < part.stride; column++) {
        final at = (row * part.stride + column) * 64;
        final to = row * 8 * width + column * 8;
        var last = 63;
        while (last > 0 && source[at + last] == 0) {
          last--;
        }
        if (last == 0) {
          final level = source[at] * quantizer[0] / 8 + 128;
          final value = level.round().clamp(0, 255);
          for (var y = 0; y < 8; y++) {
            pixels.fillRange(to + y * width, to + y * width + 8, value);
          }
          continue;
        }
        final usedRows = (last >> 3) + 1;
        for (var v = 0; v < usedRows; v++) {
          for (var x = 0; x < 8; x++) {
            var sum = 0.0;
            for (var u = 0; u < 8; u++) {
              final value = source[at + v * 8 + u];
              if (value == 0) continue;
              sum += value * quantizer[v * 8 + u] * cosines[x * 8 + u];
            }
            temporary[v * 8 + x] = sum;
          }
        }
        for (var x = 0; x < 8; x++) {
          for (var y = 0; y < 8; y++) {
            var sum = 128.5;
            for (var v = 0; v < usedRows; v++) {
              sum += temporary[v * 8 + x] * cosines[y * 8 + v];
            }
            var value = 0;
            if (sum >= 255) {
              value = 255;
            } else if (sum > 0) {
              value = sum.toInt();
            }
            pixels[to + y * width + x] = value;
          }
        }
      }
    }
    part
      ..pixels = pixels
      ..coefficients = Int16List(0);
  }

  RawImage? finish(int? colorTransform) {
    if (_components.isEmpty || _width == 0 || _height == 0) return null;
    _components.forEach(_transform);
    final count = _components.length;
    final out = Uint8List(_width * _height * count);
    for (var n = 0; n < count; n++) {
      final part = _components[n];
      final stride = part.stride * 8;
      for (var y = 0; y < _height; y++) {
        final from = y * part.v ~/ _maxV * stride;
        var to = y * _width * count + n;
        if (part.h == _maxH) {
          for (var x = 0; x < _width; x++, to += count) {
            out[to] = part.pixels[from + x];
          }
          continue;
        }
        for (var x = 0; x < _width; x++, to += count) {
          out[to] = part.pixels[from + x * part.h ~/ _maxH];
        }
      }
    }
    final hasLuma = switch (count) {
      3 => switch (_adobe) {
        0 => false,
        -1 => colorTransform != 0 && _components[0].id != 0x52,
        _ => true,
      },
      4 => _adobe == 2 || (_adobe < 0 && colorTransform == 1),
      _ => false,
    };
    if (hasLuma) _toRgb(out, count);
    // What looks like RGB stands for the ink that is not there. The files that
    // Adobe writes upside down say so in their `/Decode`.
    if (count == 4 && hasLuma) {
      for (var i = 0; i < out.length; i++) {
        if (i & 3 != 3) out[i] = 255 - out[i];
      }
    }
    return (bytes: out, width: _width, height: _height, components: count);
  }

  static void _toRgb(Uint8List out, int count) {
    int clamp(double value) {
      if (value <= 0) return 0;
      if (value >= 255) return 255;
      return (value + 0.5).toInt();
    }

    for (var i = 0; i + 2 < out.length; i += count) {
      final y = out[i].toDouble();
      final cb = out[i + 1] - 128;
      final cr = out[i + 2] - 128;
      out[i] = clamp(y + 1.402 * cr);
      out[i + 1] = clamp(y - 0.344136 * cb - 0.714136 * cr);
      out[i + 2] = clamp(y + 1.772 * cb);
    }
  }
}
