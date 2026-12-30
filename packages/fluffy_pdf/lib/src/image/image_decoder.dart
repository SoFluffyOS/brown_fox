import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/content/display_list.dart';
import 'package:fluffy_pdf/src/filters/stream_decoder.dart';
import 'package:fluffy_pdf/src/graphics/color_space.dart';
import 'package:fluffy_pdf/src/graphics/transfer.dart';
import 'package:fluffy_pdf/src/image/ccitt.dart';
import 'package:fluffy_pdf/src/image/image_data.dart';
import 'package:fluffy_pdf/src/image/jbig2.dart';
import 'package:fluffy_pdf/src/image/jpeg.dart';
import 'package:fluffy_pdf/src/image/jpx.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';

/// Samples before their color space is applied.
typedef _Samples = ({
  Uint8List bytes,
  int width,
  int height,
  int components,
  int bits,

  /// The space that comes with the data, when the file names none or one that
  /// cannot be meant.
  PdfColorSpace? space,

  /// How often it was made smaller already.
  int reduction,

  /// How opaque it is by itself.
  ImageData? alpha,
});

/// Decodes [use] for a page shown at [scale] pixels to the point. An image
/// with far more pixels than that is made smaller while it is decoded.
///
/// A JPEG with colors of its own is decoded too, unless [keepsProfile] is
/// set. Then it comes as a file with its profile.
ImageData? decodeImage(
  ImageUse use,
  double scale, {
  bool keepsProfile = false,
}) => _decode(
  use.stream,
  use.resources,
  1 / (use.extent * scale),
  0,
  keepsProfile: keepsProfile,
  transfer: use.transfer,
);

ImageData? _decode(
  PdfStream stream,
  PdfDict resources,
  double pixelsPerPixel,
  int depth, {
  bool keepsProfile = false,
  Transfer? transfer,
}) {
  final dict = stream.dict;
  final isStencil = dict.boolean('ImageMask') ?? dict.boolean('IM') ?? false;
  final decoded = decodeStream(stream);
  final decode = dict.numbers('Decode') ?? dict.numbers('D');
  var shrink = 1;
  if (pixelsPerPixel.isFinite) shrink = math.max(1, pixelsPerPixel.floor());
  final side = math.max(
    dict.integer('Width') ?? dict.integer('W') ?? 1,
    dict.integer('Height') ?? dict.integer('H') ?? 1,
  );
  shrink = math.max(shrink, (side / maxImageSide).ceil());

  var softMask = dict.stream('SMask');
  final hardMask = dict['Mask'];
  if (softMask == null && hardMask is PdfStream) softMask = hardMask;
  ImageData? mask;
  if (softMask != null && depth == 0) {
    final maskWidth = softMask.dict.integer('Width') ?? 1;
    final width = math.max(1, dict.integer('Width') ?? 1);
    mask = _decode(
      softMask,
      resources,
      pixelsPerPixel * maskWidth / width,
      depth + 1,
    );
  }
  // Of colors that were blended with this one before they were stored.
  final before = switch (dict.integer('SMaskInData')) {
    2 => dict.numbers('Matte') ?? const <double>[],
    _ => softMask?.dict.numbers('Matte'),
  };
  final ranges = switch (hardMask) {
    final List<Object?> list => PdfDict.asNumbers(list),
    _ => null,
  };
  var space = PdfColorSpace.parse(dict['ColorSpace'] ?? dict['CS'], resources);

  if (decoded.image?.name == 'DCTDecode') {
    final header = readJpegHeader(decoded.bytes);
    if (header == null) return null;
    final isPlain =
        depth == 0 &&
        !isStencil &&
        transfer == null &&
        ranges == null &&
        before == null &&
        // The platform goes by the file alone.
        decoded.image?.params?.integer('ColorTransform') != 0 &&
        _isDefault(decode) &&
        switch (space) {
          null => header.components == 1 || header.components == 3,
          DeviceGray() => header.components == 1,
          DeviceRgb() => header.components == 3,
          ProfiledSpace(:final components) =>
            keepsProfile && components < 4 && components == header.components,
          _ => false,
        };
    if (isPlain) {
      return ImageData(
        bytes: _trimmed(decoded.bytes),
        width: header.width,
        height: header.height,
        isEncoded: true,
        profile: switch (space) {
          ProfiledSpace(:final profile) => profile,
          _ => null,
        },
        mask: switch (mask) {
          null => null,
          final alpha => _asAlpha(alpha),
        },
      );
    }
  }

  final samples = _samples(
    decoded,
    dict,
    space,
    shrink,
    isStencil: isStencil,
  );
  if (samples == null) return null;
  if (samples.components != space?.components) space = samples.space;
  space ??= switch (samples.components) {
    1 => PdfColorSpace.gray,
    4 => PdfColorSpace.cmyk,
    _ => PdfColorSpace.rgb,
  };
  shrink = math.max(1, shrink >> samples.reduction);
  shrink = math.min(shrink, math.min(samples.width, samples.height));
  if (isStencil) {
    return _stencil(samples, shrink, isInverted: decode?.firstOrNull == 1);
  }
  final base = _colored(samples, space, decode, ranges, shrink);
  if (transfer != null && depth == 0) transfer.applyToPixels(base.bytes);
  final opacity = mask ?? samples.alpha;
  if (opacity == null) return base;
  final matte = switch (before) {
    null => null,
    final values when values.length >= space.components => space.rgbOf(values),
    _ => 0,
  };
  return _withMask(base, opacity, matte: matte);
}

