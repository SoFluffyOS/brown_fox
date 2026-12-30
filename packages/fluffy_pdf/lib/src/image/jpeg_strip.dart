import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/image/jpeg_blocks.dart';
import 'package:fluffy_pdf/src/image/jpeg_codes.dart';
import 'package:fluffy_pdf/src/image/jpeg_index.dart';

/// Where the pixels of a color go before they become RGB.
final class _Samples {
  _Samples(this.transform, this.stride, int rows, this.shiftX, this.shiftY)
    : pixels = Uint8List(stride * rows);

  final BlockTransform transform;
  final int stride;

  /// Whether a pixel stands for two, across and down.
  final int shiftX;
  final int shiftY;
  final Uint8List pixels;
}

/// Decodes the pixels of [strip] at [eighths] of the size of the image, as
/// RGBA: the ones from [left] to [right] and from [top] to [bottom] of the
/// image at that size. They are written to [target], if there is one.
Uint8List decodeJpegStrip(
  JpegStrip strip, {
  required int eighths,
  required int left,
  required int top,
  required int right,
  required int bottom,
  Uint32List? target,
}) => _StripDecoder(
  strip,
  eighths,
  left,
  top,
  right,
  bottom,
).decode(target ?? Uint32List((right - left) * (bottom - top)));

final class _StripDecoder {
  _StripDecoder(
    this.strip,
    this.eighths,
    this.left,
    this.top,
    this.right,
    this.bottom,
  ) : _source = ByteData.sublistView(strip.data);

  final JpegStrip strip;
  final int eighths;
  final int left;
  final int top;
  final int right;
  final int bottom;
  final ByteData _source;
  final Int32List _block = Int32List(64);
  final Int32List _levels = Int32List(3);

  int _at = 0;
  int _left = 0;
  int _buffer = 0;

  static const int _mask = (1 << codeBits) - 1;

  Uint8List decode(Uint32List out) {
    final planes = strip.planes;
    final unitWidth = planes.first.across * eighths;
    final unitHeight = planes.first.down * eighths;
    final firstUnit = left ~/ unitWidth;
    final endUnit = math.min(
      strip.unitsWide,
      (right + unitWidth - 1) ~/ unitWidth,
    );
    final samples = [
      for (final plane in planes) _samples(plane, endUnit - firstUnit),
    ];
    final fields = planes.length + 2;
    final rows = strip.starts.length ~/ fields;
    for (var row = 0; row < rows; row++) {
      final y = (strip.firstRow + row) * unitHeight;
      if (y >= bottom) break;
      _start(row * fields);
      _readRow(
        strip.firstRow + row,
        strip.starts[row * fields],
        firstUnit,
        endUnit,
        samples,
      );
      _color(
        samples,
        out,
        y,
        math.max(top, y),
        math.min(bottom, y + unitHeight),
        firstUnit * unitWidth,
      );
    }
    return Uint8List.sublistView(out);
  }

  /// A coarser color is decoded at twice the size where that is still at most
  /// all there is of it.
  _Samples _samples(JpegPlane plane, int units) {
    final first = strip.planes.first;
    final scaleX = first.across ~/ plane.across;
    final scaleY = first.down ~/ plane.down;
    final isDoubled = scaleX == 2 && scaleY == 2 && eighths <= 4;
    final size = switch (isDoubled) {
      true => eighths * 2,
      false => eighths,
    };
    return _Samples(
      BlockTransform(size),
      units * plane.across * size,
      plane.down * size,
      switch (isDoubled) {
        true => 0,
        false => scaleX - 1,
      },
      switch (isDoubled) {
        true => 0,
        false => scaleY - 1,
      },
    );
  }

  void _start(int point) {
    final bit = strip.starts[point + 1];
    _at = bit >> 3;
    _left = 32 - (bit & 7);
    if (_at > strip.data.length - JpegIndex.padding) {
      _at = strip.data.length - JpegIndex.padding;
    }
    _buffer = _source.getUint32(_at);
    _at += 4;
    for (var i = 0; i < strip.planes.length; i++) {
      _levels[i] = strip.starts[point + 2 + i];
    }
  }

  void _readRow(
    int row,
    int column,
    int firstUnit,
    int endUnit,
    List<_Samples> samples,
  ) {
    final planes = strip.planes;
    final interval = strip.restartInterval;
    final dataEnd = strip.data.length - JpegIndex.padding;
    var unit = row * strip.unitsWide + column;
    for (var x = column; x < endUnit; x++, unit++) {
      // The start of a row is after its restart already.
      if (interval > 0 && x > column && unit % interval == 0) {
        final number = unit ~/ interval - 1 - strip.firstRestart;
        _at = dataEnd;
        if (number >= 0 && number < strip.restarts.length) {
          _at = strip.restarts[number];
        }
        _left = 0;
        _levels.fillRange(0, 3, 0);
      }
      // The reader is up to eight bytes ahead of what it used.
      if (_at > dataEnd + 8) {
        _at = dataEnd;
        _left = 0;
      }
      for (var i = 0; i < planes.length; i++) {
        final plane = planes[i];
        if (x < firstUnit) {
          for (var n = plane.across * plane.down; n > 0; n--) {
            _skip(plane, i);
          }
          continue;
        }
        final part = samples[i];
        final size = part.transform.size;
        final start = (x - firstUnit) * plane.across * size;
        for (var v = 0; v < plane.down; v++) {
          for (var h = 0; h < plane.across; h++) {
            _read(
              plane,
              i,
              part.transform,
              part.pixels,
              v * size * part.stride + start + h * size,
              part.stride,
            );
          }
        }
      }
    }
  }

