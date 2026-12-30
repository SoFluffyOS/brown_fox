import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/image/jpx_codestream.dart';

/// The colors that a JPEG 2000 file says its samples are.
enum JpxColors { gray, rgb, cmyk, unknown }

/// A decoded JPEG 2000 image.
typedef JpxImage = ({
  int width,
  int height,

  /// The size before it was reduced.
  int fullWidth,
  int fullHeight,

  /// The color samples of a pixel side by side.
  Uint8List bytes,
  int components,

  /// 255 where the image is opaque, or null if it says nothing about that.
  Uint8List? alpha,
  JpxColors colors,
});

typedef _Palette = ({int columns, List<int> depths, List<int> values});

/// Decodes a JPEG 2000 file or codestream.
///
/// The image may be made smaller, by up to [shrink] times, which skips most of
/// the work. With [isIndexed], the samples are taken as they are: they number
/// the colors of a table in the PDF file.
JpxImage? decodeJpx(
  Uint8List bytes, {
  int shrink = 1,
  bool isIndexed = false,
}) {
  try {
    return _JpxFile(bytes).decode(shrink, isIndexed: isIndexed);
  } on RangeError {
    return null;
  }
}

final class _JpxFile {
  _JpxFile(this._bytes);

  final Uint8List _bytes;
  int _start = 0;
  int _colorKind = 0;
  _Palette? _palette;

  /// The component, whether it goes through the palette, and the column.
  List<(int, bool, int)> _channels = const [];

  /// What each channel is: 0 for a color, more for opacity.
  final Map<int, int> _kinds = {};

  int _short(int at) => _bytes[at] << 8 | _bytes[at + 1];
  int _long(int at) => _short(at) << 16 | _short(at + 2);

  void _readBoxes(int from, int end) {
    var at = from;
    while (at + 8 <= end) {
      var length = _long(at);
      final type = String.fromCharCodes(_bytes, at + 4, at + 8);
      var body = at + 8;
      if (length == 1 && at + 16 <= end) {
        length = _long(at + 12);
        body += 8;
      }
      var next = at + length;
      if (length == 0 || next > end) next = end;
      if (next < body) return;
      switch (type) {
        case 'jp2h':
          _readBoxes(body, next);
        case 'colr':
          final isNamed = _bytes[body] == 1;
          if (isNamed && _colorKind == 0) _colorKind = _long(body + 3);
        case 'pclr':
          _readPalette(body);
        case 'cmap':
          _channels = [
            for (var i = body; i + 4 <= next; i += 4)
              (_short(i), _bytes[i + 2] == 1, _bytes[i + 3]),
          ];
        case 'cdef':
          for (var i = body + 2; i + 6 <= next; i += 6) {
            _kinds[_short(i)] = _short(i + 2);
          }
        case 'jp2c':
          _start = body;
          return;
      }
      at = next;
    }
  }

  void _readPalette(int at) {
    final count = _short(at);
    final columns = _bytes[at + 2];
    final depths = [
      for (var i = 0; i < columns; i++) (_bytes[at + 3 + i] & 127) + 1,
    ];
    var from = at + 3 + columns;
    final values = <int>[];
    for (var i = 0; i < count; i++) {
      for (final depth in depths) {
        if (depth > 8) {
          values.add(_short(from));
          from += 2;
        } else {
          values.add(_bytes[from++]);
        }
      }
    }
    _palette = (columns: columns, depths: depths, values: values);
  }