_Samples? _jpx(
  Uint8List bytes,
  PdfDict dict,
  PdfColorSpace? space,
  int shrink,
) {
  final image = decodeJpx(
    bytes,
    shrink: shrink,
    isIndexed: space is IndexedSpace,
  );
  if (image == null) return null;
  final width = image.width;
  final height = image.height;
  final components = image.components;
  final alpha = image.alpha;
  // Files name spaces with fewer colors than there are samples. The last ones
  // are left out then.
  final used = switch (space) {
    final known? when known.components < components => known.components,
    null when components == 2 => 1,
    null when components > 4 => 3,
    _ => components,
  };
  var samples = image.bytes;
  if (used < components) {
    samples = Uint8List(width * height * used);
    for (var i = 0; i < width * height; i++) {
      for (var n = 0; n < used; n++) {
        samples[i * used + n] = image.bytes[i * components + n];
      }
    }
  }
  // Without this entry the file's opacity does not count.
  final hasAlpha = (dict.integer('SMaskInData') ?? 0) > 0;
  return (
    bytes: samples,
    width: width,
    height: height,
    components: used,
    bits: 8,
    space: switch ((image.colors, used)) {
      (_, 1) => PdfColorSpace.gray,
      (JpxColors.cmyk, 4) => PdfColorSpace.cmyk,
      (JpxColors.unknown, 4) => PdfColorSpace.cmyk,
      _ => null,
    },
    reduction: (image.fullWidth / width).round().bitLength - 1,
    alpha: switch (alpha) {
      final values? when hasAlpha => ImageData(
        bytes: _repeated(values),
        width: width,
        height: height,
        isEncoded: false,
        isStencil: true,
      ),
      _ => null,
    },
  );
}

/// Each of [values] as a pixel whose four bytes are the same.
Uint8List _repeated(Uint8List values) {
  final out = Uint32List(values.length);
  for (var i = 0; i < values.length; i++) {
    out[i] = values[i] * 0x01010101;
  }
  return out.buffer.asUint8List();
}

/// A JPEG file from its start on. Some have a line break before it, which the
/// platform does not take.
Uint8List _trimmed(Uint8List bytes) {
  for (var at = 0; at + 1 < bytes.length; at++) {
    if (bytes[at] != 0xFF || bytes[at + 1] != 0xD8) continue;
    if (at == 0) return bytes;
    return bytes.sublist(at);
  }
  return bytes;
}

bool _isDefault(List<double>? decode) {
  if (decode == null) return true;
  for (var i = 0; i < decode.length; i++) {
    if (decode[i] != (i & 1)) return false;
  }
  return true;
}

