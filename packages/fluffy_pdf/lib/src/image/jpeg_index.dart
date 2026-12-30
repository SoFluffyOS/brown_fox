import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/image/jpeg_codes.dart';

const bool _isJavaScript = bool.fromEnvironment('dart.library.js_interop');

/// A color of a JPEG file: how many blocks of it a unit has in each
/// direction, and its tables.
final class JpegPlane {
  const JpegPlane(this.across, this.down, this.quantizer, this.dc, this.ac);

  final int across;
  final int down;

  /// In the order of the file.
  final Uint16List quantizer;
  final JpegCodes dc;
  final JpegCodes ac;
}

/// What a strip of a JPEG file needs to be decoded without the rest.
typedef JpegStrip = ({
  List<JpegPlane> planes,
  bool isLuma,

  /// The coded data without stuffing, padded with zeros.
  Uint8List data,

  /// Where restarts are in [data], beginning with number [firstRestart].
  Int32List restarts,
  int firstRestart,

  /// Units between restarts, or 0.
  int restartInterval,
  int unitsWide,

  /// The first row of units, and for each row the place to begin at: its
  /// column, its bit in [data] and the level of each color before it.
  int firstRow,
  Int32List starts,
});

/// Finds the parts of a baseline JPEG file, so that any strip of it can be
/// decoded on its own.
///
/// The codes of a JPEG file have no fixed length, and the levels are coded as
/// steps from the block before. The index has both, the bit and the levels,
/// for every [_step]th unit of a row. It takes a few kilobytes.
final class JpegIndex {
  JpegIndex._({
    required this.width,
    required this.height,
    required this.planes,
    required this.isLuma,
    required this.unitsWide,
    required this.unitsHigh,
    required Uint8List data,
    required Int32List restarts,
    required int length,
    required int restartInterval,
  }) : _data = data,
       _restarts = restarts,
       _length = length,
       _interval = restartInterval,
       _perRow = (unitsWide + _step - 1) ~/ _step,
       _fields = planes.length + 1 {
    _points = Int32List((_perRow * unitsHigh + 1) * _fields);
  }

  /// Reads the headers of [bytes]. Returns null for files that cannot be
  /// indexed: progressive ones, inks and unusual sizes of color.
  static JpegIndex? read(Uint8List bytes, {int? colorTransform}) {
    if (_isJavaScript) return null;
    try {
      return _HeaderReader(bytes).read(colorTransform);
    } on RangeError {
      return null;
    }
  }

  static const int _step = 16;

  final int width;
  final int height;
  final List<JpegPlane> planes;

  /// Whether the colors are luma and chroma rather than RGB.
  final bool isLuma;
  final int unitsWide;
  final int unitsHigh;

  final Uint8List _data;
  final Int32List _restarts;
  final int _length;
  final int _interval;
  final int _perRow;
  final int _fields;
  late final Int32List _points;

  /// The rows of units that are in the index so far.
  int rows = 0;

  int _bit = 0;
  final Int32List _levels = Int32List(3);

  /// How many units there are in a unit's width and height, in blocks.
  int get blocksAcross => planes.first.across;
  int get blocksDown => planes.first.down;

  /// Whether the index has all rows.
  bool get isDone => rows >= unitsHigh;

  /// How much memory it holds.
  int get size => _data.length + _points.lengthInBytes;

