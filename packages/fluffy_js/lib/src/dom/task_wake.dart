import 'dart:async';

import 'package:fluffy_js/src/dom/timers.dart';

/// Runs timers that are due now, zero delays, `setImmediate`, messages and
/// the answers of requests, as soon as the event loop is free instead of at
/// the next frame, as browsers run tasks between frames.
///
/// Waiting for the frame held every step of a chain of tasks for a whole
/// frame: React's scheduler yields every 5 ms and continues through
/// `setImmediate`, so hydrating a page took three times its script time.
/// At most [maxPerFrame] wakes run between two frames, so a chain that
/// never ends still leaves the frame its turn.
final class TaskWake {
  TaskWake({
    required this.timers,
    required this.runTimer,
    required this.canRun,
    this.holdsThrottled,
  });

  final TimerQueue timers;
  final void Function(Object? callback, List<Object?> arguments) runTimer;

  /// Whether the page may run anything now: it is neither frozen nor gone.
  final bool Function() canRun;

  /// Whether `setTimeout` and `setInterval` wait for the host's throttled
  /// wake-ups instead, as for a page out of sight; messages and
  /// `setImmediate` still run between frames.
  final bool Function()? holdsThrottled;

  /// Whether tasks run between frames; off, they wait for the next frame.
  var enabled = false;

  static const maxPerFrame = 1000;

  var _pending = false;
  var _sinceFrame = 0;

  /// Asks for the due timers to run once the event loop is free.
  void wake() {
    if (!enabled || _pending || _sinceFrame >= maxPerFrame) return;
    _pending = true;
    Timer.run(_run);
  }

  /// A frame ran the due timers; the count of wakes between frames starts
  /// again.
  void frame() => _sinceFrame = 0;

  void _run() {
    _pending = false;
    if (!canRun()) return;
    _sinceFrame++;
    final hold = holdsThrottled?.call() ?? false;
    timers.runDue(runTimer, holdThrottled: hold);
    if (timers.hasDueNow(holdThrottled: hold)) wake();
  }
}
