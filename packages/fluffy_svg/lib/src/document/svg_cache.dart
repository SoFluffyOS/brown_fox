import 'dart:collection';

import 'package:fluffy_svg/src/document/svg_image.dart';
import 'package:fluffy_svg/src/text/text.dart';

/// Parsed SVG pictures by their text, for every page of the process: a page
/// loaded again, or another page of the same site, shows its icons without
/// parsing and styling each again. A picture is drawn from its own tree and
/// never changes, so pages share it. Bounded by the characters of the text
/// kept and by count; the least recently used go first.
final class SvgCache {
  SvgCache({this.maxChars = 1024 * 1024, this.maxEntries = 256});

  /// The cache the pages of this process share.
  static final SvgCache shared = SvgCache();

  final int maxChars;
  final int maxEntries;

  final LinkedHashMap<String, ({SvgFonts fonts, SvgImage image})> _entries =
      LinkedHashMap();
  var _chars = 0;

  /// Pictures served from the cache and pictures parsed, for tests.
  int hits = 0;
  int misses = 0;

  int get length => _entries.length;

  /// The picture [source] describes, parsed with [fonts] once, or `null`
  /// when it holds no `<svg>` element.
  SvgImage? parse(String source, [SvgFonts fonts = SvgFonts.platform]) {
    final kept = _entries.remove(source);
    if (kept != null && identical(kept.fonts, fonts)) {
      _entries[source] = kept;
      hits++;
      return kept.image;
    }
    if (kept != null) _chars -= source.length;
    misses++;
    final image = SvgImage.parse(source, fonts);
    if (image == null || source.length > maxChars ~/ 4) return image;
    _entries[source] = (fonts: fonts, image: image);
    _chars += source.length;
    while (_chars > maxChars || _entries.length > maxEntries) {
      final oldest = _entries.keys.first;
      _entries.remove(oldest);
      _chars -= oldest.length;
    }
    return image;
  }

  void clear() {
    _entries.clear();
    _chars = 0;
  }
}