  /// Adds rows of units up to [end] to the index.
  void extend(int end) {
    final last = math.min(end, unitsHigh);
    if (last <= rows) return;
    final source = ByteData.sublistView(_data);
    final levels = _levels;
    final dataEnd = _length;
    var at = _bit >> 3;
    var left = 32 - (_bit & 7);
    var buffer = source.getUint32(at);
    at += 4;
    var unit = rows * unitsWide;
    for (var row = rows; row < last; row++) {
      for (var column = 0; column < unitsWide; column++, unit++) {
        if (_interval > 0 && unit > 0 && unit % _interval == 0) {
          final number = unit ~/ _interval - 1;
          at = dataEnd;
          if (number < _restarts.length) at = _restarts[number];
          left = 0;
          levels.fillRange(0, 3, 0);
        }
        if (column % _step == 0) {
          final point = (row * _perRow + column ~/ _step) * _fields;
          _points[point] = at * 8 - left;
          for (var i = 1; i < _fields; i++) {
            _points[point + i] = levels[i - 1];
          }
        }
        // Cut files go on as gray.
        if (at >= dataEnd + 8) {
          at = dataEnd;
          left = 0;
        }
        for (var i = 0; i < planes.length; i++) {
          final plane = planes[i];
          final codes = plane.dc.entries;
          final skips = plane.ac.skips;
          final entries = plane.ac.entries;
          for (var n = plane.across * plane.down; n > 0; n--) {
            if (left < 32) {
              buffer = (buffer << 32) | source.getUint32(at);
              at += 4;
              left += 32;
            }
            var entry = codes[(buffer >> (left - codeBits)) & _mask];
            if (entry == 0) {
              entry = plane.dc.long((buffer >> (left - 16)) & 0xFFFF);
            }
            left -= entry & 31;
            final size = (entry >> 5) & 15;
            if (size > 0) {
              left -= size;
              levels[i] += JpegCodes.extend(
                (buffer >> left) & ((1 << size) - 1),
                size,
              );
            }
            for (var k = 1; k < 64;) {
              if (left < 32) {
                buffer = (buffer << 32) | source.getUint32(at);
                at += 4;
                left += 32;
              }
              final next = (buffer >> (left - codeBits)) & _mask;
              final skip = skips[next];
              final places = k + ((skip >> 4) & 127);
              if (skip != 0 && places < 64) {
                left -= skip & 15;
                k = places;
                if (skip & JpegCodes.skipEnds != 0) break;
                continue;
              }
              var entry = entries[next];
              if (entry == 0) {
                entry = plane.ac.long((buffer >> (left - 16)) & 0xFFFF);
              }
              left -= (entry & 31) + ((entry >> 5) & 15);
              if (entry >> 5 == 0) break;
              k += (entry >> 9) + 1;
            }
          }
        }
      }
    }
    _bit = at * 8 - left;
    rows = last;
    final point = last * _perRow * _fields;
    _points[point] = _bit;
    for (var i = 1; i < _fields; i++) {
      _points[point + i] = levels[i - 1];
    }
  }

  static const int _mask = (1 << codeBits) - 1;

  /// The zeros after coded data. They are more than a unit can take: ten blocks
  /// of 64 codes with at most 31 bits.
  static const int padding = 2600;

  /// What it takes to decode the rows of units from [from] up to [to], from
  /// the column [column] on. The index has to have them.
  JpegStrip strip(int from, int to, int column) {
    final skipped = column ~/ _step;
    final first = _points[(from * _perRow + skipped) * _fields] >> 3;
    final last = math.min(
      _length,
      (_points[to * _perRow * _fields] >> 3) + 1,
    );
    final data = Uint8List(math.max(0, last - first) + padding);
    if (last > first) data.setRange(0, last - first, _data, first);
    final starts = Int32List((to - from) * (_fields + 1));
    for (var row = from; row < to; row++) {
      final at = (row - from) * (_fields + 1);
      final point = (row * _perRow + skipped) * _fields;
      starts[at] = skipped * _step;
      starts[at + 1] = math.max(0, _points[point] - first * 8);
      for (var i = 1; i < _fields; i++) {
        starts[at + 1 + i] = _points[point + i];
      }
    }
    var firstRestart = 0;
    var lastRestart = 0;
    if (_interval > 0) {
      firstRestart = math.min(
        _restarts.length,
        from * unitsWide ~/ _interval,
      );
      lastRestart = math.min(_restarts.length, to * unitsWide ~/ _interval + 1);
    }
    return (
      planes: planes,
      isLuma: isLuma,
      data: data,
      restarts: Int32List.fromList([
        for (var i = firstRestart; i < lastRestart; i++)
          (_restarts[i] - first).clamp(0, data.length - 8),
      ]),
      firstRestart: firstRestart,
      restartInterval: _interval,
      unitsWide: unitsWide,
      firstRow: from,
      starts: starts,
    );
  }
}

final class _HeaderReader {
  _HeaderReader(this.bytes);

  final Uint8List bytes;
  final List<Uint16List?> _quantizers = List.filled(4, null);
  final List<JpegCodes?> _dc = List.filled(4, null);
  final List<JpegCodes?> _ac = List.filled(4, null);
  final List<({int id, int across, int down, int table})> _colors = [];
  int _width = 0;
  int _height = 0;
  int _interval = 0;
  int _adobe = -1;

  int _short(int at) => (bytes[at] << 8) | bytes[at + 1];

  JpegIndex? read(int? colorTransform) {
    var at = 0;
    while (at + 4 < bytes.length) {
      if (bytes[at] != 0xFF) {
        at++;
        continue;
      }
      final marker = bytes[at + 1];
      if (marker == 0xFF) {
        at++;
        continue;
      }
      at += 2;
      if (marker <= 1 || (marker >= 0xD0 && marker <= 0xD8)) continue;
      if (marker == 0xD9) return null;
      final end = at + _short(at);
      final start = at + 2;
      switch (marker) {
        case 0xC0 || 0xC1:
          if (!_frame(start)) return null;
        case 0xC4:
          _codes(start, end);
        case >= 0xC2 && <= 0xCF:
          return null;
        case 0xDB:
          _tables(start, end);
        case 0xDD:
          _interval = _short(start);
        case 0xEE:
          if (end - start >= 12 && _short(start) == 0x4164) {
            _adobe = bytes[start + 11];
          }
        case 0xDA:
          return _scan(start, end, colorTransform);
      }
      at = end;
    }
    return null;
  }