_Samples? _samples(
  DecodedStream decoded,
  PdfDict dict,
  PdfColorSpace? space,
  int shrink, {
  required bool isStencil,
}) {
  final width = dict.integer('Width') ?? dict.integer('W') ?? 0;
  final height = dict.integer('Height') ?? dict.integer('H') ?? 0;
  final params = decoded.image?.params;
  switch (decoded.image?.name) {
    case 'DCTDecode':
      final image = decodeJpeg(
        decoded.bytes,
        colorTransform: params?.integer('ColorTransform'),
      );
      if (image == null) return null;
      return (
        bytes: image.bytes,
        width: image.width,
        height: image.height,
        components: image.components,
        bits: 8,
        space: null,
        reduction: 0,
        alpha: null,
      );
    case 'JPXDecode':
      return _jpx(decoded.bytes, dict, space, shrink);
    case 'CCITTFaxDecode':
      if (width <= 0 || height <= 0) return null;
      return (
        bytes: decodeCcitt(
          decoded.bytes,
          k: params?.integer('K') ?? 0,
          columns: params?.integer('Columns') ?? 1728,
          rows: height,
          isBlackOne: params?.boolean('BlackIs1') ?? false,
          isByteAligned: params?.boolean('EncodedByteAlign') ?? false,
        ),
        width: params?.integer('Columns') ?? 1728,
        height: height,
        components: 1,
        bits: 1,
        space: null,
        reduction: 0,
        alpha: null,
      );
    case 'JBIG2Decode':
      if (width <= 0 || height <= 0) return null;
      final globals = params?.stream('JBIG2Globals');
      return (
        bytes: decodeJbig2(
          decoded.bytes,
          width: width,
          height: height,
          globals: switch (globals) {
            null => null,
            final stream => decodeStream(stream).bytes,
          },
        ),
        width: width,
        height: height,
        components: 1,
        bits: 1,
        space: null,
        reduction: 0,
        alpha: null,
      );
  }
  if (width <= 0 || height <= 0 || width * height > 1 << 29) return null;
  final bits = switch (isStencil) {
    true => 1,
    false => dict.integer('BitsPerComponent') ?? dict.integer('BPC') ?? 8,
  };
  if (!const {1, 2, 4, 8, 16}.contains(bits)) return null;
  final components = switch (isStencil) {
    true => 1,
    false => space?.components ?? 1,
  };
  final row = (width * components * bits + 7) >> 3;
  var bytes = decoded.bytes;
  if (bytes.length < row * height) {
    // A cut file still shows what it has, over white.
    bytes = Uint8List(row * height)
      ..fillRange(0, row * height, 255)
      ..setRange(0, bytes.length, bytes);
  }
  return (
    bytes: bytes,
    width: width,
    height: height,
    components: components,
    bits: bits,
    space: null,
    reduction: 0,
    alpha: null,
  );
}

final Uint8List _bitCounts = () {
  final counts = Uint8List(256);
  for (var i = 1; i < 256; i++) {
    counts[i] = counts[i >> 1] + (i & 1);
  }
  return counts;
}();

/// Counts the set bits of a one-bit image in blocks of [shrink] by [shrink].
void _countBits(
  Uint8List bytes,
  int start,
  int row,
  int shrink,
  int rows,
  Uint16List counts,
) {
  final counted = _bitCounts;
  for (var y = 0; y < rows; y++) {
    final base = start + y * row;
    for (var x = 0; x < counts.length; x++) {
      final from = x * shrink;
      final to = from + shrink;
      final first = from >> 3;
      final last = (to - 1) >> 3;
      final head = 255 >> (from & 7);
      final tail = (0xFF00 >> (((to - 1) & 7) + 1)) & 255;
      if (first == last) {
        counts[x] += counted[bytes[base + first] & head & tail];
        continue;
      }
      var sum = counted[bytes[base + first] & head];
      for (var at = first + 1; at < last; at++) {
        sum += counted[bytes[base + at]];
      }
      counts[x] += sum + counted[bytes[base + last] & tail];
    }
  }
}

ImageData _stencil(_Samples samples, int shrink, {required bool isInverted}) {
  final width = samples.width ~/ shrink;
  final height = samples.height ~/ shrink;
  final out = Uint32List(width * height);
  final row = (samples.width + 7) >> 3;
  final total = shrink * shrink;
  final counts = Uint16List(width);
  final alphas = Uint32List(total + 1);
  for (var i = 0; i <= total; i++) {
    // Zeros are painted, unless the image says otherwise.
    final painted = switch (isInverted) {
      true => i,
      false => total - i,
    };
    alphas[i] = (painted * 255 + (total >> 1)) ~/ total * 0x01010101;
  }
  for (var y = 0; y < height; y++) {
    counts.fillRange(0, width, 0);
    _countBits(samples.bytes, y * shrink * row, row, shrink, shrink, counts);
    final to = y * width;
    for (var x = 0; x < width; x++) {
      out[to + x] = alphas[counts[x]];
    }
  }
  return ImageData(
    bytes: out.buffer.asUint8List(),
    width: width,
    height: height,
    isEncoded: false,
    isStencil: true,
  );
}

