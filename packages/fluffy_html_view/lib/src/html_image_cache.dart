import 'dart:collection';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_html_view/src/html_image_loader.dart';
import 'package:fluffy_svg/engine.dart';

/// A picture loaded for a page.
sealed class HtmlPicture {
  const HtmlPicture();
}

/// A bitmap, whose [natural] size may be larger than the pixels kept.
final class HtmlBitmap extends HtmlPicture {
  const HtmlBitmap(this.image, this.natural);

  final ui.Image image;
  final ui.Size natural;

  int get bytes => image.width * image.height * 4;
}

/// An SVG picture.
final class HtmlVector extends HtmlPicture {
  const HtmlVector(this.image);

  final SvgImage image;
}

typedef _Key = (HtmlImageLoader loader, String address);

/// The pictures every view shares, so a row scrolled out of a list and back
/// shows its pictures at once. Bounded by the bytes of the bitmaps, the
/// least recently used first out.
final class HtmlImageCache {
  HtmlImageCache({this.maxBytes = 64 * 1024 * 1024});

  static final HtmlImageCache shared = HtmlImageCache();

  /// The longest side of the pixels kept of a bitmap: a photo of twelve
  /// megapixels would take 48 MB whole.
  static const int maxSide = 2048;

  final int maxBytes;

  final LinkedHashMap<_Key, HtmlPicture> _kept = LinkedHashMap();
  final Map<_Key, Future<HtmlPicture?>> _loading = {};
  final List<ui.Image> _dropped = [];
  var _waiters = 0;
  var _bytes = 0;

  /// The bytes the bitmaps kept take.
  int get bytes => _bytes;

  /// The picture kept for [address], a copy the caller disposes.
  HtmlPicture? take(HtmlImageLoader loader, String address) {
    final key = (loader, address);
    final picture = _kept.remove(key);
    if (picture == null) return null;
    _kept[key] = picture;
    return _copyOf(picture);
  }

  /// Loads the picture at [address] once for all who ask, a copy for each
  /// to dispose; `null` when it cannot be had.
  Future<HtmlPicture?> load(HtmlImageLoader loader, String address) async {
    if (take(loader, address) case final kept?) return kept;
    final key = (loader, address);
    _waiters++;
    try {
      final picture = await (_loading[key] ??= _load(key));
      return switch (picture) {
        final loaded? => _copyOf(loaded),
        null => null,
      };
    } finally {
      _waiters--;
      _disposeDropped();
    }
  }

  Future<HtmlPicture?> _load(_Key key) async {
    final (loader, address) = key;
    try {
      final data = parseDataUri(address);
      final bytes = switch (data) {
        final inline? => inline.bytes,
        null => await loader(Uri.parse(address)),
      };
      if (bytes == null || bytes.isEmpty) return null;
      final picture = await _decode(data?.mimeType ?? '', bytes);
      if (picture != null) _keep(key, picture);
      return picture;
    } on Object {
      // Whatever a loader throws, the page shows the picture's alt text.
      return null;
    } finally {
      _loading.remove(key)?.ignore();
    }
  }

  static Future<HtmlPicture?> _decode(String mimeType, Uint8List bytes) async {
    if (looksLikeSvg(mimeType, bytes)) {
      final text = decodeSvgBytes(bytes);
      // A page draws its pictures once: the filters' shaders come first.
      if (text.contains('<fe')) await SvgFilterShaders.load();
      final image = SvgCache.shared.parse(text);
      if (image == null) return null;
      if (image.hasImages) await image.loadImages();
      return HtmlVector(image);
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    var natural = ui.Size.zero;
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (width, height) {
        natural = ui.Size(width.toDouble(), height.toDouble());
        final fits = width <= maxSide && height <= maxSide;
        return switch ((fits, width >= height)) {
          (true, _) => const ui.TargetImageSize(),
          (false, true) => const ui.TargetImageSize(width: maxSide),
          (false, false) => const ui.TargetImageSize(height: maxSide),
        };
      },
    );
    final frame = await codec.getNextFrame();
    codec.dispose();
    return HtmlBitmap(frame.image, natural);
  }

  void _keep(_Key key, HtmlPicture picture) {
    _kept[key] = picture;
    if (picture is HtmlBitmap) _bytes += picture.bytes;
    while (_bytes > maxBytes && _kept.length > 1) {
      _drop(_kept.keys.first);
    }
  }

  void _drop(_Key key) {
    final picture = _kept.remove(key);
    if (picture is! HtmlBitmap) return;
    _bytes -= picture.bytes;
    _dropped.add(picture.image);
    _disposeDropped();
  }

  /// Lets the dropped bitmaps go once nobody waits for a load, who may be
  /// about to copy one.
  void _disposeDropped() {
    if (_waiters > 0) return;
    for (final image in _dropped) {
      image.dispose();
    }
    _dropped.clear();
  }

  static HtmlPicture _copyOf(HtmlPicture picture) => switch (picture) {
    HtmlBitmap(:final image, :final natural) => HtmlBitmap(
      image.clone(),
      natural,
    ),
    HtmlVector() => picture,
  };

  /// Forgets every picture; the views showing one keep theirs.
  void clear() {
    for (final key in _kept.keys.toList()) {
      _drop(key);
    }
  }
}
