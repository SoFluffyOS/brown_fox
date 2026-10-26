import 'dart:collection';
import 'dart:ui' as ui;

/// Recorded drawing of paragraphs, so a screenful of text that no longer
/// fits the paragraph pool is replayed instead of shaped again on every
/// frame. A picture keeps glyphs, not the shaping state, so it is far
/// smaller than the paragraph it came from. Least recently used goes first.
final class TextPictureCache {
  TextPictureCache({this.capacity = 1024, this.maxBytes = 24 * 1024 * 1024});

  final int capacity;

  /// Most memory the recorded pictures may take together.
  final int maxBytes;
  var _bytes = 0;
  final LinkedHashMap<int, ui.Picture> _pictures = LinkedHashMap();

  /// Where within a pixel each picture was recorded to start, for drawing
  /// that depends on it.
  final Map<int, double> _within = {};

  /// Pictures currently held.
  int get length => _pictures.length;

  /// Bytes the held pictures report.
  int get bytes => _bytes;

  ui.Picture? operator [](int key) {
    final picture = _pictures.remove(key);
    if (picture == null) return null;
    _pictures[key] = picture;
    return picture;
  }

  /// The picture under [key] when it was recorded for [within].
  ui.Picture? at(int key, double within) {
    if (_within[key] != within) return null;
    return this[key];
  }

  /// Keeps [picture] under [key], disposing what it replaces or evicts;
  /// [within] is where within a pixel it was recorded to start.
  void put(int key, ui.Picture picture, {double within = 0}) {
    remove(key);
    _pictures[key] = picture;
    _within[key] = within;
    _bytes += picture.approximateBytesUsed;
    while (_pictures.length > 1 &&
        (_pictures.length > capacity || _bytes > maxBytes)) {
      remove(_pictures.keys.first);
    }
  }

  void remove(int key) {
    final picture = _pictures.remove(key);
    _within.remove(key);
    if (picture == null) return;
    _bytes -= picture.approximateBytesUsed;
    picture.dispose();
  }

  void clear() {
    for (final picture in _pictures.values) {
      picture.dispose();
    }
    _pictures.clear();
    _within.clear();
    _bytes = 0;
  }
}
