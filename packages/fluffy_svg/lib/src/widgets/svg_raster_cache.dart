import 'dart:collection';
import 'dart:ui' as ui;

import 'package:fluffy_svg/src/document/document.dart';
import 'package:flutter/scheduler.dart';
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
/// A picture too large for that is given its bitmap by [prepare], which
/// makes it while the vectors are still drawn.
///
/// Bounded by the bytes its bitmaps take, least recently used first, and
/// emptied when the platform reports memory pressure.
final class SvgRasterCache {
  /// A cache of bitmaps of at most [maxBytes] bytes together.
  SvgRasterCache({this.maxBytes = 32 * 1024 * 1024, bool? smooth})
    : _smooth = smooth ?? ui.ImageFilter.isShaderFilterSupported;

  /// Whether small bitmaps are drawn at twice their size and scaled down.
  /// Impeller, the backend that runs shader filters, antialiases an edge in
  /// few steps, which leaves thin lines uneven; Skia needs no help.
  final bool _smooth;

  /// The most pixels a bitmap smoothed so has, as it takes four times its
  /// memory while it is made.
  static const int _maxSmoothedPixels = 256 * 256;

  /// The cache the widgets of this process share.
  static final SvgRasterCache shared = SvgRasterCache();

  /// The most bytes the bitmaps take together.
  final int maxBytes;

  /// The most pixels a bitmap [rasterOf] makes has.
  static const int maxPixels = 512 * 512;

  /// The most pixels a bitmap [prepare] makes has: 8 MB of them. Larger
  /// pictures are drawn as vectors.
  static const int maxPreparedPixels = 2048 * 1024;

  final LinkedHashMap<(SvgImage, int, int), _Raster> _images = LinkedHashMap();
  var _bytes = 0;

  /// Bitmaps being rasterized ahead of time.
  final Set<Future<void>> _pending = {};

