import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/src/session/preview_sources.dart';
import 'package:lumide_html_preview/src/session/remote_resources.dart';

/// Loads and decodes the images a page shows, keeping each decoded once and
/// disposing it with the document. Decoded pixels are the biggest memory a
/// page holds, so past [maxDecodedBytes] the images shown least recently go
/// and are decoded again if they come back; their natural size stays, so the
/// layout does not move.
final class PreviewImages extends ReplacedSizes {
  PreviewImages({
    required this.sources,
    required this.resolver,
    required this.onLoaded,
    this.onRedecoded,
    FontResolver? fonts,
    this.remote,
    this.remoteUrlOf,
    this.allowLocal = true,
    this.maxDecodedBytes = 96 * 1024 * 1024,
    this.keepFor = const Duration(seconds: 2),
  }) : _fonts = fonts ?? FontResolver();

  /// Decoded pixels kept at most, counting four bytes a pixel.
  final int maxDecodedBytes;

  /// An image shown this recently is never dropped.
  final Duration keepFor;

  /// Called after an image that was dropped is decoded again; it needs a
  /// repaint, not a layout.
  final void Function()? onRedecoded;

  final FontResolver _fonts;
  final PreviewSources sources;

  /// Where images at web addresses come from, or `null` to leave them out.
  final RemoteResources? remote;
  final PathResolver resolver;

  /// Turns a reference into the web address it names, relative ones against
  /// the page's base; `null` means a file. Without it only absolute web
  /// addresses are fetched.
  final String? Function(String source)? remoteUrlOf;

  /// Whether files on disk may be read. A web page must not read them.
  final bool allowLocal;

  /// Called after an image decoded, so the page can lay out again.
  final void Function() onLoaded;

  /// The document whose `img` elements these are; set after it exists.
  FluffyDocument? document;

  final Map<String, ui.Image> _decoded = {};
  final Map<String, ui.Size> _sizes = {};
  final Map<String, int> _shownAt = {};
  final Stopwatch _clock = Stopwatch()..start();
  var _decodedBytes = 0;
  final Map<String, SvgImage> _vectors = {};
  final Map<String, Future<bool>> _loads = {};
  final Set<String> _failed = {};

  @override
  bool isBroken(int node) {
    final source = _sourceOf(node);
    return source != null && _failed.contains(source);
  }

  /// Where a script's `<canvas>` drawings come from; set by the session.
  CanvasLayer? Function(int node)? canvasLayerOf;
  var _disposed = false;

  String? _sourceOf(int node) {
    final current = document;
    if (current == null) return null;
    return current.arena.attribute(node, Atoms.srcAttr);
  }

  @override
  ui.Size? imageSize(int node) {
    final vector = svgImage(node);
    if (vector != null) return ui.Size(vector.width, vector.height);
    final image = this.image(node);
    if (image != null) {
      return ui.Size(image.width.toDouble(), image.height.toDouble());
    }
    final source = _sourceOf(node);
    if (source == null) return null;
    return _sizes[source];
  }

  /// Decoded pixels held now, for tests and profiling.
  int get decodedBytes => _decodedBytes;

  ui.Image? _shown(String source) {
    final ready = _decoded[source];
    if (ready == null) return null;
    _shownAt[source] = _clock.elapsedMilliseconds;
    return ready;
  }

  void _trim() {
    final now = _clock.elapsedMilliseconds;
    while (_decodedBytes > maxDecodedBytes) {
      String? oldest;
      var oldestAt = now - keepFor.inMilliseconds;
      for (final source in _decoded.keys) {
        final at = _shownAt[source] ?? 0;
        if (at >= oldestAt) continue;
        oldest = source;
        oldestAt = at;
      }
      if (oldest == null) return;
      final image = _decoded.remove(oldest);
      if (image == null) return;
      _decodedBytes -= image.width * image.height * 4;
      image.dispose();
      _shownAt.remove(oldest);
      _loads.remove(oldest);
    }
  }

  static bool _isSvg(String source) {
    final lower = source.toLowerCase();
    if (lower.startsWith('data:image/svg')) return true;
    final cut = lower.indexOf(RegExp(r'[?#]'));
    final path = switch (cut < 0) {
      true => lower,
      false => lower.substring(0, cut),
    };
    return path.endsWith('.svg');
  }

  @override
  SvgImage? svgImage(int node) {
    final source = _sourceOf(node);
    if (source == null || source.isEmpty || !_isSvg(source)) return null;
    return svgForUrl(source);
  }

