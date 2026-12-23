import 'dart:async';
import 'dart:ui' as ui;

import 'package:fluffy_html_view/src/html_image_cache.dart';
import 'package:fluffy_html_view/src/html_image_loader.dart';
import 'package:fluffy_render/fluffy_render.dart';

/// The pictures of one view, loaded as its page asks for them.
final class HtmlImages implements DocumentImages {
  HtmlImages({required this.loader, this.baseUrl, HtmlImageCache? cache})
    : _cache = cache ?? HtmlImageCache.shared;

  final HtmlImageLoader loader;

  /// What the relative addresses of the page are resolved against.
  final Uri? baseUrl;

  final HtmlImageCache _cache;
  final Map<String, HtmlPicture> _shown = {};
  final Set<String> _failed = {};
  final Set<String> _asked = {};
  final List<void Function(String url)> _listeners = [];
  var _disposed = false;

  HtmlPicture? _pictureOf(String url) {
    final shown = _shown[url];
    if (shown != null || _disposed || _failed.contains(url)) return shown;
    if (_asked.contains(url)) return null;
    final address = addressOf(url, baseUrl);
    if (address != null) {
      if (_cache.take(loader, address) case final kept?) {
        return _shown[url] = kept;
      }
    }
    _asked.add(url);
    unawaited(_load(url, address));
    return null;
  }

  Future<void> _load(String url, String? address) async {
    final picture = switch (address) {
      final found? => await _cache.load(loader, found),
      null => await Future<HtmlPicture?>.value(),
    };
    if (_disposed) {
      _release(picture);
      return;
    }
    _asked.remove(url);
    switch (picture) {
      case final loaded?:
        _shown[url] = loaded;
      case null:
        _failed.add(url);
    }
    for (final listener in List.of(_listeners)) {
      listener(url);
    }
  }

  /// [url] as an absolute address, or `null` when nothing says what it is
  /// relative to.
  static String? addressOf(String url, Uri? baseUrl) {
    final written = url.trim();
    if (written.length > 5 &&
        written.substring(0, 5).toLowerCase() == 'data:') {
      return written;
    }
    final uri = Uri.tryParse(written);
    if (uri == null) return null;
    if (uri.hasScheme) return '$uri';
    if (baseUrl != null) return '${baseUrl.resolveUri(uri)}';
    return switch (uri.hasAuthority) {
      true => 'https:$uri',
      false => null,
    };
  }

  static void _release(HtmlPicture? picture) {
    if (picture is HtmlBitmap) picture.image.dispose();
  }

  @override
  ui.Size? sizeOf(String url) => switch (_pictureOf(url)) {
    HtmlBitmap(:final natural) => natural,
    _ => null,
  };

  @override
  ui.Image? bitmapOf(String url) => switch (_pictureOf(url)) {
    HtmlBitmap(:final image) => image,
    _ => null,
  };

  @override
  SvgImage? vectorOf(String url) => switch (_pictureOf(url)) {
    HtmlVector(:final image) => image,
    _ => null,
  };

  @override
  bool hasFailed(String url) => _failed.contains(url);

  @override
  void addListener(void Function(String url) listener) =>
      _listeners.add(listener);

  @override
  void removeListener(void Function(String url) listener) =>
      _listeners.remove(listener);

  void dispose() {
    _disposed = true;
    _shown.values.forEach(_release);
    _shown.clear();
    _listeners.clear();
  }
}
