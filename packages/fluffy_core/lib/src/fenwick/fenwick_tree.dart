import 'dart:typed_data';

/// A Fenwick (binary indexed) tree over block heights: point updates and
/// prefix sums in O(log n), and a search for the block at a scroll offset.
final class FenwickTree {
  FenwickTree([int capacity = 64])
    : _tree = Float64List(capacity + 1),
      _values = Float64List(capacity + 1),
      _capacity = capacity;

  Float64List _tree;
  Float64List _values;
  int _capacity;
  int _length = 0;

  /// Number of slots in use.
  int get length => _length;

  /// Sum of every value.
  double get total => prefixSum(_length);

  /// Appends a slot with [value] and returns its index.
  int add(double value) {
    if (_length == _capacity) _grow();
    final index = _length++;
    _values[index + 1] = 0;
    _updateTree(index + 1, value);
    _values[index + 1] = value;
    return index;
  }

  /// The value at [index].
  double operator [](int index) => _values[index + 1];

  /// Sets slot [index] to [value] in O(log n).
  void set(int index, double value) {
    final delta = value - _values[index + 1];
    if (delta == 0) return;
    _values[index + 1] = value;
    _updateTree(index + 1, delta);
  }

  /// Sum of the first [count] slots, in O(log n).
  double prefixSum(int count) {
    var sum = 0.0;
    var node = count;
    while (node > 0) {
      sum += _tree[node];
      node -= node & -node;
    }
    return sum;
  }

  /// Index of the slot containing [offset]: the first slot whose end lies
  /// beyond it. Offsets past the end return `length - 1`, negatives `0`.
  int indexAt(double offset) {
    if (_length == 0) return -1;
    if (offset <= 0) return 0;
    var position = 0;
    var remaining = offset;
    var step = 1;
    while (step * 2 <= _length) {
      step *= 2;
    }
    while (step > 0) {
      final next = position + step;
      if (next <= _length && _tree[next] <= remaining) {
        position = next;
        remaining -= _tree[next];
      }
      step ~/= 2;
    }
    return switch (position >= _length) {
      true => _length - 1,
      false => position,
    };
  }

  /// Forgets every slot, keeping the memory.
  void clear() {
    _tree.fillRange(0, _tree.length, 0);
    _values.fillRange(0, _values.length, 0);
    _length = 0;
  }

  void _updateTree(int node, double delta) {
    var cursor = node;
    while (cursor <= _capacity) {
      _tree[cursor] += delta;
      cursor += cursor & -cursor;
    }
  }

  void _grow() {
    final snapshot = List<double>.generate(
      _length,
      (index) => _values[index + 1],
    );
    _capacity = _capacity * 2;
    _tree = Float64List(_capacity + 1);
    _values = Float64List(_capacity + 1);
    final used = _length;
    _length = 0;
    for (var index = 0; index < used; index++) {
      add(snapshot[index]);
    }
  }
}