  /// The bitmaps [prepare] is making; one no longer here when it is ready
  /// was dropped meanwhile and is not kept.
  final Map<(SvgImage, int, int), _Preparing> _preparing = {};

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
    if (keptOf(image, pixelWidth, pixelHeight) case final kept?) return kept;
    misses++;
    _watchMemory();
    final picture = _record(image, pixelWidth, pixelHeight);
    // Made on the raster thread: the UI thread only queues it.
    final raster = _Raster(picture.toImageSync(pixelWidth, pixelHeight));
    _keep(key, raster);
    _settle(key, raster, picture);
    return raster.image;
  }

  /// The bitmap of [image] at this size when there is one, making none.
  ui.Image? keptOf(SvgImage image, int pixelWidth, int pixelHeight) {
    final key = (image, pixelWidth, pixelHeight);
    final kept = _images.remove(key);
    if (kept == null) return null;
    _images[key] = kept..drawnAt = _frame;
    hits++;
    return kept.image;
  }

  /// When the frame being drawn began.
  static Duration get _frame =>
      SchedulerBinding.instance.currentSystemFrameTimeStamp;

  /// Whether [bytes] fit once every bitmap last drawn before [frame] is
  /// dropped.
  bool _hasRoom(int bytes, Duration frame) {
    var taken = bytes;
    for (final (_, width, height) in _preparing.keys) {
      taken += width * height * 4;
    }
    for (final MapEntry(key: (_, width, height), :value) in _images.entries) {
      if (value.drawnAt >= frame) taken += width * height * 4;
    }
    return taken <= maxBytes;
  }

  /// Whether [prepare] makes bitmaps this large.
  bool canPrepare(int pixelWidth, int pixelHeight) =>
      pixelWidth > 0 &&
      pixelHeight > 0 &&
      pixelWidth * pixelHeight <= maxPreparedPixels &&
      pixelWidth * pixelHeight * 4 <= maxBytes;

  /// Rasterizes [image] ahead of time, for a picture too large for
  /// [rasterOf], and calls [onReady] once [keptOf] has the bitmap; nothing
  /// is called when it is dropped before.
  ///
  /// Makes none when only bitmaps drawn since [drawnAt], the frame [image]
  /// was drawn in, could make room for it: pictures shown together would
  /// push each other out, and paint again, without end.
  void prepare(
    SvgImage image,
    int pixelWidth,
    int pixelHeight,
    void Function() onReady, {
    Duration drawnAt = Duration.zero,
  }) {
    final key = (image, pixelWidth, pixelHeight);
    if (!canPrepare(pixelWidth, pixelHeight)) return;
    if (_images.containsKey(key)) {
      onReady();
      return;
    }
    if (_preparing[key] case final making?) {
      making.waiting.add(onReady);
      return;
    }
    if (!_hasRoom(pixelWidth * pixelHeight * 4, drawnAt)) return;
    misses++;
    _watchMemory();
    final making = _Preparing()..waiting.add(onReady);
    _preparing[key] = making;
    final picture = _record(image, pixelWidth, pixelHeight);
    late final Future<void> work;
    work = picture
        .toImage(pixelWidth, pixelHeight)
        .then(
          (bitmap) {
            if (!identical(_preparing[key], making)) {
              bitmap.dispose();
              return;
            }
            _preparing.remove(key);
            _keep(key, _Raster(bitmap)..settled = true);
            for (final callback in making.waiting) {
              callback();
            }
          },
          onError: (Object _) {
            if (identical(_preparing[key], making)) _preparing.remove(key);
          },
        )
        .whenComplete(() => _pending.remove(work));
    _pending.add(work);
    picture.dispose();
  }

  ui.Picture _record(SvgImage image, int pixelWidth, int pixelHeight) {
    final recorder = ui.PictureRecorder();
    image.paint(
      ui.Canvas(recorder),
      ui.Rect.fromLTWH(0, 0, pixelWidth.toDouble(), pixelHeight.toDouble()),
    );
    return recorder.endRecording();
  }

  void _keep((SvgImage, int, int) key, _Raster raster) {
    _images[key] = raster..drawnAt = _frame;
    _bytes += key.$2 * key.$3 * 4;
    while (_bytes > maxBytes && _images.length > 1) {
      _drop(_images.keys.first);
    }
  }

  /// Rasterizes [picture] ahead of time and puts the bitmap in place of the
  /// deferred one of [raster].
  void _settle((SvgImage, int, int) key, _Raster raster, ui.Picture picture) {
    final (_, pixelWidth, pixelHeight) = key;
    final smoothed = _smooth && pixelWidth * pixelHeight <= _maxSmoothedPixels;
    final drawn = switch (smoothed) {
      true => _smoothed(picture, pixelWidth, pixelHeight),
      false => picture,
    };
    late final Future<void> work;
    work = drawn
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
    if (smoothed) drawn.dispose();
    picture.dispose();
  }

  /// [picture] drawn at twice its size and scaled down, so each pixel is
  /// the average of four.
  static ui.Picture _smoothed(ui.Picture picture, int width, int height) {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
      ..scale(2)
      ..drawPicture(picture);
    final doubled = recorder.endRecording();
    final large = doubled.toImageSync(width * 2, height * 2);
    doubled.dispose();

    final halved = ui.PictureRecorder();
    ui.Canvas(halved).drawImageRect(
      large,
      ui.Rect.fromLTWH(0, 0, width * 2.0, height * 2.0),
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      ui.Paint()
        ..filterQuality = ui.FilterQuality.low
        ..isAntiAlias = false,
    );
    large.dispose();
    return halved.endRecording();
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
    _preparing.removeWhere((key, _) => identical(key.$1, image));
    final keys = [
      for (final key in _images.keys)
        if (identical(key.$1, image)) key,
    ];
    keys.forEach(_drop);
  }

  /// Disposes every bitmap.
  void clear() {
    _preparing.clear();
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

  /// When the frame it was last drawn in began.
  var drawnAt = Duration.zero;
  List<void Function()>? waiting;
}

/// A bitmap being made by [SvgRasterCache.prepare], and who waits for it.
final class _Preparing {
  final List<void Function()> waiting = [];
}

final class _MemoryPressure with WidgetsBindingObserver {
  @override
  void didHaveMemoryPressure() => SvgRasterCache.shared.clear();
}
