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
    if (_passing) {
      _putInTurn(key, paragraph, pinned);
      return;
    }
    _replace(_clockVictim(), key, paragraph, pinned);
  }

  /// The slot the clock gives up next: one not read since the hand last
  /// passed it and not pinned.
  int _clockVictim() {
    // Pinned ones are passed by; the bound only guards a pool pinned full.
    var steps = 0;
    while ((_used[_hand] != 0 || _pinned[_hand] != 0) && steps < capacity * 2) {
      _used[_hand] = 0;
      _hand = (_hand + 1) % capacity;
      steps++;
    }
    final victim = _hand;
    _hand = (_hand + 1) % capacity;
    return victim;
  }

  /// Disposes the paragraph in [slot] and keeps [paragraph] there instead.
  void _replace(int slot, int key, ui.Paragraph paragraph, bool pinned) {
    _slotOf.remove(_keys[slot]);
    _slots[slot]?.dispose();
    evictions++;
    _store(slot, key, paragraph, pinned);
  }

  /// How many slots the paragraphs put during a [pass] take turns in: a
  /// paragraph is still in use while the next ones of the pass are made.
  static const int passSlots = 4;

  var _passing = false;

  /// The slots paragraphs put during the pass took, with the key each was
  /// put under.
  final List<int> _passSlots = [];
  final List<int> _passKeys = [];
  var _passTurn = 0;

  /// Runs [body], a pass over the paragraphs that reaches each once, such
  /// as recording a whole page: paragraphs it puts into a full pool take
  /// turns in [passSlots] slots instead of each evicting one, so a pass
  /// over more paragraphs than the pool holds keeps finding those already
  /// there rather than evicting each before it reaches it.
  T pass<T>(T Function() body) {
    if (_passing) return body();
    _passing = true;
    try {
      return body();
    } finally {
      _passing = false;
      _endPass();
    }
  }

  void _endPass() {
    _passSlots.clear();
    _passKeys.clear();
    _passTurn = 0;
  }

  void _putInTurn(int key, ui.Paragraph paragraph, bool pinned) {
    final turn = _passTurn;
    _passTurn = (_passTurn + 1) % passSlots;
    if (turn >= _passSlots.length) {
      final slot = _clockVictim();
      _passSlots.add(slot);
      _passKeys.add(key);
      _replace(slot, key, paragraph, pinned);
      return;
    }
    // A slot whose paragraph was let go of or pinned since its turn may
    // hold another's now, so the clock gives one instead.
    final slot = _passSlots[turn];
    final stillOurs =
        _slotOf[_passKeys[turn]] == slot && _pinned[slot] == 0 && !pinned;
    final taken = switch (stillOurs) {
      true => slot,
      false => _clockVictim(),
    };
    _passSlots[turn] = taken;
    _passKeys[turn] = key;
    _replace(taken, key, paragraph, pinned);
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
    _endPass();
  }
}
