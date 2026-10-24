import 'dart:collection';
import 'dart:ui' as ui;

/// Recorded drawing of paragraphs, so a screenful of text that no longer
/// fits the paragraph pool is replayed instead of shaped again on every
/// frame. A picture keeps glyphs, not the shaping state, so it is far
/// smaller than the paragraph it came from. Least recently used goes first.
final class TextPictureCache {
  TextPictureCache({this.capacity = 1024});

  final int capacity;
  final LinkedHashMap<int, ui.Picture> _pictures = LinkedHashMap();

  /// Pictures currently held.
  int get length => _pictures.length;

  ui.Picture? operator [](int key) {
    final picture = _pictures.remove(key);
    if (picture == null) return null;
    _pictures[key] = picture;
    return picture;
  }

  /// Keeps [picture] under [key], disposing what it replaces or evicts.
  void put(int key, ui.Picture picture) {
    _pictures.remove(key)?.dispose();
    _pictures[key] = picture;
    if (_pictures.length <= capacity) return;
    final oldest = _pictures.keys.first;
    _pictures.remove(oldest)?.dispose();
  }

  void remove(int key) {
    _pictures.remove(key)?.dispose();
  }

  void clear() {
    for (final picture in _pictures.values) {
      picture.dispose();
    }
    _pictures.clear();
  }
}
