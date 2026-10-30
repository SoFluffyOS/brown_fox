import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/src/session/preview_sources.dart';
import 'package:lumide_html_preview/src/session/remote_resources.dart';
import 'package:lumide_html_preview/src/session/shared_images.dart';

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
    this.maxDecodedSide = 2048,
    SharedImages? shared,
  }) : _fonts = fonts ?? FontResolver(),
       _shared = shared ?? SharedImages.instance;

  /// Decoded pixels kept at most, counting four bytes a pixel.
  final int maxDecodedBytes;

  /// An image shown this recently is never dropped.
  final Duration keepFor;

  /// The longest side of the pixels kept for a picture. A larger file is
  /// decoded at a smaller size, so a photo of twelve megapixels does not take
  /// fifty megabytes; its natural size, and so the layout, is the file's.
  final int maxDecodedSide;

  /// Where pictures of web addresses are kept for every page to use.
  final SharedImages _shared;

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
    final source = _sourceOf(node);
    if (source == null) return null;
    // Asking starts the load, and remembers the box so it alone is laid out
    // again when the picture arrives.
    image(node);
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

  /// Drops every decoded picture, keeping its size so layout stays, for a
  /// page in the background; each is decoded again when it is drawn.
  void releaseDecoded() {
    for (final image in _decoded.values) {
      image.dispose();
    }
    for (final source in _decoded.keys) {
      _loads.remove(source);
    }
    _decoded.clear();
    _shownAt.clear();
    _decodedBytes = 0;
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
    final ready = svgForUrl(source);
    if (ready == null) _waiting.putIfAbsent(source, () => {}).add(node);
    return ready;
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
    final ready = _shown(source) ?? _fromShared(source);
    if (ready != null) return ready;
    _waiting.putIfAbsent(source, () => {}).add(node);
    unawaited(_ensureLoaded(source));
    return null;
  }

  /// The picture another page already decoded for [source], taken now that
  /// a box asks for it, so it is in place before that box is laid out.
  ui.Image? _fromShared(String source) {
    final url = _urlOf(source);
    if (url == null || _isSvg(source) || _disposed) return null;
    final kept = _shared.take(url);
    if (kept == null) return null;
    _decoded[source] = kept.image;
    _decodedBytes += kept.image.width * kept.image.height * 4;
    _shownAt[source] = _clock.elapsedMilliseconds;
    _sizes[source] = kept.natural;
    _trim();
    return _decoded[source];
  }

  String? _urlOf(String source) => switch (remoteUrlOf) {
    final resolve? => resolve(source),
    null => _remoteUrl(source),
  };

  /// Boxes that asked for a picture that was not there yet, by source.
  final Map<String, Set<int>> _waiting = {};

  /// Addresses layout sized a generated box by, which need layout again.
  final Set<String> _layoutUrls = {};

  @override
  void layoutUsesUrl(String url) => _layoutUrls.add(url);

  @override
  ui.Size? naturalSizeForUrl(String url) {
    imageForUrl(url);
    return _sizes[url];
  }

  @override
  ui.Image? imageForUrl(String url) {
    if (url.isEmpty || _isSvg(url)) return null;
    final ready = _shown(url) ?? _fromShared(url);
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
      _arrived(source);
    }
    return ok;
  }

  /// A picture, or its failure, is known: the boxes that waited for it are
  /// laid out again and painted, and nothing else is. Without a document to
  /// tell, [onLoaded] answers for the whole page.
  void _arrived(String source) {
    final nodes = _waiting.remove(source);
    final usedByLayout = _layoutUrls.remove(source);
    final shown = document;
    if (shown == null || usedByLayout) {
      onLoaded();
      return;
    }
    if (nodes != null) {
      final arena = shown.arena;
      final drawn = !_failed.contains(source);
      for (final node in nodes) {
        if (node >= arena.length || !arena.isElement(node)) continue;
        // A picture in a box of a set size only needs painting: on a page
        // of 2,000 pictures each arrival laid out the line of all of them.
        final keepsSize = drawn && _keepsSize(shown, node);
        arena.markDirty(node, switch (keepsSize) {
          true => DirtyFlags.paint,
          false => DirtyFlags.layout | DirtyFlags.paint,
        });
      }
    }
    shown.notifyChanged();
  }

  /// Whether the picture element [node] is as big whatever it shows: its
  /// width and height are set, by its style, neither as a percentage, or
  /// by its `width` and `height` attributes where its style leaves them.
  static bool _keepsSize(FluffyDocument document, int node) {
    final arena = document.arena;
    if (arena.tagAtom[node] != Atoms.img) return false;
    final style = document.layout.style(node);
    bool set(int prop, int attribute) {
      if (style.kindOf(prop) == ValueKind.length) {
        return style.percentOf(prop) == 0;
      }
      if (!style.isAuto(prop)) return false;
      final value = arena.attribute(node, attribute)?.trim() ?? '';
      return double.tryParse(value) != null;
    }

    return set(Prop.width, Atoms.width) && set(Prop.height, Atoms.height);
  }

  /// Starts loading [source] now, before layout asks for it, so the file
  /// downloads while the stylesheets do.
  void preload(String source) {
    if (source.isEmpty) return;
    // A picture another page decoded is taken when its box asks for it: a
    // page of thousands then copies only those it lays out.
    final url = _urlOf(source);
    if (url != null && !_isSvg(source) && _shared.contains(url)) return;
    unawaited(_ensureLoaded(source));
  }

  /// Completes when [source] has loaded: `true` if it can be drawn.
  Future<bool> whenLoaded(String source) => _ensureLoaded(source);

  /// The canvas surface of [node], for `<canvas>` elements scripts draw on.
  @override
  CanvasLayer? canvasLayer(int node) => canvasLayerOf?.call(node);

  Future<bool> _load(String source) async {
    final url = _urlOf(source);
    if (url != null && !_isSvg(source)) {
      final kept = _shared.take(url);
      if (kept != null) {
        _keep(source, kept.image, kept.natural);
        return true;
      }
    }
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
      final vector = SvgCache.shared.parse(
        utf8.decode(bytes, allowMalformed: true),
        _fonts,
      );
      if (vector == null || _disposed) return false;
      _vectors[source] = vector;
      if (fromNetwork) _arrived(source);
      return true;
    }
    return _decode(source, url, bytes);
  }

  /// Decodes [bytes] off the main thread, at most [maxDecodedSide] a side.
  Future<bool> _decode(String source, String? url, Uint8List bytes) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final natural = ui.Size(
        descriptor.width.toDouble(),
        descriptor.height.toDouble(),
      );
      final isWide = descriptor.width >= descriptor.height;
      final longest = switch (isWide) {
        true => descriptor.width,
        false => descriptor.height,
      };
      final shrink = longest > maxDecodedSide;
      codec = await descriptor.instantiateCodec(
        targetWidth: switch (shrink && isWide) {
          true => maxDecodedSide,
          false => null,
        },
        targetHeight: switch (shrink && !isWide) {
          true => maxDecodedSide,
          false => null,
        },
      );
      final frame = await codec.getNextFrame();
      if (_disposed) {
        frame.image.dispose();
        return false;
      }
      if (url != null) _shared.put(url, frame.image, natural);
      _keep(source, frame.image, natural);
      return true;
    } on Exception {
      return false;
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  /// Holds [image] for [source] and tells the page about it.
  void _keep(String source, ui.Image image, ui.Size natural) {
    if (_disposed) {
      image.dispose();
      return;
    }
    final known = _sizes.containsKey(source);
    _decoded[source] = image;
    _decodedBytes += image.width * image.height * 4;
    _shownAt[source] = _clock.elapsedMilliseconds;
    _sizes[source] = natural;
    _trim();
    switch (known) {
      case true:
        onRedecoded?.call();
      case false:
        _arrived(source);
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
    _waiting.clear();
    _layoutUrls.clear();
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
  return percentDecodeBytes(payload);
}