  @override
  SvgImage? svgForUrl(String url) {
    if (url.isEmpty || !_isSvg(url)) return null;
    final ready = _vectors[url];
    if (ready != null) return ready;
    unawaited(_ensureLoaded(url));
    // Parsing an SVG needs no waiting, so it is ready already.
    return _vectors[url];
  }

  @override
  ui.Image? image(int node) {
    final source = _sourceOf(node);
    if (source == null || source.isEmpty || _isSvg(source)) return null;
    final ready = _shown(source);
    if (ready != null) return ready;
    unawaited(_ensureLoaded(source));
    return null;
  }

  @override
  ui.Image? imageForUrl(String url) {
    if (url.isEmpty || _isSvg(url)) return null;
    final ready = _shown(url);
    if (ready != null) return ready;
    unawaited(_ensureLoaded(url));
    return null;
  }

  static String? _remoteUrl(String source) {
    final lower = source.toLowerCase();
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      return source;
    }
    if (lower.startsWith('//')) return 'https:$source';
    return null;
  }

  /// Starts loading [source] once, and tells whether it ended up usable.
  Future<bool> _ensureLoaded(String source) {
    if (_decoded.containsKey(source) || _vectors.containsKey(source)) {
      return Future.value(true);
    }
    return _loads.putIfAbsent(source, () => _loadOrFail(source));
  }

  Future<bool> _loadOrFail(String source) async {
    final ok = await _load(source);
    if (!ok && !_disposed) {
      _failed.add(source);
      // The alt text takes the place of the missing picture.
      onLoaded();
    }
    return ok;
  }

  /// Starts loading [source] now, before layout asks for it, so the file
  /// downloads while the stylesheets do.
  void preload(String source) {
    if (source.isEmpty) return;
    unawaited(_ensureLoaded(source));
  }

  /// Completes when [source] has loaded: `true` if it can be drawn.
  Future<bool> whenLoaded(String source) => _ensureLoaded(source);

  /// The canvas surface of [node], for `<canvas>` elements scripts draw on.
  @override
  CanvasLayer? canvasLayer(int node) => canvasLayerOf?.call(node);

  Future<bool> _load(String source) async {
    final url = switch (remoteUrlOf) {
      final resolve? => resolve(source),
      null => _remoteUrl(source),
    };
    Uint8List? bytes;
    var fromNetwork = false;
    if (url != null) {
      final fetched = remote;
      if (fetched == null) return false;
      bytes = await fetched.fetch(url, destination: 'image');
      fromNetwork = true;
    } else {
      bytes = _bytesFor(source);
    }
    if (bytes == null || bytes.isEmpty || _disposed) return false;
    if (_isSvg(source)) {
      final vector = SvgImage.parse(
        utf8.decode(bytes, allowMalformed: true),
        _fonts,
      );
      if (vector == null || _disposed) return false;
      _vectors[source] = vector;
      if (fromNetwork) onLoaded();
      return true;
    }
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (_disposed) {
        frame.image.dispose();
        return false;
      }
      final known = _sizes.containsKey(source);
      _decoded[source] = frame.image;
      _decodedBytes += frame.image.width * frame.image.height * 4;
      _shownAt[source] = _clock.elapsedMilliseconds;
      _sizes[source] = ui.Size(
        frame.image.width.toDouble(),
        frame.image.height.toDouble(),
      );
      _trim();
      switch (known) {
        case true:
          onRedecoded?.call();
        case false:
          onLoaded();
      }
      return true;
    } on Exception {
      return false;
    }
  }

  /// Bytes of an object URL (`blob:`) a script made, if it is still alive.
  Uint8List? Function(String url)? blobBytes;

  Uint8List? _bytesFor(String source) {
    if (source.startsWith('data:')) return decodeDataUri(source);
    if (source.startsWith('blob:')) return blobBytes?.call(source);
    if (!allowLocal || !resolver.isLocal(source)) return null;
    return sources.readBytes(resolver.resolve(source));
  }

  void dispose() {
    _disposed = true;
    for (final image in _decoded.values) {
      image.dispose();
    }
    _decoded.clear();
    _decodedBytes = 0;
  }
}

/// The bytes inside a `data:` address, or `null` when it is malformed.
Uint8List? decodeDataUri(String source) {
  final comma = source.indexOf(',');
  if (comma < 0) return null;
  final header = source.substring(0, comma);
  final payload = source.substring(comma + 1);
  if (header.contains(';base64')) {
    try {
      return base64.decode(base64.normalize(payload));
    } on FormatException {
      return null;
    }
  }
  return Uint8List.fromList(utf8.encode(Uri.decodeFull(payload)));
}
