import 'dart:convert';
import 'dart:ui' as ui;

import 'package:fluffy_svg/src/document/svg_image.dart';
import 'package:fluffy_svg/src/parser/parser.dart';
import 'package:fluffy_svg/src/render/render.dart';
import 'package:fluffy_svg/src/text/text.dart';

/// The pictures a standalone SVG embeds as `data:` URLs, as Chrome loads
/// them for an SVG shown as an image: other URLs are not fetched. SVG
/// pictures are parsed when first drawn; bitmaps are decoded by [load].
final class SvgDataEmbeds implements SvgEmbeds {
  SvgDataEmbeds(this.fonts, {this.depth = 0});

  final SvgFonts fonts;

  /// How deep this document is nested in others, so pictures that embed
  /// themselves stop.
  final int depth;

  final Map<String, SvgEmbedded?> _found = {};

  @override
  SvgEmbedded? lookup(String href) {
    final key = href.trim();
    if (_found.containsKey(key)) return _found[key];
    final data = parseDataUri(key);
    if (data == null || !data.mimeType.contains('svg') || depth > 3) {
      return _found[key] = null;
    }
    final text = utf8.decode(data.bytes, allowMalformed: true);
    final nested = SvgImage.parse(text, fonts: fonts, depth: depth + 1);
    return _found[key] = switch (nested) {
      null => null,
      final image => SvgVectorEmbedded(
        image.width,
        image.height,
        image.paint,
        hasViewBox: image.hasViewBox,
      ),
    };
  }

  /// Decodes the bitmaps of [hrefs]; true when any was decoded.
  Future<bool> load(Iterable<String> hrefs) async {
    var decoded = false;
    for (final href in hrefs) {
      final key = href.trim();
      if (_found.containsKey(key)) continue;
      final data = parseDataUri(key);
      if (data == null || data.mimeType.contains('svg')) continue;
      try {
        final codec = await ui.instantiateImageCodec(data.bytes);
        final frame = await codec.getNextFrame();
        codec.dispose();
        _found[key] = SvgRasterEmbedded(frame.image);
        decoded = true;
      } on Object {
        _found[key] = null;
      }
    }
    return decoded;
  }
}
