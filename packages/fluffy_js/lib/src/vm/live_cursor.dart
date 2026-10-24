/// What a cursor or iterator step returns once it has nothing left.
final Object iterationDone = Object();

/// Walks the keys of a `Map` or `Set` the way JavaScript does while the
/// collection changes: deleted keys are skipped and keys added meanwhile are
/// visited after the ones already queued.
final class LiveCursor {
  LiveCursor(this._snapshot, this._has, this._additions);

  final List<Object?> Function() _snapshot;
  final bool Function(Object?) _has;

  /// Counts every key a script added to the collection. A walk that ends
  /// with the count it began with has nothing new to visit.
  final int Function() _additions;
  var _mark = -1;
  List<Object?>? _pending;
  Set<Object?>? _seen;
  var _index = 0;
  var _finished = false;

  /// The next key, or [iterationDone].
  Object? next() {
    if (_finished) return iterationDone;
    if (_pending == null) {
      _mark = _additions();
      _pending = _snapshot();
    }
    while (true) {
      final pending = _pending ?? const [];
      while (_index < pending.length) {
        final key = pending[_index++];
        if (_has(key)) return key;
      }
      if (_additions() == _mark) {
        _finished = true;
        return iterationDone;
      }
      _mark = _additions();
      final seen = _seen ??= {...pending};
      final fresh = [
        for (final key in _snapshot())
          if (!seen.contains(key)) key,
      ];
      if (fresh.isEmpty) {
        _finished = true;
        return iterationDone;
      }
      seen.addAll(fresh);
      _pending = fresh;
      _index = 0;
    }
  }
}
