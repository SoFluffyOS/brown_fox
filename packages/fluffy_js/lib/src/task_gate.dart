import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:fluffy_js/src/vm/interpreter.dart';

/// Keeps a page's script tasks whole while one of them is stopped by its
/// time slice.
///
/// A task may run for at most [slice] of an event-loop turn before the
/// interpreter stops it, so frames and input get their turn; it carries on
/// in the next turn, before anything else of the page runs. Tasks that come
/// due meanwhile (timers, events, the parser's next nodes, answers from the
/// network) wait in order and run once it is done, so to the page the task
/// ran to completion as it does in a browser.
final class TaskGate {
  TaskGate(this.vm, this.resume) {
    vm.sliceGoesOn = _goesOn;
  }

  final Interpreter vm;

  /// Carries on with the stopped task in a new turn.
  final void Function() resume;

  /// Script time per event-loop turn, or `null` to run each task to its end
  /// at once.
  Duration? slice;

  /// Whether something waits for the event loop, such as a frame the view
  /// asked for while the page scrolls. While nothing does, a task runs on
  /// past its [slice], up to [longSlice], so a page that loads unwatched is
  /// not cut into turns it does not need. Unset, every slice ends a turn.
  bool Function()? turnWanted;

  /// The longest a task runs in one turn when nothing waits: input that
  /// arrives meanwhile is seen this late at most.
  Duration longSlice = const Duration(milliseconds: 50);

  /// Script time all the turns from one frame of the view to the next may
  /// take while something waits for the event loop ([turnWanted]), at
  /// least, and as much more as is left before the next frame is due; past
  /// it, a task its slice stopped carries on after the next frame. A frame
  /// that came after two turns of a slice each, a timer's and its own
  /// animation frames', held the view twice as long as one. Unset, each
  /// turn has its [slice].
  Duration? frameShare;

  /// Script time since the last [frame], turns ended.
  var _sinceFrame = 0;

  /// When the last [frame] began, on [Interpreter.sliceClock], or -1.
  var _frameAt = -1;

  /// The time from one frame to the next, as the last ones came.
  var _frameInterval = _defaultInterval;

  static const _defaultInterval = 16667;

  /// How long before the next frame is due the turns before it end.
  static const _frameMargin = 3000;

  /// Whether a stopped task waits for the next frame to carry on.
  var _afterFrame = false;
  Timer? _frameFallback;

  /// Carries on without the frame when none comes this soon.
  static const _frameWait = Duration(milliseconds: 20);

  var _turnStart = -1;

  final Queue<void Function()> _held = Queue();
  final List<void Function()> _whenDone = [];

  /// When the current turn's slice ends, on [Interpreter.sliceClock], or -1
  /// before the turn's first task.
  var _turnEnd = -1;
  var _atomic = 0;
  var _resumeScheduled = false;

  /// Whether a task is stopped and waits to carry on.
  bool get isBusy => vm.isSuspended;

  /// Whether tasks are waiting for the stopped one.
  bool get hasHeld => _held.isNotEmpty;

  /// Queues [action] behind the stopped task, when there is one; `false`
  /// when it may run now.
  bool hold(void Function() action) {
    if (!vm.isSuspended) return false;
    _held.add(action);
    return true;
  }

  /// Runs [action] once the stopped task is done, or now when none is.
  void whenDone(void Function() action) {
    if (!vm.isSuspended) {
      action();
      return;
    }
    _whenDone.add(action);
  }

  /// Starts the slice of an outermost task: the turn's, when one is set.
  void arm() {
    final length = slice;
    if (length == null || _atomic > 0) return;
    if (_turnEnd < 0) {
      _turnStart = Interpreter.sliceClock.elapsedMicroseconds;
      _turnEnd = _turnStart + _turnLength(length.inMicroseconds);
      scheduleMicrotask(_endTurn);
    }
    vm.sliceEnd = _turnEnd;
  }

  void _endTurn() {
    _sinceFrame += Interpreter.sliceClock.elapsedMicroseconds - _turnStart;
    _turnEnd = -1;
  }

  /// The slice of a turn that starts now: what the frame's share leaves,
  /// but never under a millisecond, so every turn makes progress.
  int _turnLength(int length) {
    final share = frameShare;
    if (share == null || !(turnWanted?.call() ?? false)) return length;
    final now = Interpreter.sliceClock.elapsedMicroseconds;
    final left = math.max(share.inMicroseconds - _sinceFrame, _untilFrame(now));
    if (left >= length) return length;
    if (left < 1000) return 1000;
    return left;
  }