/// `0xRRGGBB` as an opaque pixel whose bytes in memory are R, G, B and A.
int _pixel(int rgb) =>
    0xFF000000 | ((rgb & 255) << 16) | (rgb & 0xFF00) | ((rgb >> 16) & 255);

ImageData _colored(
  _Samples samples,
  PdfColorSpace space,
  List<double>? decode,
  List<double>? ranges,
  int shrink,
) {
  final width = samples.width ~/ shrink;
  final height = samples.height ~/ shrink;
  final out = Uint32List(width * height);
  final components = samples.components;
  final bits = samples.bits;
  final bytes = samples.bytes;
  final row = (samples.width * components * bits + 7) >> 3;
  final limits = switch (decode) {
    final values? when values.length >= components * 2 => values,
    _ => space.defaultDecode(bits),
  };
  final largest = (1 << bits) - 1;
  ImageData done() => ImageData(
    bytes: out.buffer.asUint8List(),
    width: width,
    height: height,
    isEncoded: false,
  );
  double scaled(int value, int component) {
    final low = limits[component * 2];
    return low + value / largest * (limits[component * 2 + 1] - low);
  }

  if (components == 1 && bits <= 8) {
    final palette = Uint32List(1 << bits);
    for (var i = 0; i <= largest; i++) {
      palette[i] = _pixel(space.rgbOf([scaled(i, 0)]));
      if (ranges != null && ranges.length >= 2) {
        if (i >= ranges[0] && i <= ranges[1]) palette[i] = 0;
      }
    }
    if (bits == 1) {
      return _bilevel(samples, palette, out, width, height, shrink);
    }
    if (shrink == 1) {
      final mask = largest;
      for (var y = 0; y < height; y++) {
        final from = y * row;
        final to = y * width;
        if (bits == 8) {
          for (var x = 0; x < width; x++) {
            out[to + x] = palette[bytes[from + x]];
          }
          continue;
        }
        for (var x = 0; x < width; x++) {
          final bit = x * bits;
          final shift = 8 - bits - (bit & 7);
          out[to + x] = palette[(bytes[from + (bit >> 3)] >> shift) & mask];
        }
      }
      return done();
    }
  }

  // Those are averaged first and converted at the end.
  final profile = switch (space) {
    ProfiledSpace(:final profile) when components == 3 => profile,
    _ => null,
  };
  final isDirect =
      bits == 8 &&
      (space is DeviceRgb || profile != null) &&
      ranges == null &&
      _isDefault(decode);
  final values = List<double>.filled(components, 0);
  final raw = Int32List(components);
  // Neighbours are often the same color, and spaces can be slow.
  var lastKey = -1;
  var lastRgb = 0;
  final sums = Uint32List(width * 4);
  final area = shrink * shrink;
  for (var y = 0; y < height; y++) {
    sums.fillRange(0, sums.length, 0);
    for (var dy = 0; dy < shrink; dy++) {
      final base = (y * shrink + dy) * row;
      if (isDirect) {
        var from = base;
        for (var x = 0; x < width; x++) {
          final to = x * 4;
          for (var dx = 0; dx < shrink; dx++) {
            sums[to] += bytes[from];
            sums[to + 1] += bytes[from + 1];
            sums[to + 2] += bytes[from + 2];
            sums[to + 3] += 255;
            from += 3;
          }
        }
        continue;
      }
      for (var x = 0; x < width * shrink; x++) {
        var key = 0;
        for (var n = 0; n < components; n++) {
          final index = x * components + n;
          final value = switch (bits) {
            8 => bytes[base + index],
            16 => bytes[base + index * 2],
            _ =>
              (bytes[base + ((index * bits) >> 3)] >>
                      (8 - bits - ((index * bits) & 7))) &
                  largest,
          };
          raw[n] = value;
          key = (key * 257 + value) & 0x3FFFFFFFFFFF;
        }
        if (key != lastKey) {
          lastKey = key;
          for (var n = 0; n < components; n++) {
            values[n] = switch (bits) {
              16 => scaled(raw[n] * 257, n),
              _ => scaled(raw[n], n),
            };
          }
          lastRgb = space.rgbOf(values);
          if (ranges != null && ranges.length >= components * 2) {
            var isKeyed = true;
            for (var n = 0; n < components; n++) {
              if (raw[n] < ranges[n * 2] || raw[n] > ranges[n * 2 + 1]) {
                isKeyed = false;
              }
            }
            if (isKeyed) lastRgb = -1;
          }
        }
        if (lastRgb < 0) continue;
        final to = x ~/ shrink * 4;
        sums[to] += lastRgb >> 16;
        sums[to + 1] += (lastRgb >> 8) & 255;
        sums[to + 2] += lastRgb & 255;
        sums[to + 3] += 255;
      }
    }
    final at = y * width;
    for (var x = 0; x < width; x++) {
      final from = x * 4;
      out[at + x] =
          sums[from] ~/ area |
          (sums[from + 1] ~/ area << 8) |
          (sums[from + 2] ~/ area << 16) |
          (sums[from + 3] ~/ area << 24);
    }
  }
  if (isDirect) profile?.convert(out);
  return done();
}

