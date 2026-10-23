import 'dart:ui' as ui;

/// A fixed-size ring of live `ui.Paragraph`s. Native glyph and shaping caches
/// behind a paragraph are the main source of hidden memory growth, so only
/// this many exist at once and an evicted paragraph is disposed immediately.
/// Layout results are kept as plain numbers; a paragraph that is needed again
/// is rebuilt.
final class ParagraphPool {
  ParagraphPool({this.capacity = 256});

  final int capacity;
  final Map<int, ui.Paragraph> _live = {};
  final List<int> _ring = [];
  var _hand = 0;

  /// Paragraphs currently alive.
  int get length => _live.length;

  /// Total paragraphs disposed by eviction, for tests and profiling.
  int evictions = 0;

  ui.Paragraph? operator [](int key) => _live[key];

  /// Keeps [paragraph] under [key], disposing what it replaces or evicts.
  void put(int key, ui.Paragraph paragraph) {
    final existing = _live[key];
    if (existing != null) {
      existing.dispose();
      _live[key] = paragraph;
      return;
    }
    if (_ring.length < capacity) {
      _ring.add(key);
      _live[key] = paragraph;
      return;
    }
    final victimKey = _ring[_hand];
    _live.remove(victimKey)?.dispose();
    evictions++;
    _ring[_hand] = key;
    _hand = (_hand + 1) % capacity;
    _live[key] = paragraph;
  }

  /// Disposes and forgets the paragraph under [key].
  void remove(int key) {
    final paragraph = _live.remove(key);
    if (paragraph == null) return;
    paragraph.dispose();
    final index = _ring.indexOf(key);
    if (index < 0) return;
    _ring.removeAt(index);
    if (index < _hand) _hand--;
    if (_hand >= _ring.length) _hand = 0;
  }

  void clear() {
    for (final paragraph in _live.values) {
      paragraph.dispose();
    }
    _live.clear();
    _ring.clear();
    _hand = 0;
  }
}
