import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/src/session/preview_sources.dart';
import 'package:lumide_html_preview/src/session/remote_resources.dart';

/// Loads and decodes the images a page shows, keeping each decoded once and
/// disposing it with the document.
final class PreviewImages extends ReplacedSizes {
  PreviewImages({
    required this.sources,
    required this.resolver,
    required this.onLoaded,
    FontResolver? fonts,
    this.remote,
  }) : _fonts = fonts ?? FontResolver();

  final FontResolver _fonts;
  final PreviewSources sources;

  /// Where images at web addresses come from, or `null` to leave them out.
  final RemoteResources? remote;
  final PathResolver resolver;

  /// Called after an image decoded, so the page can lay out again.
  final void Function() onLoaded;

  /// The document whose `img` elements these are; set after it exists.
  FluffyDocument? document;

  final Map<String, ui.Image> _decoded = {};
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
    if (image == null) return null;
    return ui.Size(image.width.toDouble(), image.height.toDouble());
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
    final ready = _decoded[source];
    if (ready != null) return ready;
    unawaited(_ensureLoaded(source));
    return null;
  }

  @override
  ui.Image? imageForUrl(String url) {
    if (url.isEmpty || _isSvg(url)) return null;
    final ready = _decoded[url];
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

  /// Completes when [source] has loaded: `true` if it can be drawn.
  Future<bool> whenLoaded(String source) => _ensureLoaded(source);

  /// The canvas surface of [node], for `<canvas>` elements scripts draw on.
  @override
  CanvasLayer? canvasLayer(int node) => canvasLayerOf?.call(node);

  Future<bool> _load(String source) async {
    final url = _remoteUrl(source);
    Uint8List? bytes;
    var fromNetwork = false;
    if (url != null) {
      final fetched = remote;
      if (fetched == null) return false;
      bytes = await fetched.fetch(url);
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
      _decoded[source] = frame.image;
      onLoaded();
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
    if (!resolver.isLocal(source)) return null;
    return sources.readBytes(resolver.resolve(source));
  }

  void dispose() {
    _disposed = true;
    for (final image in _decoded.values) {
      image.dispose();
    }
    _decoded.clear();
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