ImageData _bilevel(
  _Samples samples,
  Uint32List palette,
  Uint32List out,
  int width,
  int height,
  int shrink,
) {
  final row = (samples.width + 7) >> 3;
  final total = shrink * shrink;
  final mixed = Uint32List(total + 1);
  for (var i = 0; i <= total; i++) {
    var pixel = 0;
    for (var shift = 0; shift < 32; shift += 8) {
      final zero = (palette[0] >> shift) & 255;
      final one = (palette[1] >> shift) & 255;
      pixel |= ((zero * (total - i) + one * i) ~/ total) << shift;
    }
    mixed[i] = pixel;
  }
  final counts = Uint16List(width);
  for (var y = 0; y < height; y++) {
    counts.fillRange(0, width, 0);
    _countBits(samples.bytes, y * shrink * row, row, shrink, shrink, counts);
    final to = y * width;
    for (var x = 0; x < width; x++) {
      out[to + x] = mixed[counts[x]];
    }
  }
  return ImageData(
    bytes: out.buffer.asUint8List(),
    width: width,
    height: height,
    isEncoded: false,
  );
}

/// The levels of gray of a soft mask as alpha.
ImageData _asAlpha(ImageData mask) {
  if (mask.isStencil) return _invertedStencil(mask);
  final pixels = Uint32List.sublistView(mask.bytes);
  final out = Uint32List(pixels.length);
  for (var i = 0; i < pixels.length; i++) {
    out[i] = (pixels[i] & 255) * 0x01010101;
  }
  return ImageData(
    bytes: out.buffer.asUint8List(),
    width: mask.width,
    height: mask.height,
    isEncoded: false,
    isStencil: true,
  );
}

/// In a `/Mask`, what a stencil would paint is what shows. That is the alpha
/// already.
ImageData _invertedStencil(ImageData mask) => mask;

/// Puts [mask] over [base]. With [matte], the pixels are blended with that
/// color already.
ImageData _withMask(ImageData base, ImageData mask, {int? matte}) {
  final isBlended = matte != null;
  final red = (matte ?? 0) >> 16 & 255;
  final green = (matte ?? 0) >> 8 & 255;
  final blue = (matte ?? 0) & 255;
  final alpha = Uint32List.sublistView(_asAlpha(mask).bytes);
  final color = Uint32List.sublistView(base.bytes);
  final width = math.max(base.width, mask.width);
  final height = math.max(base.height, mask.height);
  final out = Uint32List(width * height);
  for (var y = 0; y < height; y++) {
    final colorRow = y * base.height ~/ height * base.width;
    final alphaRow = y * mask.height ~/ height * mask.width;
    for (var x = 0; x < width; x++) {
      final a = alpha[alphaRow + x * mask.width ~/ width] & 255;
      if (a == 0) continue;
      final pixel = color[colorRow + x * base.width ~/ width];
      if (a == 255) {
        out[y * width + x] = pixel;
        continue;
      }
      if (isBlended) {
        final rest = 255 - a;
        final r = ((pixel & 255) - red * rest ~/ 255).clamp(0, a);
        final g = ((pixel >> 8 & 255) - green * rest ~/ 255).clamp(0, a);
        final b = ((pixel >> 16 & 255) - blue * rest ~/ 255).clamp(0, a);
        out[y * width + x] = r | g << 8 | b << 16 | a << 24;
        continue;
      }
      out[y * width + x] =
          (pixel & 255) * a ~/ 255 |
          (((pixel >> 8) & 255) * a ~/ 255 << 8) |
          (((pixel >> 16) & 255) * a ~/ 255 << 16) |
          ((pixel >>> 24) * a ~/ 255 << 24);
    }
  }
  return ImageData(
    bytes: out.buffer.asUint8List(),
    width: width,
    height: height,
    isEncoded: false,
  );
}
