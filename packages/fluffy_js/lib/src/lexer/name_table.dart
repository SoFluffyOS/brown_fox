import 'dart:typed_data';

/// Reserved words. The table hands out the very string objects listed here,
/// so the parser can compare a keyword token with `identical`.
const List<String> reservedWords = [
  'break',
  'case',
  'catch',
  'class',
  'const',
  'continue',
  'debugger',
  'default',
  'delete',
  'do',
  'else',
  'export',
  'extends',
  'finally',
  'for',
  'function',
  'if',
  'import',
  'in',
  'instanceof',
  'new',
  'return',
  'super',
  'switch',
  'this',
  'throw',
  'try',
  'typeof',
  'var',
  'void',
  'while',
  'with',
  'null',
  'true',
  'false',
];

/// An open-addressing set of identifier and short string texts, keyed by the
/// hash of a span of source, so a repeated name costs a hash and a compare
/// but no allocation, and every holder of the name shares one string.
final class NameTable {
  NameTable() {
    for (final word in reservedWords) {
      _slotOf(word, _hashOf(word), reserved: true);
    }
  }

  var _names = List<String?>.filled(2048, null);
  var _hashes = Int32List(2048);
  var _reserved = Uint8List(2048);
  var _stamps = Int32List(2048);
  var _mask = 2047;
  var _shift = 64 - 11;
  var _count = 0;

  /// Index of the name spelled by `source[start, end)`, adding it when new.
  /// [hash] is the multiplicative hash the scanner computed on the way.
  int find(String source, int start, int end, int hash) {
    final length = end - start;
    var slot = _slotFor(hash);
    while (true) {
      final name = _names[slot];
      if (name == null) break;
      if (_hashes[slot] == hash &&
          name.length == length &&
          _matches(name, source, start, length)) {
        return slot;
      }
      slot = (slot + 1) & _mask;
    }
    return _insert(slot, source.substring(start, end), hash, reserved: false);
  }

  /// Index of [text], adding it when new.
  int intern(String text) => _slotOf(text, _hashOf(text), reserved: false);

  /// The name stored at [slot].
  String nameAt(int slot) => _names[slot] ?? '';

  /// Whether [slot] holds a reserved word.
  bool isReserved(int slot) => _reserved[slot] != 0;

  var _lastStamp = 0;

  /// A stamp no earlier [firstSight] call used, to start a fresh pass.
  int newStamp() => ++_lastStamp;

  /// Marks [slot] as seen under [stamp] and reports whether it was new.
  bool firstSight(int slot, int stamp) {
    if (_stamps[slot] == stamp) return false;
    _stamps[slot] = stamp;
    return true;
  }

  static int _hashOf(String text) {
    var hash = 0;
    for (var index = 0; index < text.length; index++) {
      hash = (hash * 31 + text.codeUnitAt(index)) & 0x3fffffff;
    }
    return hash;
  }

  static bool _matches(String name, String source, int start, int length) {
    for (var index = 0; index < length; index++) {
      if (name.codeUnitAt(index) != source.codeUnitAt(start + index)) {
        return false;
      }
    }
    return true;
  }

  /// Spreads the hash over the table: short minified names hash to nearby
  /// values, which would otherwise pile up in one run of slots.
  int _slotFor(int hash) => (hash * 0x9E3779B97F4A7C15) >>> _shift;

  int _slotOf(String text, int hash, {required bool reserved}) {
    var slot = _slotFor(hash);
    while (true) {
      final name = _names[slot];
      if (name == null) return _insert(slot, text, hash, reserved: reserved);
      if (_hashes[slot] == hash && name == text) return slot;
      slot = (slot + 1) & _mask;
    }
  }

  int _insert(int slot, String text, int hash, {required bool reserved}) {
    _names[slot] = text;
    _hashes[slot] = hash;
    _reserved[slot] = switch (reserved) {
      true => 1,
      false => 0,
    };
    _count++;
    if (_count * 2 <= _mask) return slot;
    _grow();
    return _slotOf(text, hash, reserved: false);
  }

  void _grow() {
    final oldNames = _names;
    final oldHashes = _hashes;
    final oldReserved = _reserved;
    final capacity = oldNames.length * 2;
    _names = List<String?>.filled(capacity, null);
    _hashes = Int32List(capacity);
    _reserved = Uint8List(capacity);
    _stamps = Int32List(capacity);
    _mask = capacity - 1;
    _shift -= 1;
    for (var old = 0; old < oldNames.length; old++) {
      final name = oldNames[old];
      if (name == null) continue;
      var slot = _slotFor(oldHashes[old]);
      while (_names[slot] != null) {
        slot = (slot + 1) & _mask;
      }
      _names[slot] = name;
      _hashes[slot] = oldHashes[old];
      _reserved[slot] = oldReserved[old];
    }
  }
}