  bool _frame(int at) {
    if (bytes[at] != 8) return false;
    _height = _short(at + 1);
    _width = _short(at + 3);
    final count = bytes[at + 5];
    if (_width == 0 || _height == 0 || (count != 1 && count != 3)) return false;
    for (var i = 0; i < count; i++) {
      final color = at + 6 + i * 3;
      _colors.add((
        id: bytes[color],
        across: bytes[color + 1] >> 4,
        down: bytes[color + 1] & 15,
        table: bytes[color + 2] & 3,
      ));
    }
    if (count == 1) return true;
    // The first color has to be the finest one, by at most two.
    final first = _colors.first;
    if (first.across > 2 || first.down > 2) return false;
    for (final color in _colors) {
      if (color.across == 0 || first.across % color.across != 0) return false;
      if (color.down == 0 || first.down % color.down != 0) return false;
    }
    return true;
  }

  void _codes(int start, int end) {
    var at = start;
    while (at + 17 <= end) {
      final kind = bytes[at];
      final counts = Uint8List.fromList(bytes.sublist(at + 1, at + 17));
      at += 17;
      var total = 0;
      for (final count in counts) {
        total += count;
      }
      final codes = JpegCodes(counts, bytes.sublist(at, at + total));
      at += total;
      final tables = switch (kind >> 4) {
        0 => _dc,
        _ => _ac,
      };
      tables[kind & 3] = codes;
    }
  }

  void _tables(int start, int end) {
    var at = start;
    while (at < end) {
      final kind = bytes[at++];
      final table = Uint16List(64);
      for (var i = 0; i < 64; i++) {
        if (kind >> 4 == 0) {
          table[i] = bytes[at++];
          continue;
        }
        table[i] = _short(at);
        at += 2;
      }
      _quantizers[kind & 3] = table;
    }
  }

  JpegIndex? _scan(int start, int end, int? colorTransform) {
    if (_colors.isEmpty || bytes[start] != _colors.length) return null;
    final planes = <JpegPlane>[];
    final isSingle = _colors.length == 1;
    for (final (i, color) in _colors.indexed) {
      if (bytes[start + 1 + i * 2] != color.id) return null;
      final tables = bytes[start + 2 + i * 2];
      final quantizer = _quantizers[color.table];
      final dc = _dc[(tables >> 4) & 3];
      final ac = _ac[tables & 3];
      if (quantizer == null || dc == null || ac == null) return null;
      planes.add(
        switch (isSingle) {
          true => JpegPlane(1, 1, quantizer, dc, ac),
          false => JpegPlane(color.across, color.down, quantizer, dc, ac),
        },
      );
    }
    final unitWidth = planes.first.across * 8;
    final unitHeight = planes.first.down * 8;
    final (data, length, restarts) = _unstuff(end);
    return JpegIndex._(
      width: _width,
      height: _height,
      planes: planes,
      isLuma: switch (_adobe) {
        0 => false,
        1 => true,
        _ => colorTransform != 0 && _colors.first.id != 0x52,
      },
      unitsWide: (_width + unitWidth - 1) ~/ unitWidth,
      unitsHigh: (_height + unitHeight - 1) ~/ unitHeight,
      data: data,
      restarts: restarts,
      length: length,
      restartInterval: _interval,
    );
  }

  /// Copies the coded data without the zeros that follow each 255, and finds
  /// the restarts in it.
  (Uint8List, int, Int32List) _unstuff(int start) {
    final out = Uint8List(bytes.length - start + JpegIndex.padding);
    final restarts = <int>[];
    var size = 0;
    var from = start;
    while (from < bytes.length) {
      var at = bytes.indexOf(0xFF, from);
      if (at < 0) at = bytes.length;
      out.setRange(size, size + at - from, bytes, from);
      size += at - from;
      if (at + 1 >= bytes.length) break;
      final next = bytes[at + 1];
      from = at + 2;
      if (next == 0) {
        out[size++] = 0xFF;
        continue;
      }
      if (next == 0xFF) {
        from = at + 1;
        continue;
      }
      if (next >= 0xD0 && next <= 0xD7) {
        restarts.add(size);
        continue;
      }
      break;
    }
    return (out, size, Int32List.fromList(restarts));
  }
}
