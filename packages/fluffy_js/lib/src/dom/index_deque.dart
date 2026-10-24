import 'dart:collection';

/// A list of node ids that inserts and removes at either end without moving
/// the rest, and in the middle by moving the shorter side. A live child list
/// kept up to date after each insertion needs that when a page prepends
/// thousands of rows.
final class IndexDeque extends ListBase<int> {
  IndexDeque.of(Iterable<int> items) {
    final copy = List<int>.of(items);
    _slots = List<int>.filled(copy.length + 8, 0)
      ..setRange(4, 4 + copy.length, copy);
    _start = 4;
    _length = copy.length;
  }

  late List<int> _slots;
  var _start = 0;
  var _length = 0;

  @override
  int get length => _length;

  @override
  set length(int value) {
    if (value > _length) {
      throw UnsupportedError('A deque cannot grow by length');
    }
    _length = value;
  }

  @override
  int operator [](int index) {
    RangeError.checkValidIndex(index, this);
    return _slots[_start + index];
  }

  @override
  void operator []=(int index, int value) {
    RangeError.checkValidIndex(index, this);
    _slots[_start + index] = value;
  }

  /// Makes room for one more element at either end by moving to a larger
  /// store that keeps spare space on both sides.
  void _regrow() {
    final spare = _length ~/ 2 + 8;
    final grown = List<int>.filled(_length + 2 * spare, 0)
      ..setRange(spare, spare + _length, _slots, _start);
    _slots = grown;
    _start = spare;
  }

  @override
  void add(int element) => insert(_length, element);

  @override
  void insert(int index, int element) {
    RangeError.checkValueInInterval(index, 0, _length);
    if (index == 0) {
      if (_start == 0) _regrow();
      _slots[--_start] = element;
      _length++;
      return;
    }
    if (_start + _length == _slots.length) _regrow();
    final at = _start + index;
    if (index < _length - index && _start > 0) {
      _slots.setRange(_start - 1, _start - 1 + index, _slots, _start);
      _start--;
      _slots[_start + index] = element;
    } else {
      _slots.setRange(at + 1, _start + _length + 1, _slots, at);
      _slots[at] = element;
    }
    _length++;
  }

  @override
  int removeAt(int index) {
    RangeError.checkValidIndex(index, this);
    final value = _slots[_start + index];
    if (index == 0) {
      _start++;
    } else if (index < _length - index) {
      _slots.setRange(_start + 1, _start + 1 + index, _slots, _start);
      _start++;
    } else {
      _slots.setRange(
        _start + index,
        _start + _length - 1,
        _slots,
        _start + index + 1,
      );
    }
    _length--;
    return value;
  }
}
