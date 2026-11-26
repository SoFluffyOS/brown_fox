import 'dart:collection';

import 'package:fluffy_svg/src/document/svg_image.dart';
import 'package:fluffy_svg/src/text/text.dart';

/// Parsed SVG pictures by their text, for every page of the process: a page
/// loaded again, or another page of the same site, shows its icons without
/// parsing and styling each again. A picture is drawn from its own tree and
/// never changes, so pages share it. Bounded by the characters of the text
/// kept and by count; the least recently used go first.
final class SvgCache {
  /// A cache holding at most [maxChars] characters of source in [maxEntries] documents.
  SvgCache({this.maxChars = 1024 * 1024, this.maxEntries = 256});

  /// The cache the pages of this process share.
  static final SvgCache shared = SvgCache();

  /// The most characters of source the cache keeps.
  final int maxChars;

  /// The most documents the cache keeps.
  final int maxEntries;

  final LinkedHashMap<
    (String, int?, Object?),
    ({SvgFonts fonts, SvgImage image})
  >
  _entries = LinkedHashMap();
  var _chars = 0;

  /// Pictures served from the cache and pictures parsed, for tests.
  int hits = 0;

  /// Pictures parsed because none was kept.
  int misses = 0;

  /// The number of documents held.
  int get length => _entries.length;

  /// The picture [source] describes, parsed with [fonts] and
  /// [currentColor] once (see [SvgImage.parse]), or `null` when it holds no
  /// `<svg>` element. [base] tells apart documents of the same text whose
  /// relative `<image>` references name different files, as those of a
  /// widget that loads external pictures, each against its own location.
  SvgImage? parse(
    String source, {
    SvgFonts fonts = SvgFonts.platform,
    int? currentColor,
    Object? base,
  }) {
    final key = (source, currentColor, base);
    final kept = _entries.remove(key);
    if (kept != null && identical(kept.fonts, fonts)) {
      _entries[key] = kept;
      hits++;
      return kept.image;
    }
    if (kept != null) _chars -= source.length;
    misses++;
    final image = SvgImage.parse(
      source,
      fonts: fonts,
      currentColor: currentColor,
    );
    if (image == null || source.length > maxChars ~/ 4) return image;
    _entries[key] = (fonts: fonts, image: image);
    _chars += source.length;
    while (_chars > maxChars || _entries.length > maxEntries) {
      final oldest = _entries.keys.first;
      _entries.remove(oldest);
      _chars -= oldest.$1.length;
    }
    return image;
  }

  /// Forgets every document.
  void clear() {
    _entries.clear();
    _chars = 0;
  }
}
