import 'dart:typed_data';

import 'package:fluffy_core/src/source/source.dart';

/// A [SourceText] that text is appended to as it arrives, for a page parsed
/// while it downloads. Spans made over the text so far stay valid as it
/// grows.
final class GrowableSourceText implements SourceText {
  GrowableSourceText([int capacity = 16 * 1024])
    : _units = Uint16List(capacity);

  Uint16List _units;
  var _length = 0;

  @override
  int get length => _length;

  @override
  int codeUnitAt(int index) => _units[index];

  @override
  String slice(int start, int end) => String.fromCharCodes(_units, start, end);

  /// Adds [text] at the end.
  void append(String text) {
    final needed = _length + text.length;
    if (needed > _units.length) {
      var capacity = _units.length * 2;
      while (capacity < needed) {
        capacity *= 2;
      }
      _units = Uint16List(capacity)..setRange(0, _length, _units);
    }
    for (var index = 0; index < text.length; index++) {
      _units[_length + index] = text.codeUnitAt(index);
    }
    _length = needed;
  }

  @override
  String toString() => slice(0, _length);
}
