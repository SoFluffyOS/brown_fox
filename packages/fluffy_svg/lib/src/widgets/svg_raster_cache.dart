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
/// A bitmap is drawn in the frame that asks for it (`Picture.toImageSync`)
/// and rasterized again ahead of time (`Picture.toImage`), which replaces
/// it once ready: an image made by `toImageSync` is a deferred one that a
/// software rasterizer draws again each time it is shown, which cost the
/// 200-icon grid more than its paths. Pictures that drew the first are
/// told (see [onSettled]) and paint again.
///
/// Bounded by the bytes its bitmaps take, least recently used first, and
/// emptied when the platform reports memory pressure.
final class SvgRasterCache {
  /// A cache of bitmaps of at most [maxBytes] bytes together.
  SvgRasterCache({this.maxBytes = 32 * 1024 * 1024});

  /// The cache the widgets of this process share.
  static final SvgRasterCache shared = SvgRasterCache();

  /// The most bytes the bitmaps take together.
  final int maxBytes;

  /// The most pixels one bitmap has; larger pictures are drawn as vectors.
  static const int maxPixels = 512 * 512;

  final LinkedHashMap<(SvgImage, int, int), _Raster> _images = LinkedHashMap();
  var _bytes = 0;

  /// Bitmaps being rasterized ahead of time.
  final Set<Future<void>> _pending = {};

  /// Bitmaps drawn from the cache and bitmaps made, for tests.
  int hits = 0;

  /// Bitmaps made because none was kept.
  int misses = 0;

  /// The number of bitmaps held.
  int get length => _images.length;

  /// The bytes the cached bitmaps take.
  int get bytes => _bytes;

  /// [image] rasterized into a [pixelWidth] by [pixelHeight] bitmap, or
  /// `null` when that is too large to keep. Draw it at once and do not keep
  /// it: the cache disposes it when it replaces it (see [onSettled]) or
  /// drops it.
  ui.Image? rasterOf(SvgImage image, int pixelWidth, int pixelHeight) {
    if (pixelWidth <= 0 || pixelHeight <= 0) return null;
    if (pixelWidth * pixelHeight > maxPixels) return null;
    final key = (image, pixelWidth, pixelHeight);
    final kept = _images.remove(key);
    if (kept != null) {
      _images[key] = kept;
      hits++;
      return kept.image;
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
    final raster = _Raster(picture.toImageSync(pixelWidth, pixelHeight));
    _images[key] = raster;
    _settle(key, raster, picture);
    _bytes += pixelWidth * pixelHeight * 4;
    while (_bytes > maxBytes && _images.length > 1) {
      final oldest = _images.keys.first;
      _drop(oldest);
    }
    return raster.image;
  }

  /// Rasterizes [picture] ahead of time and puts the bitmap in place of the
  /// deferred one of [raster].
  void _settle((SvgImage, int, int) key, _Raster raster, ui.Picture picture) {
    final (_, pixelWidth, pixelHeight) = key;
    late final Future<void> work;
    work = picture
        .toImage(pixelWidth, pixelHeight)
        .then(
          (settled) {
            final current = _images[key];
            if (!identical(current, raster)) {
              settled.dispose();
              return;
            }
            raster.image.dispose();
            raster.image = settled;
          },
          onError: (Object _) {},
        )
        .whenComplete(() {
          _pending.remove(work);
          raster.settled = true;
          final waiting = raster.waiting;
          raster.waiting = null;
          if (waiting == null) return;
          for (final callback in waiting) {
            callback();
          }
        });
    _pending.add(work);
    picture.dispose();
  }

  /// Whether the bitmap of [image] at this size is the one rasterized
  /// ahead of time (or none is kept).
  bool isSettled(SvgImage image, int pixelWidth, int pixelHeight) =>
      _images[(image, pixelWidth, pixelHeight)]?.settled ?? true;

  /// Calls [callback] once when the bitmap of [image] at this size is
  /// replaced by the one rasterized ahead of time; never when it is
  /// already.
  void onSettled(
    SvgImage image,
    int pixelWidth,
    int pixelHeight,
    void Function() callback,
  ) {
    final raster = _images[(image, pixelWidth, pixelHeight)];
    if (raster == null || raster.settled) return;
    (raster.waiting ??= []).add(callback);
  }

  /// Completes when every bitmap asked for so far is rasterized ahead.
  Future<void> get settled => Future.wait(List.of(_pending));

  void _drop((SvgImage, int, int) key) {
    final raster = _images.remove(key);
    if (raster == null) return;
    _bytes -= key.$2 * key.$3 * 4;
    raster.image.dispose();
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
    for (final raster in _images.values) {
      raster.image.dispose();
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

/// A kept bitmap: drawn at once, then replaced by one rasterized ahead.
final class _Raster {
  _Raster(this.image);

  ui.Image image;
  var settled = false;
  List<void Function()>? waiting;
}

final class _MemoryPressure with WidgetsBindingObserver {
  @override
  void didHaveMemoryPressure() => SvgRasterCache.shared.clear();
}
