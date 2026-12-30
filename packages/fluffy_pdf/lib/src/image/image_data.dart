import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/graphics/color_profile.dart';
import 'package:fluffy_pdf/src/raster/raster_ticket.dart';

/// An image as the drawing side needs it: either a JPEG file, which the
/// platform decodes, or pixels.
final class ImageData {
  const ImageData({
    required this.bytes,
    required this.width,
    required this.height,
    required this.isEncoded,
    this.isStencil = false,
    this.mask,
    this.photo,
    this.profile,
  });

  /// A JPEG file, or premultiplied RGBA pixels.
  final Uint8List bytes;
  final int width;
  final int height;
  final bool isEncoded;

  /// Whether the pixels are only alpha, to be filled with a color.
  final bool isStencil;

  /// The alpha of a JPEG, as the alpha of another image.
  final ImageData? mask;

  /// Set for a large photo that the engine decodes, part by part. Then there
  /// are no [bytes].
  final Photo? photo;

  /// Set for a JPEG whose colors are not sRGB. The platform would not know.
  final ColorProfile? profile;
}

/// A photo that is being decoded at [eighths] of its size, as a whole.
typedef Photo = ({RasterTicket ticket, int eighths});

/// How many eighths of its [width] a JPEG file has to be decoded at to be at
/// least [neededWidth] pixels wide.
int eighthsFor(int width, double neededWidth) =>
    (neededWidth * 8 / width - 0.001).ceil().clamp(1, 8);

/// The longest side that every GPU takes.
const int maxImageSide = 8192;

/// As many eighths of a photo as fit into an image, but not more than
/// [eighths].
int fittingEighths(int width, int height, int eighths) {
  final side = math.max(width, height);
  var level = eighths;
  while (level > 1 && photoSize(side, level) > maxImageSide) {
    level--;
  }
  return level;
}

/// The [length] of a photo at [eighths] of its size.
int photoSize(int length, int eighths) => (length * eighths + 7) >> 3;
