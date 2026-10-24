import 'dart:typed_data';

/// The text of a JSON document as it is written: UTF-16 code units in one
/// growable buffer, which takes the many short pieces of JSON for less than
/// a [StringBuffer] does.
final class JsonText {
  Uint16List _units = Uint16List(64);
  var _length = 0;

  void write(String text) {
    final count = text.length;
    final end = _length + count;
    if (end > _units.length) _grow(end);
    final units = _units;
    final start = _length;
    for (var index = 0; index < count; index++) {
      units[start + index] = text.codeUnitAt(index);
    }
    _length = end;
  }

  void writeCharCode(int unit) {
    if (_length == _units.length) _grow(_length + 1);
    _units[_length++] = unit;
  }

  void _grow(int needed) {
    var size = _units.length * 2;
    while (size < needed) {
      size *= 2;
    }
    _units = Uint16List(size)..setRange(0, _length, _units);
  }

  @override
  String toString() => String.fromCharCodes(_units, 0, _length);
}
