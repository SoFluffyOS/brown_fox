import 'dart:math' as math;

/// Parts of a file, in order and apart from each other.
final class Ranges {
  final List<int> _starts = [];
  final List<int> _ends = [];

  Iterable<(int, int)> get parts => [
    for (var i = 0; i < _starts.length; i++) (_starts[i], _ends[i]),
  ];

  void add(int start, int end) {
    if (start >= end) return;
    var from = 0;
    while (from < _starts.length && _ends[from] < start) {
      from++;
    }
    var to = from;
    var first = start;
    var last = end;
    while (to < _starts.length && _starts[to] <= end) {
      first = math.min(first, _starts[to]);
      last = math.max(last, _ends[to]);
      to++;
    }
    _starts.replaceRange(from, to, [first]);
    _ends.replaceRange(from, to, [last]);
  }

  /// The first part between [start] and [end] that is missing, or null.
  (int, int)? gap(int start, int end) {
    if (start >= end) return null;
    var from = start;
    for (var i = 0; i < _starts.length; i++) {
      if (_ends[i] <= from) continue;
      if (_starts[i] > from) return (from, math.min(end, _starts[i]));
      from = _ends[i];
      if (from >= end) return null;
    }
    return (from, end);
  }
}
