import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/content/display_list.dart';
import 'package:fluffy_pdf/src/fonts/font_program.dart';
import 'package:fluffy_pdf/src/graphics/path_buffer.dart';
import 'package:fluffy_pdf/src/raster/coverage.dart';

/// The glyphs of a page at one scale, ready for `Canvas.drawRawAtlas`.
typedef GlyphSprites = ({
  /// Premultiplied RGBA pixels, or nothing if every glyph is a path.
  Uint8List pixels,
  int width,
  int height,

  /// Where each glyph goes, in points, four numbers each.
  Float32List transforms,

  /// Where each glyph is in the atlas, four numbers each.
  Float32List rects,

  /// Glyphs too large for the atlas: the index of the glyph, then how many
  /// verbs of [verbs] are its outline.
  Int32List outlines,
  Uint8List verbs,
  Float32List points,
});

/// Finds the outline of a glyph by its key in [DisplayList.glyphs].
typedef GlyphOutline = PathBuffer Function(int key);

/// Draws the glyphs that display lists use into one image.
final class GlyphAtlas {
  GlyphAtlas(this.outline);

  final GlyphOutline outline;

  static final CoverageRasterizer _rasterizer = CoverageRasterizer();

  /// Glyphs taller than this many pixels are drawn as paths.
  static const int _maxGlyph = 160;

  /// The most places between two pixels that a glyph can start at.
  static const int _maxPhases = 4;

  /// How many places glyphs of [size] pixels to the em can start at. On large
  /// ones, a fraction of a pixel cannot be seen.
  static int _phasesFor(double size) {
    if (size < 24) return _maxPhases;
    if (size < 40) return 2;
    return 1;
  }

  static const int _width = 1024;
  static const int _maxHeight = 4096;

  /// Draws every glyph of [list] at [scale] pixels to the point.
  GlyphSprites build(DisplayList list, double scale) {
    final count = list.glyphs.length;
    final transforms = Float32List(count * 4);
    final rects = Float32List(count * 4);
    final outlines = <int>[];
    final large = PathBuffer();
    var pixels = Uint32List(0);
    var capacity = 0;
    var x = 1;
    var y = 1;
    var rowHeight = 0;
    final inverse = 1 / scale;
    // Slots by glyph, matrix and phase: left, top, width, height, x and y.
    final slots = <int, Map<int, Int32List?>>{};
    final matrices = list.matrices;
    final phaseCounts = Uint8List(matrices.length ~/ 4);
    for (var i = 0; i < phaseCounts.length; i++) {
      final at = i * 4;
      final area =
          matrices[at] * matrices[at + 3] - matrices[at + 1] * matrices[at + 2];
      phaseCounts[i] = _phasesFor(math.sqrt(area.abs()) * scale);
    }

    for (var i = 0; i < count; i++) {
      final key = list.glyphs[i];
      final matrix = list.glyphMatrices[i];
      final placeX = list.glyphPlaces[i * 2] * scale;
      final placeY = list.glyphPlaces[i * 2 + 1] * scale;
      final phases = phaseCounts[matrix];
      var cellX = placeX.floor();
      var phase = ((placeX - cellX) * phases).round();
      if (phase == phases) {
        phase = 0;
        cellX++;
      }
      final cellY = placeY.round();
      final byGlyph = slots[key] ??= {};
      final slotKey = matrix * _maxPhases + phase;
      var slot = byGlyph[slotKey];
      if (slot == null && !byGlyph.containsKey(slotKey)) {
        final path = outline(key);
        final at = matrix * 4;
        final a = list.matrices[at] * scale;
        final b = list.matrices[at + 1] * scale;
        final c = list.matrices[at + 2] * scale;
        final d = list.matrices[at + 3] * scale;
        final e = phase / phases;
        final raster = _rasterizer;
        if (!path.isEmpty && raster.measure(path, a, b, c, d, e, 0)) {
          final width = raster.width;
          final height = raster.height;
          if (x + width + 1 > _width) {
            x = 1;
            y += rowHeight + 1;
            rowHeight = 0;
          }
          final isLarge =
              width > _maxGlyph ||
              height > _maxGlyph ||
              y + height + 1 > _maxHeight;
          if (isLarge) {
            slot = Int32List(0);
          } else {
            if (height > rowHeight) rowHeight = height;
            final needed = y + rowHeight + 1;
            if (needed > capacity) {
              capacity = (needed + 63) & ~63;
              if (capacity < needed * 3 ~/ 2) capacity = needed * 3 ~/ 2;
              if (capacity > _maxHeight) capacity = _maxHeight;
              final grown = Uint32List(_width * capacity);
              grown.setRange(0, pixels.length, pixels);
              pixels = grown;
            }
            raster.draw(path, a, b, c, d, e, 0, pixels, _width, x, y);
            slot = Int32List(6)
              ..[0] = raster.left
              ..[1] = raster.top
              ..[2] = width
              ..[3] = height
              ..[4] = x
              ..[5] = y;
            x += width + 1;
          }
        }
        byGlyph[slotKey] = slot;
      }
      if (slot == null || slot.isEmpty) {
        // The first pixel is blank. Skia drops all glyphs after one without
        // a size.
        transforms[i * 4] = inverse;
        rects[i * 4 + 2] = 1;
        rects[i * 4 + 3] = 1;
      }
      if (slot == null) continue;
      if (slot.isEmpty) {
        final before = large.verbCount;
        final at = matrix * 4;
        large.addPath(
          outline(key),
          list.matrices[at],
          list.matrices[at + 1],
          list.matrices[at + 2],
          list.matrices[at + 3],
          list.glyphPlaces[i * 2],
          list.glyphPlaces[i * 2 + 1],
        );
        outlines
          ..add(i)
          ..add(large.verbCount - before);
        continue;
      }
      final at = i * 4;
      transforms[at] = inverse;
      transforms[at + 2] = (cellX + slot[0]) * inverse;
      transforms[at + 3] = (cellY + slot[1]) * inverse;
      rects[at] = slot[4].toDouble();
      rects[at + 1] = slot[5].toDouble();
      rects[at + 2] = (slot[4] + slot[2]).toDouble();
      rects[at + 3] = (slot[5] + slot[3]).toDouble();
    }
    final height = switch (capacity) {
      0 => 0,
      // The last row can start below the end, with nothing in it.
      _ => math.min(y + rowHeight + 1, capacity),
    };
    return (
      // Copies, since sending a part of a list to another isolate would send
      // all of it.
      pixels: Uint8List.sublistView(pixels.sublist(0, _width * height)),
      width: _width,
      height: height,
      transforms: transforms,
      rects: rects,
      outlines: Int32List.fromList(outlines),
      verbs: large.verbs.sublist(0, large.verbCount),
      points: large.points.sublist(0, large.pointCount),
    );
  }
}

/// Keeps the outlines of the glyphs of one font.
final class OutlineCache {
  OutlineCache(this.program);

  final FontProgram program;
  final Map<int, PathBuffer> _paths = {};

  PathBuffer operator [](int glyph) {
    final known = _paths[glyph];
    if (known != null) return known;
    final path = PathBuffer();
    program.outline(glyph, path);
    return _paths[glyph] = path;
  }
}
