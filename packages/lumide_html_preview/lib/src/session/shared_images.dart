import 'dart:collection';
import 'dart:ui' as ui;

/// A decoded picture with the size its file says it has, which can be larger
/// than the pixels kept.
typedef SharedImage = ({ui.Image image, ui.Size natural});

/// Decoded pictures of web addresses, shared by every page and tab of the
/// process under one budget, so the logo that sits on every page of a site is
/// decoded once and a second tab on the same site holds no second copy.
///
/// Each user gets its own handle on the pixels, so a page that goes away
/// releases only its own, and the least recently used pictures are dropped
/// first when the budget is spent.
final class SharedImages {
  SharedImages({this.maxBytes = 48 * 1024 * 1024});

  /// The cache the pages of this process use.
  static final SharedImages instance = SharedImages();

  /// Pixels kept at most, counting four bytes a pixel.
  int maxBytes;

  final LinkedHashMap<String, SharedImage> _entries = LinkedHashMap();
  var _bytes = 0;

  /// Pixels held now.
  int get bytes => _bytes;

  int get length => _entries.length;

  /// Whether the picture at [url] is kept.
  bool contains(String url) => _entries.containsKey(url);

  /// A new handle on the picture at [url], or `null` when it is not kept.
  SharedImage? take(String url) {
    final entry = _entries.remove(url);
    if (entry == null) return null;
    _entries[url] = entry;
    return (image: entry.image.clone(), natural: entry.natural);
  }

  /// Keeps a handle on [image] for [url].
  void put(String url, ui.Image image, ui.Size natural) {
    final size = image.width * image.height * 4;
    if (size > maxBytes ~/ 2 || _entries.containsKey(url)) return;
    _entries[url] = (image: image.clone(), natural: natural);
    _bytes += size;
    _trim();
  }

  void _trim() {
    while (_bytes > maxBytes && _entries.isNotEmpty) {
      final oldest = _entries.keys.first;
      final entry = _entries.remove(oldest);
      if (entry == null) return;
      _bytes -= entry.image.width * entry.image.height * 4;
      entry.image.dispose();
    }
  }

  /// Releases every picture.
  void clear() {
    for (final entry in _entries.values) {
      entry.image.dispose();
    }
    _entries.clear();
    _bytes = 0;
  }
}