  @pragma('vm:prefer-inline')
  void _level(JpegPlane plane, int color) {
    var left = _left;
    if (left < 32) {
      _buffer = (_buffer << 32) | _source.getUint32(_at);
      _at += 4;
      left += 32;
    }
    var entry = plane.dc.entries[(_buffer >> (left - codeBits)) & _mask];
    if (entry == 0) entry = plane.dc.long((_buffer >> (left - 16)) & 0xFFFF);
    left -= entry & 31;
    final size = (entry >> 5) & 15;
    if (size > 0) {
      left -= size;
      _levels[color] += JpegCodes.extend(
        (_buffer >> left) & ((1 << size) - 1),
        size,
      );
    }
    _left = left;
  }

  void _skip(JpegPlane plane, int color) {
    _level(plane, color);
    final skips = plane.ac.skips;
    final entries = plane.ac.entries;
    var left = _left;
    var buffer = _buffer;
    for (var k = 1; k < 64;) {
      if (left < 32) {
        buffer = (buffer << 32) | _source.getUint32(_at);
        _at += 4;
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
      if (entry == 0) entry = plane.ac.long((buffer >> (left - 16)) & 0xFFFF);
      left -= (entry & 31) + ((entry >> 5) & 15);
      if (entry >> 5 == 0) break;
      k += (entry >> 9) + 1;
    }
    _left = left;
    _buffer = buffer;
  }

  void _read(
    JpegPlane plane,
    int color,
    BlockTransform transform,
    Uint8List out,
    int to,
    int stride,
  ) {
    _level(plane, color);
    final quantizer = plane.quantizer;
    final values = plane.ac.values;
    final order = jpegOrder;
    final block = _block;
    final source = _source;
    var left = _left;
    var buffer = _buffer;
    var at = _at;
    var last = 0;
    var k = 1;
    while (k < 64) {
      if (left < 32) {
        buffer = (buffer << 32) | source.getUint32(at);
        at += 4;
        left += 32;
      }
      final next = (buffer >> (left - codeBits)) & _mask;
      final value = values[next];
      if (value != 0) {
        k += (value >> 5) & 15;
        left -= value & 31;
        if (k > 63) break;
        block[order[k]] = (value >> 9) * quantizer[k];
        last = k++;
        continue;
      }
      var entry = plane.ac.entries[next];
      if (entry == 0) entry = plane.ac.long((buffer >> (left - 16)) & 0xFFFF);
      left -= entry & 31;
      final size = (entry >> 5) & 15;
      if (size == 0) {
        if (entry >> 5 == 0) break;
        k += (entry >> 9) + 1;
        continue;
      }
      k += entry >> 9;
      left -= size;
      if (k > 63) break;
      block[order[k]] =
          JpegCodes.extend((buffer >> left) & ((1 << size) - 1), size) *
          quantizer[k];
      last = k++;
    }
    _left = left;
    _buffer = buffer;
    _at = at;
    final level = _levels[color] * quantizer[0];
    if (last == 0) {
      transform.fill(level, out, to, stride);
      return;
    }
    block[0] = level;
    transform.write(block, last, out, to, stride);
    block.fillRange(0, 64, 0);
  }

  /// Turns the rows from [from] up to [to] of the image into RGBA, for
  /// samples that begin at row [y] and at column [x].
  void _color(
    List<_Samples> samples,
    Uint32List out,
    int y,
    int from,
    int to,
    int x,
  ) {
    final width = right - left;
    final offset = left - x;
    final first = samples.first;
    final luma = first.pixels;
    for (var row = from; row < to; row++) {
      var at = (row - top) * width;
      final end = at + width;
      var a = (row - y) * first.stride + offset;
      if (samples.length == 1) {
        while (at < end) {
          out[at++] = 0xFF000000 | luma[a++] * 0x010101;
        }
        continue;
      }
      final second = samples[1];
      final third = samples[2];
      final blue = second.pixels;
      final red = third.pixels;
      final b = ((row - y) >> second.shiftY) * second.stride;
      final c = ((row - y) >> third.shiftY) * third.stride;
      final shiftB = second.shiftX;
      final shiftC = third.shiftX;
      if (!strip.isLuma) {
        for (var i = offset; at < end; i++) {
          out[at++] =
              0xFF000000 |
              luma[a++] |
              (blue[b + (i >> shiftB)] << 8) |
              (red[c + (i >> shiftC)] << 16);
        }
        continue;
      }
      final clamp = jpegClamp;
      for (var i = offset; at < end; i++) {
        // Rounded, and moved to where the table has 0.
        final light = (luma[a++] << 16) + 0x2008000;
        final cb = blue[b + (i >> shiftB)] - 128;
        final cr = red[c + (i >> shiftC)] - 128;
        out[at++] =
            0xFF000000 |
            clamp[(light + 91881 * cr) >> 16] |
            (clamp[(light - 22554 * cb - 46802 * cr) >> 16] << 8) |
            (clamp[(light + 116130 * cb) >> 16] << 16);
      }
    }
  }
}