  /// Script time since the last frame, the turn running now included.
  int get _spentSinceFrame => switch (_turnEnd < 0) {
    true => _sinceFrame,
    false =>
      _sinceFrame + Interpreter.sliceClock.elapsedMicroseconds - _turnStart,
  };

  /// Script time left before the next frame is due, as the frames come:
  /// a frame that drew quickly leaves the turns after it the rest of the
  /// interval, less a margin. A share alone left a GitHub page's script
  /// idle half of every frame while it scrolled.
  int _untilFrame(int now) {
    if (_frameAt < 0) return 0;
    return _frameAt + _frameInterval - _frameMargin - now;
  }

  /// A frame of the view began: the turns after it start a share of their
  /// own, and a task that waited for it carries on once it is drawn.
  void frame() {
    final now = Interpreter.sliceClock.elapsedMicroseconds;
    final gap = now - _frameAt;
    final steady = _frameAt >= 0 && gap > 4000 && gap < 50000;
    if (steady) _frameInterval = (_frameInterval * 3 + gap) ~/ 4;
    _frameAt = now;
    _sinceFrame = 0;
    if (!_afterFrame) return;
    _afterFrame = false;
    _frameFallback?.cancel();
    _frameFallback = null;
    _resumeScheduled = false;
    scheduleResume();
  }

  /// Moves the slice on when nothing waits for the turn and the turn is
  /// within [longSlice].
  bool _goesOn() {
    final wanted = turnWanted;
    final length = slice;
    if (wanted == null || length == null || _turnEnd < 0) return false;
    final now = Interpreter.sliceClock.elapsedMicroseconds;
    if (now - _turnStart >= longSlice.inMicroseconds || wanted()) return false;
    _turnEnd = now + length.inMicroseconds;
    vm.sliceEnd = _turnEnd;
    return true;
  }

  /// Ends the slice of an outermost task.
  void disarm() => vm.sliceEnd = -1;

  /// Whether the turn's slice is used up.
  bool get turnOver =>
      _turnEnd >= 0 && Interpreter.sliceClock.elapsedMicroseconds >= _turnEnd;

  /// Runs [body] with no slice, for work the host needs done before it
  /// goes on, such as delivering an event whose default action waits on
  /// its listeners.
  T atomically<T>(T Function() body) {
    final saved = vm.sliceEnd;
    _atomic++;
    vm.sliceEnd = -1;
    try {
      return body();
    } finally {
      _atomic--;
      vm.sliceEnd = saved;
    }
  }

  /// Asks for [resume] in a later turn, after the frames and input waiting.
  void scheduleResume() {
    if (_resumeScheduled) return;
    _resumeScheduled = true;
    final share = frameShare;
    final waitsForFrame =
        share != null &&
        (turnWanted?.call() ?? false) &&
        _spentSinceFrame >= share.inMicroseconds &&
        _untilFrame(Interpreter.sliceClock.elapsedMicroseconds) < 1000;
    if (waitsForFrame) {
      _afterFrame = true;
      _frameFallback ??= Timer(_frameWait, () {
        _frameFallback = null;
        if (!_afterFrame) return;
        _afterFrame = false;
        _resumeScheduled = false;
        _sinceFrame = 0;
        scheduleResume();
      });
      return;
    }
    Timer.run(() {
      _resumeScheduled = false;
      resume();
    });
  }

  /// Runs what waited for the stopped task once it is done: the actions of
  /// [whenDone], then the held tasks in order, until one stops or the turn
  /// is over; what is left goes on in the next turn.
  void drain() {
    if (vm.isSuspended) return;
    if (_whenDone.isNotEmpty) {
      final done = List.of(_whenDone);
      _whenDone.clear();
      for (final action in done) {
        action();
      }
    }
    while (_held.isNotEmpty && !vm.isSuspended) {
      if (turnOver) {
        scheduleResume();
        return;
      }
      _held.removeFirst()();
    }
  }

  /// Forgets the stopped task and everything that waited for it.
  void clear() {
    _frameFallback?.cancel();
    _frameFallback = null;
    _afterFrame = false;
    vm.dropSuspended();
    _held.clear();
    _whenDone.clear();
  }
}
