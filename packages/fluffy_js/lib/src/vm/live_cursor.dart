/// What a cursor or iterator step returns once it has nothing left.
final Object iterationDone = Object();

/// Walks the keys of a `Map` or `Set` the way JavaScript does while the
/// collection changes: deleted keys are skipped and keys added meanwhile are
/// visited after the ones already queued.
final class LiveCursor {
  LiveCursor(this._snapshot, this._has);

  final List<Object?> Function() _snapshot;
  final bool Function(Object?) _has;
  List<Object?>? _pending;
  Set<Object?>? _seen;
  var _index = 0;
  var _finished = false;

  /// The next key, or [iterationDone].
  Object? next() {
    if (_finished) return iterationDone;
    var pending = _pending ??= _snapshot();
    while (true) {
      while (_index < pending.length) {
        final key = pending[_index++];
        if (_has(key)) return key;
      }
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
      pending = _pending = fresh;
      _index = 0;
    }
  }
}
