import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/graphics/color_profile.dart';
import 'package:fluffy_pdf/src/image/jpeg_index.dart';
import 'package:fluffy_pdf/src/raster/glyph_atlas.dart';
import 'package:fluffy_pdf/src/raster/raster_ticket.dart';

/// A strip of [ticket] to draw, from [top] on. The rows count from the top of
/// the page or photo.
sealed class RasterJob {
  const RasterJob(this.ticket, this.top, this.height);

  final RasterTicket ticket;
  final int top;
  final int height;
}

/// Draws the paths and glyphs of a page.
final class PageJob extends RasterJob {
  const PageJob(
    super.ticket,
    super.top,
    super.height,
    this.page,
    this.sprites,
    this.paper,
  );

  final PageOps page;
  final GlyphSprites sprites;
  final int paper;
}

/// Decodes a photo at [eighths] of its size.
final class PhotoJob extends RasterJob {
  const PhotoJob(
    super.ticket,
    super.top,
    super.height,
    this.strip,
    this.eighths,
    this.profile,
  );

  final JpegStrip strip;
  final int eighths;

  /// What the colors are, if not sRGB.
  final ColorProfile? profile;
}
