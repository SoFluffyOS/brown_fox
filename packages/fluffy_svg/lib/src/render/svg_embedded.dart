import 'dart:ui' as ui;

import 'package:fluffy_svg/src/render/svg_broken_image.dart';

/// A picture an `<image>` or `<feImage>` shows, from its `href`.
sealed class SvgEmbedded {
  const SvgEmbedded();

  /// Its natural size.
  double get width;
  double get height;
}

/// A bitmap, decoded.
final class SvgRasterEmbedded extends SvgEmbedded {
  const SvgRasterEmbedded(this.image);

  final ui.Image image;

  @override
  double get width => image.width.toDouble();

  @override
  double get height => image.height.toDouble();
}

/// A picture that cannot be had, shown as Chrome's broken-image icon
/// (see [SvgBrokenImage]).
final class SvgBrokenEmbedded extends SvgEmbedded {
  const SvgBrokenEmbedded();

  @override
  double get width => SvgBrokenImage.size.toDouble();

  @override
  double get height => SvgBrokenImage.size.toDouble();
}

/// An SVG document, drawn into a box by [paint] as an `<img>` draws one;
/// with an `aspect`, that `preserveAspectRatio` replaces its own.
final class SvgVectorEmbedded extends SvgEmbedded {
  const SvgVectorEmbedded(
    this.width,
    this.height,
    this.paint, {
    this.hasViewBox = false,
    this.loadImages,
  });

  @override
  final double width;

  @override
  final double height;

  /// Whether it has a `viewBox`, which an `<image>`'s
  /// `preserveAspectRatio` fits into the image's box.
  final bool hasViewBox;

  final void Function(ui.Canvas canvas, ui.Rect box, {String? aspect}) paint;

  /// Makes the bitmaps the picture itself embeds; true when any was made.
  final Future<bool> Function()? loadImages;
}

/// Finds the pictures `href`s name.
abstract interface class SvgEmbeds {
  /// The picture [href] names, `null` while it is not loaded or when it is
  /// none.
  SvgEmbedded? lookup(String href);
}