  JpxImage? decode(int shrink, {required bool isIndexed}) {
    if (_bytes.length < 12) return null;
    if (_short(0) != 0xFF4F) {
      _readBoxes(0, _bytes.length);
      // Some files have boxes that do not add up.
      if (_start == 0) _start = _find();
    }
    final stream = JpxCodestream(_bytes);
    if (!stream.open(_start)) return null;
    // Mixed numbers of a table would be other colors.
    var reduction = 0;
    if (!isIndexed && _palette == null) {
      reduction = math.min(shrink.bitLength - 1, stream.maxReduction);
    }
    final picture = stream.decode(reduction);
    if (picture == null) return null;
    final JpxPicture(:width, :height, :planes) = picture;
    final (fullWidth, fullHeight) = stream.size;
    final size = width * height;
    JpxImage image(
      Uint8List bytes,
      int components, {
      Uint8List? alpha,
      JpxColors colors = JpxColors.unknown,
    }) => (
      width: width,
      height: height,
      fullWidth: fullWidth,
      fullHeight: fullHeight,
      bytes: bytes,
      components: components,
      alpha: alpha,
      colors: colors,
    );
    if (isIndexed) {
      final out = Uint8List(size);
      _spread(planes.first, width, height, out, 0, 1, isScaled: false);
      return image(out, 1);
    }

    final colors = <int>[];
    var alpha = -1;
    final count = switch (_palette) {
      null => planes.length,
      _ => _channels.length,
    };
    for (var i = 0; i < count; i++) {
      if ((_kinds[i] ?? 0) == 0) {
        colors.add(i);
      } else if (alpha < 0) {
        alpha = i;
      }
    }
    if (colors.isEmpty) return null;
    final bytes = Uint8List(size * colors.length);
    for (final (i, channel) in colors.indexed) {
      _channel(planes, channel, width, height, bytes, i, colors.length);
    }
    Uint8List? opacity;
    if (alpha >= 0) {
      opacity = Uint8List(size);
      _channel(planes, alpha, width, height, opacity, 0, 1);
    }
    if (_colorKind == 18 && colors.length == 3) _fromLuma(bytes);
    return image(
      bytes,
      colors.length,
      alpha: opacity,
      colors: switch (_colorKind) {
        12 => JpxColors.cmyk,
        16 || 18 => JpxColors.rgb,
        17 => JpxColors.gray,
        _ => JpxColors.unknown,
      },
    );
  }

  int _find() {
    for (var i = 0; i + 4 <= _bytes.length; i++) {
      if (_long(i) == 0xFF4FFF51) return i;
    }
    return 0;
  }

  void _channel(
    List<JpxPlane> planes,
    int channel,
    int width,
    int height,
    Uint8List out,
    int offset,
    int step,
  ) {
    final palette = _palette;
    if (palette == null) {
      _spread(planes[channel], width, height, out, offset, step);
      return;
    }
    final (component, isMapped, column) = _channels[channel];
    final plane = planes[component];
    _spread(plane, width, height, out, offset, step, isScaled: !isMapped);
    if (!isMapped) return;
    final largest = (1 << palette.depths[column]) - 1;
    final last = palette.values.length ~/ palette.columns - 1;
    for (var i = offset; i < out.length; i += step) {
      final row = math.min(out[i], last);
      out[i] = palette.values[row * palette.columns + column] * 255 ~/ largest;
    }
  }

  /// Writes the samples of [plane] to every pixel they stand for.
  static void _spread(
    JpxPlane plane,
    int width,
    int height,
    Uint8List out,
    int offset,
    int step, {
    bool isScaled = true,
  }) {
    final samples = plane.samples;
    final largest = (1 << plane.depth) - 1;
    final isPlain = !isScaled || plane.depth == 8;
    for (var y = 0; y < height; y++) {
      final row = math.min(y ~/ plane.down, plane.height - 1) * plane.width;
      var to = y * width * step + offset;
      for (var x = 0; x < width; x++, to += step) {
        final column = math.min(x ~/ plane.across, plane.width - 1);
        final sample = samples[row + column];
        if (isPlain) {
          out[to] = sample;
        } else {
          out[to] = (sample * 255 + (largest >> 1)) ~/ largest;
        }
      }
    }
  }

  static void _fromLuma(Uint8List bytes) {
    for (var i = 0; i + 2 < bytes.length; i += 3) {
      final y = bytes[i];
      final blue = bytes[i + 1] - 128;
      final red = bytes[i + 2] - 128;
      bytes[i] = (y + 1.402 * red).round().clamp(0, 255);
      bytes[i + 1] = (y - 0.344136 * blue - 0.714136 * red).round().clamp(
        0,
        255,
      );
      bytes[i + 2] = (y + 1.772 * blue).round().clamp(0, 255);
    }
  }
}
