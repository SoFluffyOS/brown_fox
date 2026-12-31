import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/graphics/color_profile.dart';
import 'package:fluffy_pdf/src/image/jpeg_index.dart';
import 'package:fluffy_pdf/src/raster/glyph_atlas.dart';
import 'package:fluffy_pdf/src/raster/raster_ticket.dart';

/// Draws parts of pages somewhere else than in the engine.
abstract interface class RasterSink {
  /// Gets ready to draw.
  void start();

  /// A ticket for an image that is to be drawn next.
  RasterTicket ticket({
    required double scale,
    required int left,
    required int top,
    required int width,
    required int height,
  });

  /// Draws the part of [page] that [ticket] names.
  void draw(
    PageOps page,
    GlyphSprites sprites,
    RasterTicket ticket,
    int paper,
  );

  /// Decodes the part of [photo] that [ticket] names, at [eighths] of its
  /// size. Its colors are of [profile], or sRGB.
  void decode(
    JpegIndex photo,
    RasterTicket ticket,
    int eighths,
    ColorProfile? profile,
  );

  /// Drops what is left to do for the ticket [id], as nobody looks at it any
  /// more.
  void giveUp(int id);
}
