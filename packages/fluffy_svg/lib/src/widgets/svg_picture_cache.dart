import 'dart:collection';
import 'dart:ui' as ui;

import 'package:fluffy_svg/src/document/document.dart';

/// Pictures of SVG documents recorded at the sizes they were drawn at, so a
/// picture shown again at the same size (an icon in a list) is replayed
/// instead of drawn from its tree. Bounded by count; the least recently used
/// is disposed first.
final class SvgPictureCache {
  /// A cache of at most [maxEntries] drawn pictures.
  SvgPictureCache({this.maxEntries = 512});

  /// The cache the widgets of this process share.
  static final SvgPictureCache shared = SvgPictureCache();

  /// The most pictures the cache keeps.
  final int maxEntries;

  final LinkedHashMap<(SvgImage, double, double), ui.Picture> _pictures =
      LinkedHashMap();

  /// Pictures replayed and pictures recorded, for tests.
  int hits = 0;

  /// Pictures drawn because none was kept.
  int misses = 0;

  /// The number of pictures held.
  int get length => _pictures.length;

  /// The picture of [image] drawn into a [width] by [height] box at the
  /// origin.
  ui.Picture pictureOf(SvgImage image, double width, double height) {
    final key = (image, _rounded(width), _rounded(height));
    final kept = _pictures.remove(key);
    if (kept != null) {
      _pictures[key] = kept;
      hits++;
      return kept;
    }
    misses++;
    final recorder = ui.PictureRecorder();
    image.paint(ui.Canvas(recorder), ui.Rect.fromLTWH(0, 0, key.$2, key.$3));
    final picture = recorder.endRecording();
    _pictures[key] = picture;
    while (_pictures.length > maxEntries) {
      final oldest = _pictures.keys.first;
      _pictures.remove(oldest)?.dispose();
    }
    return picture;
  }

  /// Drops the pictures of [image], as when fonts it draws text in arrived.
  void evict(SvgImage image) {
    final keys = [
      for (final key in _pictures.keys)
        if (identical(key.$1, image)) key,
    ];
    for (final key in keys) {
      _pictures.remove(key)?.dispose();
    }
  }

  /// Disposes every picture.
  void clear() {
    for (final picture in _pictures.values) {
      picture.dispose();
    }
    _pictures.clear();
  }

  static double _rounded(double value) => (value * 100).roundToDouble() / 100;
}
