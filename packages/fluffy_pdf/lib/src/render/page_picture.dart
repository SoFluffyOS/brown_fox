import 'dart:async';
import 'dart:ui' as ui;

import 'package:fluffy_pdf/src/engine/engine_client.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/image/image_data.dart';
import 'package:fluffy_pdf/src/raster/glyph_atlas.dart';
import 'package:fluffy_pdf/src/raster/raster_ticket.dart';
import 'package:fluffy_pdf/src/render/image_upload.dart';
import 'package:fluffy_pdf/src/render/page_painter.dart';

/// The glyphs of a page and of its patterns, uploaded at one scale.
final class GlyphImages {
  GlyphImages._(this.sprites, this.scale, this.atlas, this.patterns);

  final GlyphSprites sprites;
  final double scale;
  final ui.Image? atlas;
  final List<ui.Image?> patterns;

  /// Uploads [sprites]. Does not wait unless the renderer has to.
  static FutureOr<GlyphImages> prepare(
    GlyphSprites sprites,
    double scale,
    PageOps ops,
  ) {
    final all = [
      sprites,
      for (final pattern in ops.patterns) pattern.sprites,
    ];
    final images = [
      for (final part in all)
        if (part.height == 0)
          null
        else
          upload(part.pixels, part.width, part.height),
    ];
    GlyphImages build(List<ui.Image?> ready) =>
        GlyphImages._(sprites, scale, ready.first, ready.sublist(1));
    final ready = [
      for (final image in images)
        if (image is ui.Image?) image,
    ];
    if (ready.length == images.length) return build(ready);
    return Future.wait([
      for (final image in images) Future<ui.Image?>.value(image),
    ]).then(build);
  }

  void dispose() {
    atlas?.dispose();
    for (final image in patterns) {
      image?.dispose();
    }
  }
}

/// Uploads [data], or decodes it at [eighths] of its size if it is a file.
/// Returns null if the file is damaged.
Future<DrawableImage?> prepareImage(ImageData data, int eighths) async {
  final photo = data.photo;
  if (photo != null) return DrawableImage(await receive(photo.ticket));
  final mask = data.mask;
  final (image, alpha) = await (
    switch (data.isEncoded) {
      true => _decoded(data, eighths),
      false => Future<ui.Image?>.value(
        upload(data.bytes, data.width, data.height),
      ),
    },
    switch (mask) {
      null => Future<ui.Image?>.value(),
      final part => Future<ui.Image?>.value(
        upload(part.bytes, part.width, part.height),
      ),
    },
  ).wait;
  if (image == null) {
    alpha?.dispose();
    return null;
  }
  return DrawableImage(image, isStencil: data.isStencil, mask: alpha);
}

Future<ui.Image?> _decoded(ImageData data, int eighths) async {
  try {
    return await decodeFile(data.bytes, data.width, data.height, eighths);
  } on Exception {
    // The rest of the page is still worth drawing.
    return null;
  }
}

/// Uploads the image of [ticket] once it is there.
///
/// Not strip by strip: on a Pixel 7, one image for each of them took 20 MB more.
Future<ui.Image> receive(RasterTicket ticket) => EngineClient.instance.pixels(
  ticket,
  (pixels) => upload(pixels, ticket.width, ticket.height),
);

/// Records what a page of [size] draws, in points, to be shown at [scale]
/// pixels to the point.
ui.Picture recordPage(
  PageOps ops,
  GlyphImages glyphs,
  ImageLookup images, {
  required ui.Size size,
  required double scale,
}) {
  final recorder = ui.PictureRecorder();
  PagePainter(
    // Patterns fill all there is, so there has to be an end to it.
    ui.Canvas(recorder, ui.Offset.zero & size),
    ops,
    glyphs.sprites,
    glyphs.atlas,
    images,
    thinnest: 1 / scale,
    patternAtlases: glyphs.patterns,
  ).paint();
  return recorder.endRecording();
}
