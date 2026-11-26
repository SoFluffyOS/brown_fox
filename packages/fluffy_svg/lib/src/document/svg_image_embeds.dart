import 'dart:collection';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_svg/src/document/svg_image.dart';
import 'package:fluffy_svg/src/parser/parser.dart';
import 'package:fluffy_svg/src/render/render.dart';
import 'package:fluffy_svg/src/text/text.dart';

/// Fetches the bytes of a resource a document names by [href], resolved
/// against the document's own location; `null` when it cannot be had.
typedef SvgFetcher = Future<Uint8List?> Function(String href);

/// The pictures the `<image>` and `<feImage>` elements of a document show.
///
/// `data:` URLs are always read. Other URLs are fetched only through the
/// [SvgFetcher] given to [load], as Chrome fetches them only for an SVG
/// inline in a page: an SVG shown as an image (an `<img>`, a CSS
/// background, or one SVG inside another's `<image>`) reads `data:` URLs
/// alone. SVG pictures embedded as `data:` URLs are parsed when first
/// drawn; bitmaps, and pictures that are fetched, are made by [load].
final class SvgImageEmbeds implements SvgEmbeds {
  SvgImageEmbeds(this.fonts, {this.depth = 0});

  final SvgFonts fonts;

  /// How deep this document is nested in others; past [maxDepth] nested
  /// pictures are not drawn, so pictures that embed one another stop.
  final int depth;

  /// The deepest a picture is nested in others and still drawn.
  static const int maxDepth = 4;

  final Map<String, SvgEmbedded?> _found = {};

  /// The SVG pictures of `data:` URLs read for any document, by URL, fonts
  /// and depth: badges embed the same logo again and again, and decoding
  /// and parsing it is most of what such a badge costs. Least recently used
  /// first out.
  static final LinkedHashMap<(String, SvgFonts, int), SvgEmbedded> _shared =
      LinkedHashMap();
  static const int _maxShared = 32;

  /// Forgets the pictures of `data:` URLs kept for every document.
  static void clearShared() => _shared.clear();

  /// SVG pictures of `data:` URLs parsed since the process started; for
  /// tests.
  static int vectorsParsed = 0;

  @override
  SvgEmbedded? lookup(String href) {
    final key = href.trim();
    if (_found.containsKey(key)) return _found[key];
    final sharedKey = (key, fonts, depth);
    if (_shared.remove(sharedKey) case final known?) {
      _shared[sharedKey] = known;
      return _found[key] = known;
    }
    final data = parseDataUri(key);
    if (data == null) return null;
    if (!_namesSvg(data.mimeType)) return null;
    // Chrome does not unpack a gzipped SVG in a data: URL: it shows its
    // broken-image icon.
    final picture = switch (isGzip(data.bytes)) {
      true => const SvgBrokenEmbedded(),
      false => _vector(data.bytes),
    };
    if (picture != null) _keep(sharedKey, picture);
    return _found[key] = picture;
  }

  /// Keeps [picture] for every document, unless it is a bitmap, which may
  /// be large and is decoded off the root isolate's thread.
  static void _keep((String, SvgFonts, int) key, SvgEmbedded picture) {
    if (picture is SvgRasterEmbedded) return;
    _shared[key] = picture;
    if (_shared.length > _maxShared) _shared.remove(_shared.keys.first);
  }

  SvgEmbedded? _vector(Uint8List bytes) {
    if (depth >= maxDepth) return null;
    vectorsParsed++;
    final nested = parseSvgImage(
      decodeSvgBytes(bytes),
      fonts: fonts,
      depth: depth + 1,
    );
    return switch (nested) {
      null => null,
      final image => SvgVectorEmbedded(
        image.width,
        image.height,
        image.paint,
        hasViewBox: image.hasViewBox,
        loadImages: image.loadImages,
      ),
    };
  }

  /// Makes the pictures of [hrefs]: decodes bitmaps, parses SVG pictures
  /// and the bitmaps they embed, and fetches URLs that are not `data:`
  /// through [fetch] when it is given. True when any picture was made, so
  /// pictures drawn before should be drawn again.
  Future<bool> load(Iterable<String> hrefs, {SvgFetcher? fetch}) async {
    var made = false;
    for (final href in hrefs) {
      final key = href.trim();
      if (key.isEmpty || key.startsWith('#')) continue;
      final known = _found[key];
      if (known is SvgVectorEmbedded) {
        if (await known.loadImages?.call() ?? false) made = true;
        continue;
      }
      if (_found.containsKey(key)) continue;
      if (_shared.remove((key, fonts, depth)) case final shared?) {
        _shared[(key, fonts, depth)] = shared;
        if (shared is SvgVectorEmbedded) await shared.loadImages?.call();
        _found[key] = shared;
        made = true;
        continue;
      }
      final data = parseDataUri(key);
      final (mimeType, bytes) = switch (data) {
        final found? => (found.mimeType, found.bytes),
        null => ('', await _fetched(key, fetch)),
      };
      // What is asked for and cannot be had shows Chrome's broken-image
      // icon; what is not asked for, a URL an image never fetches, nothing.
      if (bytes == null) {
        if (fetch != null || data != null || _isWebUrl(key)) {
          _found[key] = const SvgBrokenEmbedded();
          made = true;
        }
        continue;
      }
      // A data: URL is an SVG picture when its media type says so, as
      // Chrome takes it; a fetched file's bytes are sniffed.
      final isSvg = switch (data) {
        null => looksLikeSvg(mimeType, bytes),
        _ => _namesSvg(mimeType),
      };
      final picture = switch (isSvg) {
        // Chrome does not unpack a gzipped SVG in a data: URL.
        true when data != null && isGzip(bytes) => const SvgBrokenEmbedded(),
        true => _vector(bytes),
        false => await _bitmap(bytes) ?? const SvgBrokenEmbedded(),
      };
      if (picture is SvgVectorEmbedded) await picture.loadImages?.call();
      _found[key] = picture;
      if (data != null && picture != null) _keep((key, fonts, depth), picture);
      if (picture != null) made = true;
    }
    return made;
  }

  static bool _namesSvg(String mimeType) =>
      mimeType.toLowerCase().contains('svg');

  /// Whether [href] is an absolute web URL, which a picture shown as an
  /// image cannot fetch: Chrome shows its broken-image icon for it, and
  /// nothing for a relative one.
  static bool _isWebUrl(String href) {
    final lower = href.toLowerCase();
    return lower.startsWith('http://') || lower.startsWith('https://');
  }

  /// Whether every picture of [hrefs] is a bitmap [load] made: drawing
  /// them then reads nothing of the resolution, and nothing more arrives.
  /// Names of elements (`#id`) show no picture and count as made.
  bool allBitmaps(Iterable<String> hrefs) {
    for (final href in hrefs) {
      final key = href.trim();
      if (key.isEmpty || key.startsWith('#')) continue;
      if (_found[key] is! SvgRasterEmbedded) return false;
    }
    return true;
  }

  static Future<Uint8List?> _fetched(String href, SvgFetcher? fetch) async {
    if (fetch == null) return null;
    try {
      return await fetch(href);
    } on Object {
      return null;
    }
  }

  static Future<SvgEmbedded?> _bitmap(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      return SvgRasterEmbedded(frame.image);
    } on Object {
      return null;
    }
  }
}
