import 'dart:async';
import 'dart:collection';

/// A bounded number of downloads in flight, handed out in the order they
/// were asked for.
///
/// A page of two thousand pictures that asked for all of them at once would
/// open as many connections and keep the event loop busy setting them up
/// before its first frame. With a few slots the first pictures, which are
/// the ones at the top, come first and the rest follow as slots free up.
final class FetchSlots {
  FetchSlots(this.limit);

  /// Downloads in flight at most.
  final int limit;

  final Queue<Completer<bool>> _waiting = Queue();
  var _inFlight = 0;

  /// Downloads holding a slot now.
  int get inFlight => _inFlight;

  /// Downloads waiting for a slot.
  int get waiting => _waiting.length;

  /// Takes a slot when one is free, which the caller gives back with
  /// [release].
  bool tryAcquire() {
    if (_inFlight >= limit) return false;
    _inFlight++;
    return true;
  }

  /// Completes with `true` once a slot is handed to the caller, after
  /// [tryAcquire] found none free, or with `false` when [cancelAll] dropped
  /// the request.
  Future<bool> whenFree() {
    final turn = Completer<bool>();
    _waiting.add(turn);
    return turn.future;
  }

  /// Gives a slot back; the next waiter takes it over.
  void release() {
    if (_waiting.isNotEmpty) {
      _waiting.removeFirst().complete(true);
      return;
    }
    if (_inFlight > 0) _inFlight--;
  }

  /// Drops every waiter and forgets the slots in flight, for a new page
  /// whose downloads must not queue behind the last one's.
  void cancelAll() {
    while (_waiting.isNotEmpty) {
      _waiting.removeFirst().complete(false);
    }
    _inFlight = 0;
  }
}
