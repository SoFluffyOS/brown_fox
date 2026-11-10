import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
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

  /// A picture that failed to load, or one with alt text and no source,
  /// which Chrome shows as that text as it shows a broken one.
  @override
  bool isBroken(int node) {
    final source = _sourceOf(node);
    if (source != null && source.trim().isNotEmpty) {
      return _failed.contains(source);
    }
    final current = document;
    if (current == null) return false;
    final arena = current.arena;
    final alt = arena.attribute(node, arena.atoms.intern('alt')) ?? '';
    if (alt.trim().isEmpty) return false;
    // A picture whose sources' media all fail shows no image either.
    return source == null || ReplacedSizes.namesNoImage(arena, node);
  }

  /// Where a script's `<canvas>` drawings come from; set by the session.
  CanvasLayer? Function(int node)? canvasLayerOf;
  var _disposed = false;

  /// The address of the image the `<img>` [node] shows, from its `src`,
  /// its `srcset` or a `<source>` of the `<picture>` around it, as Chrome
  /// picks it for the view.
  String? _sourceOf(int node) => _pickOf(node)?.url;

  /// The image [node] shows and the density it is drawn at, picked once
  /// for the attributes and view it was last picked in.
  ({String url, double density})? _pickOf(int node) {
    final current = document;
    if (current == null) return null;
    final arena = current.arena;
    final environment = current.styles.environment;
    final scale = current.layout.deviceScale;
    final key = (arena.attributeVersion, environment.width, scale);
    if (_picks[node] case (final known, final pick) when known == key) {
      return pick;
    }
    final pick = PictureSource.imageOf(
      arena,
      node,
      environment,
      deviceScale: scale,
    );
    _picks[node] = (key, pick);
    return pick;
  }

  final Map<int, ((int, double, double), ({String url, double density})?)>
  _picks = {};

  /// The size the image of [node] is laid out at: its own pixels over the
  /// density its `srcset` gives it.
  @override
  ui.Size? imageSize(int node) {
    final size = _pixelSize(node);
    final density = _pickOf(node)?.density ?? 1;
    if (size == null || density == 1 || density <= 0) return size;
    return ui.Size(size.width / density, size.height / density);
  }

  ui.Size? _pixelSize(int node) {
    final source = _sourceOf(node);
    if (source == null) return null;
    if (_isSvg(source)) {
      // A lazy SVG far from the view waits for it as any picture does.
      if (!_vectors.containsKey(source) && _waitsForView(node)) return null;
      final vector = svgImage(node);
      if (vector == null) return null;
      return ui.Size(vector.width, vector.height);
    }
    // A picture loading or loaded is only read: layout of a page of 2,000
    // pictures went through the load of each one every pass.
    if (_sizes[source] case final known?) return known;
    if (_waitsForView(node)) return null;
    // Asking starts a load the parser did not, and remembers the box so it
    // alone is laid out again when the picture arrives.
    image(node);
    return _sizes[source];
  }

  /// The attribute version of the arena, plus one, when layout last reached
  /// each picture element, by node: a picture reached again with nothing
  /// changed is not looked up again.
  Int32List _reachedAt = Int32List(0);

  @override
  void reached(int node) {
    final current = document;
    if (current == null) return;
    final version = current.arena.attributeVersion + 1;
    if (node < _reachedAt.length && _reachedAt[node] == version) return;
    if (node >= _reachedAt.length) {
      final grown = Int32List(math.max(node + 1, _reachedAt.length * 2));
      grown.setAll(0, _reachedAt);
      _reachedAt = grown;
    }
    _reachedAt[node] = version;
    final source = _sourceOf(node);
    if (source == null) return;
    if (_waitsForView(node)) return;
    // Starts a picture the parser left, as one loaded lazily, near the view.
    switch (_isSvg(source)) {
      case true:
        svgImage(node);
      case false:
        image(node);
    }
  }

  /// The lazy pictures of [_lazyOf] layout reached far from the view, and
  /// those let load since; a picture's node names it in that document alone.
  final Set<int> _lazyWaiting = {};
  final Set<int> _lazyLet = {};
  FluffyDocument? _lazyOf;

  /// Whether the picture [node] has `loading="lazy"` and has not neared the
  /// view yet, nor shares its address with a picture loading: Chrome loads
  /// such a picture only once it stands within
  /// [FluffyDocument.lazyPictureMargin] of the view, and leaves it the box
  /// its attributes give meanwhile.
  bool _waitsForView(int node) {
    final current = document;
    if (current == null) return false;
    if (!identical(current, _lazyOf)) {
      _lazyOf = current;
      _lazyWaiting.clear();
      _lazyLet.clear();
    }
    if (_lazyLet.contains(node)) return false;
    final arena = current.arena;
    final loading = arena.attribute(node, arena.atoms.intern('loading'));
    if (loading?.trim().toLowerCase() != 'lazy') return false;
    // A picture whose address another is loading already loads with it, as
    // Chrome finds it in its memory cache.
    final source = _sourceOf(node);
    final started = source != null && _loads.containsKey(source);
    if (started) {
      _lazyLet.add(node);
      return false;
    }
    _lazyWaiting.add(node);
    return true;
  }

  @override
  Iterable<int> get waitingForView => switch (identical(document, _lazyOf)) {
    true => _lazyWaiting,
    false => const [],
  };

  @override
  void nearView(int node) {
    if (!_lazyWaiting.remove(node)) return;
    _lazyLet.add(node);
    final source = _sourceOf(node);
    if (source == null) return;
    switch (_isSvg(source)) {
      case true:
        svgImage(node);
      case false:
        image(node);
    }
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
    if (_startsWithIgnoringCase(source, 'data:image/svg')) return true;
    var end = source.length;
    final query = source.indexOf('?');
    if (query >= 0) end = query;
    final fragment = source.indexOf('#');
    if (fragment >= 0 && fragment < end) end = fragment;
    if (end < 4) return false;
    return _startsWithIgnoringCase(source.substring(end - 4, end), '.svg');
  }

  /// Whether [text] starts with the lower-case ASCII [prefix], whatever the
  /// case of its letters.
  static bool _startsWithIgnoringCase(String text, String prefix) {
    if (text.length < prefix.length) return false;
    for (var index = 0; index < prefix.length; index++) {
      final unit = text.codeUnitAt(index);
      final lower = switch (unit >= 0x41 && unit <= 0x5A) {
        true => unit + 0x20,
        false => unit,
      };
      if (lower != prefix.codeUnitAt(index)) return false;
    }
    return true;
  }

  /// Whether [node] is also a picture of an SVG whose root gives a viewBox
  /// but no width or height: with no natural size, only the viewBox's
  /// ratio, it takes the width there is and asks for none, as Chrome sizes
  /// it.
  @override
  bool fillsContainer(DocumentArena arena, int node) {
    if (arena.tagAtom[node] == Atoms.img) {
      final source = _sourceOf(node);
      if (source != null && _isSvg(source)) {
        final vector = _vectors[source];
        if (vector != null && vector.hasViewBox && !vector.sizesItself) {
          return true;
        }
      }
    }
    return super.fillsContainer(arena, node);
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

  /// Inline `<svg>` elements that show a picture that was not there yet,
  /// by source: its arrival only paints them again.
  final Map<String, Set<int>> _paintWaiting = {};

  @override
  SvgEmbedded? svgEmbed(int svg, String url) {
    final ready = super.svgEmbed(svg, url);
    if (ready != null || _failed.contains(url) || _disposed) return ready;
    if (svg != DocumentArena.noNode) {
      _paintWaiting.putIfAbsent(url, () => {}).add(svg);
    }
    return null;
  }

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
    final painted = _paintWaiting.remove(source);
    final usedByLayout = _layoutUrls.remove(source);
    final shown = document;
    if (shown == null || usedByLayout) {
      onLoaded();
      return;
    }
    if (painted != null) {
      final arena = shown.arena;
      for (final node in painted) {
        if (node >= arena.length || !arena.isElement(node)) continue;
        arena.markDirty(node, DirtyFlags.paint);
      }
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
  /// by its `width` and `height` attributes where its style leaves them,
  /// and it is no flex or grid item, whose least size follows what it
  /// shows.
  static bool _keepsSize(FluffyDocument document, int node) {
    final arena = document.arena;
    if (arena.tagAtom[node] != Atoms.img) return false;
    final parent = arena.flatParent(node);
    if (parent != DocumentArena.noNode && arena.isElement(parent)) {
      final display = document.layout.style(parent).display;
      if (display == Kw.flex ||
          display == Kw.inlineFlex ||
          display == Kw.grid ||
          display == Kw.inlineGrid) {
        return false;
      }
    }
    final style = document.layout.style(node);
    final sized = document.layout.sizedBy(node);
    bool set(int prop, int attribute) {
      if (style.kindOf(prop) == ValueKind.length) {
        return style.percentOf(prop) == 0;
      }
      if (!style.isAuto(prop)) return false;
      if (BrokenAlt.setsAside(style, attribute)) return false;
      final value = arena.attribute(sized, attribute)?.trim() ?? '';
      return double.tryParse(value) != null;
    }

    return set(Prop.width, Atoms.width) && set(Prop.height, Atoms.height);
  }

  /// Starts loading [source] now, before layout asks for it, so the file
  /// downloads while the stylesheets do and layout only reads its size, as
  /// a browser's preload scanner starts the pictures of the markup. A file
  /// on disk is read after the current work, not inside the parse.
  void preload(String source) {
    if (source.isEmpty) return;
    // A picture another page decoded is taken when its box asks for it: a
    // page of thousands then copies only those it lays out.
    final url = _urlOf(source);
    if (url != null && !_isSvg(source) && _shared.contains(url)) return;
    final readsFile = url == null && !source.startsWith('data:');
    if (!readsFile || _isSvg(source)) {
      unawaited(_ensureLoaded(source));
      return;
    }
    if (_decoded.containsKey(source)) return;
    _loads.putIfAbsent(source, () => Future(() => _loadOrFail(source)));
  }

  /// The picture of the `<img>` [node] as script reads it: its size once
  /// loaded, and whether it is done, loaded or failed.
  ({int width, int height, bool complete}) stateOf(int node) {
    final source = _sourceOf(node)?.trim() ?? '';
    if (source.isEmpty) return (width: 0, height: 0, complete: true);
    if (_failed.contains(source)) return (width: 0, height: 0, complete: true);
    if (_isSvg(source)) {
      return switch (_vectors[source]) {
        final vector? => (
          width: vector.width.round(),
          height: vector.height.round(),
          complete: true,
        ),
        null => (width: 0, height: 0, complete: false),
      };
    }
    return switch (_sizes[source]) {
      final size? => (
        width: size.width.round(),
        height: size.height.round(),
        complete: true,
      ),
      null => (width: 0, height: 0, complete: false),
    };
  }

  /// Completes when every picture the `img` elements of the document name
  /// has loaded or failed, as the window's `load` waits for them; a picture
  /// loaded lazily waits for nothing, as one out of view in a browser.
  /// Null when the document names no picture to wait for.
  Future<void>? whenPicturesSettled() {
    final current = document;
    if (current == null) return null;
    final arena = current.arena;
    final loading = arena.atoms.lookup('loading');
    final waits = <Future<bool>>[];
    final svgImage = arena.atoms.lookup('image');
    for (var node = 0; node < arena.length; node++) {
      final tag = arena.tagAtom[node];
      if (tag == svgImage && svgImage >= 0 && arena.isConnected(node)) {
        final href = svgImageHref(arena, node)?.trim() ?? '';
        if (href.isNotEmpty && !href.startsWith('#')) {
          waits.add(_ensureLoaded(href));
        }
        continue;
      }
      if (tag != Atoms.img || !arena.isConnected(node)) {
        continue;
      }
      final lazy =
          loading >= 0 &&
          arena.attribute(node, loading)?.trim().toLowerCase() == 'lazy';
      if (lazy) continue;
      final source = _sourceOf(node)?.trim() ?? '';
      if (source.isEmpty) continue;
      waits.add(_ensureLoaded(source));
    }
    if (waits.isEmpty) return null;
    return Future.wait(waits);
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
        fonts: _fonts.svg,
      );
      if (vector == null || _disposed) return false;
      // Only a picture that embeds bitmaps waits for them: the others are
      // ready in the same turn, as before.
      if (vector.hasImages) {
        await vector.loadImages();
        if (_disposed) return false;
      }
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
    _paintWaiting.clear();
    _layoutUrls.clear();
  }
}

/// The picture an SVG `<image>` [node] names: its `href`, or the older
/// `xlink:href`.
String? svgImageHref(DocumentArena arena, int node) {
  if (arena.attribute(node, Atoms.hrefAttr) case final value?) return value;
  final xlink = arena.atoms.lookup('xlink:href');
  if (xlink < 0) return null;
  return arena.attribute(node, xlink);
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
