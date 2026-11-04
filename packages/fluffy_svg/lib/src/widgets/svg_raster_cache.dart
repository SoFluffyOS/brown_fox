import 'dart:collection';
import 'dart:ui' as ui;

import 'package:fluffy_svg/src/document/document.dart';
import 'package:flutter/widgets.dart';

/// SVG pictures rasterized once at the size and pixel ratio they are shown
/// at, as a font's glyphs are: each frame then draws a bitmap instead of
/// replaying the picture's paths. Colors applied when drawing (a color
/// filter, or the tint of an icon painted only in `currentColor`) are not
/// part of the key, so a hover or theme change draws the same bitmap.
///
/// Bounded by the bytes its bitmaps take, least recently used first, and
/// emptied when the platform reports memory pressure.
final class SvgRasterCache {
  SvgRasterCache({this.maxBytes = 32 * 1024 * 1024});

  /// The cache the widgets of this process share.
  static final SvgRasterCache shared = SvgRasterCache();

  /// The most bytes the bitmaps take together.
  final int maxBytes;

  /// The most pixels one bitmap has; larger pictures are drawn as vectors.
  static const int maxPixels = 512 * 512;

  final LinkedHashMap<(SvgImage, int, int), ui.Image> _images = LinkedHashMap();
  var _bytes = 0;

  /// Bitmaps drawn from the cache and bitmaps made, for tests.
  int hits = 0;
  int misses = 0;

  int get length => _images.length;

  /// The bytes the cached bitmaps take.
  int get bytes => _bytes;

  /// [image] rasterized into a [pixelWidth] by [pixelHeight] bitmap, or
  /// `null` when that is too large to keep.
  ui.Image? rasterOf(SvgImage image, int pixelWidth, int pixelHeight) {
    if (pixelWidth <= 0 || pixelHeight <= 0) return null;
    if (pixelWidth * pixelHeight > maxPixels) return null;
    final key = (image, pixelWidth, pixelHeight);
    final kept = _images.remove(key);
    if (kept != null) {
      _images[key] = kept;
      hits++;
      return kept;
    }
    misses++;
    _watchMemory();
    final recorder = ui.PictureRecorder();
    image.paint(
      ui.Canvas(recorder),
      ui.Rect.fromLTWH(0, 0, pixelWidth.toDouble(), pixelHeight.toDouble()),
    );
    final picture = recorder.endRecording();
    // Made on the raster thread: the UI thread only queues it.
    final raster = picture.toImageSync(pixelWidth, pixelHeight);
    picture.dispose();
    _images[key] = raster;
    _bytes += pixelWidth * pixelHeight * 4;
    while (_bytes > maxBytes && _images.length > 1) {
      final oldest = _images.keys.first;
      _drop(oldest);
    }
    return raster;
  }

  void _drop((SvgImage, int, int) key) {
    final image = _images.remove(key);
    if (image == null) return;
    _bytes -= key.$2 * key.$3 * 4;
    image.dispose();
  }

  /// Drops the bitmaps of [image], as when what it shows changed.
  void evict(SvgImage image) {
    final keys = [
      for (final key in _images.keys)
        if (identical(key.$1, image)) key,
    ];
    keys.forEach(_drop);
  }

  /// Disposes every bitmap.
  void clear() {
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
    _bytes = 0;
  }

  static _MemoryPressure? _observer;

  void _watchMemory() {
    if (_observer != null) return;
    final binding = WidgetsBinding.instance;
    final observer = _MemoryPressure();
    binding.addObserver(observer);
    _observer = observer;
  }
}

final class _MemoryPressure with WidgetsBindingObserver {
  @override
  void didHaveMemoryPressure() => SvgRasterCache.shared.clear();
}
