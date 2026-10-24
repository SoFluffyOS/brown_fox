import 'dart:typed_data';
import 'dart:ui' as ui;

/// A bounded set of live `ui.Paragraph`s. Native glyph and shaping caches
/// behind a paragraph are the main source of hidden memory growth, so only
/// [capacity] exist at once and an evicted paragraph is disposed immediately.
/// Layout results are kept as plain numbers; a paragraph that is needed again
/// is rebuilt. Eviction follows the clock rule: a paragraph read since the
/// hand last passed it gets another round, so what is on screen stays.
///
/// A paragraph can be pinned: eviction passes it by until it is taken or
/// removed. Callers keep pinned ones well under the capacity.
final class ParagraphPool {
  ParagraphPool({this.capacity = 256})
    : _used = Uint8List(capacity),
      _pinned = Uint8List(capacity);

  final int capacity;
  final Uint8List _used;
  final Uint8List _pinned;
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
  /// A [pinned] paragraph is not evicted to make room for others.
  void put(int key, ui.Paragraph paragraph, {bool pinned = false}) {
    final existing = _slotOf[key];
    if (existing != null) {
      _slots[existing]?.dispose();
      _slots[existing] = paragraph;
      _used[existing] = 1;
      _pinned[existing] = _flag(pinned);
      return;
    }
    if (_free.isNotEmpty) {
      _store(_free.removeLast(), key, paragraph, pinned);
      return;
    }
    if (_slots.length < capacity) {
      _keys.add(key);
      _slots.add(null);
      _store(_slots.length - 1, key, paragraph, pinned);
      return;
    }
    // Pinned ones are passed by; the bound only guards a pool pinned full.
    var steps = 0;
    while ((_used[_hand] != 0 || _pinned[_hand] != 0) && steps < capacity * 2) {
      _used[_hand] = 0;
      _hand = (_hand + 1) % capacity;
      steps++;
    }
    final victim = _hand;
    _slotOf.remove(_keys[victim]);
    _slots[victim]?.dispose();
    evictions++;
    _hand = (_hand + 1) % capacity;
    _store(victim, key, paragraph, pinned);
  }

  static int _flag(bool value) => switch (value) {
    true => 1,
    false => 0,
  };

  void _store(int slot, int key, ui.Paragraph paragraph, bool pinned) {
    _keys[slot] = key;
    _slots[slot] = paragraph;
    _used[slot] = 0;
    _pinned[slot] = _flag(pinned);
    _slotOf[key] = slot;
  }

  /// Hands over the paragraph under [key] without disposing it, or `null`.
  ui.Paragraph? take(int key) {
    final slot = _slotOf.remove(key);
    if (slot == null) return null;
    final paragraph = _slots[slot];
    _slots[slot] = null;
    _used[slot] = 0;
    _pinned[slot] = 0;
    _free.add(slot);
    return paragraph;
  }

  /// Disposes and forgets the paragraph under [key].
  void remove(int key) {
    final slot = _slotOf.remove(key);
    if (slot == null) return;
    _slots[slot]?.dispose();
    _slots[slot] = null;
    _used[slot] = 0;
    _pinned[slot] = 0;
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
    _pinned.fillRange(0, _pinned.length, 0);
    _hand = 0;
  }
}
