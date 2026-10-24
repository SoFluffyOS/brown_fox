import 'dart:typed_data';
import 'dart:ui' as ui;

/// A bounded set of live `ui.Paragraph`s. Native glyph and shaping caches
/// behind a paragraph are the main source of hidden memory growth, so only
/// [capacity] exist at once and an evicted paragraph is disposed immediately.
/// Layout results are kept as plain numbers; a paragraph that is needed again
/// is rebuilt. Eviction follows the clock rule: a paragraph read since the
/// hand last passed it gets another round, so what is on screen stays.
final class ParagraphPool {
  ParagraphPool({this.capacity = 256}) : _used = Uint8List(capacity);

  final int capacity;
  final Uint8List _used;
  final Map<int, int> _slotOf = {};
  final List<int> _keys = [];
  final List<ui.Paragraph?> _slots = [];
  final List<int> _free = [];
  var _hand = 0;

  /// Paragraphs currently alive.
  int get length => _slotOf.length;

  /// Total paragraphs disposed by eviction, for tests and profiling.
  int evictions = 0;

  ui.Paragraph? operator [](int key) {
    final slot = _slotOf[key];
    if (slot == null) return null;
    _used[slot] = 1;
    return _slots[slot];
  }

  /// Keeps [paragraph] under [key], disposing what it replaces or evicts.
  void put(int key, ui.Paragraph paragraph) {
    final existing = _slotOf[key];
    if (existing != null) {
      _slots[existing]?.dispose();
      _slots[existing] = paragraph;
      _used[existing] = 1;
      return;
    }
    if (_free.isNotEmpty) {
      _store(_free.removeLast(), key, paragraph);
      return;
    }
    if (_slots.length < capacity) {
      _keys.add(key);
      _slots.add(null);
      _store(_slots.length - 1, key, paragraph);
      return;
    }
    while (_used[_hand] != 0) {
      _used[_hand] = 0;
      _hand = (_hand + 1) % capacity;
    }
    final victim = _hand;
    _slotOf.remove(_keys[victim]);
    _slots[victim]?.dispose();
    evictions++;
    _hand = (_hand + 1) % capacity;
    _store(victim, key, paragraph);
  }

  void _store(int slot, int key, ui.Paragraph paragraph) {
    _keys[slot] = key;
    _slots[slot] = paragraph;
    _used[slot] = 0;
    _slotOf[key] = slot;
  }

  /// Disposes and forgets the paragraph under [key].
  void remove(int key) {
    final slot = _slotOf.remove(key);
    if (slot == null) return;
    _slots[slot]?.dispose();
    _slots[slot] = null;
    _used[slot] = 0;
    _free.add(slot);
  }

  void clear() {
    for (final paragraph in _slots) {
      paragraph?.dispose();
    }
    _slotOf.clear();
    _keys.clear();
    _slots.clear();
    _free.clear();
    _used.fillRange(0, _used.length, 0);
    _hand = 0;
  }
}
