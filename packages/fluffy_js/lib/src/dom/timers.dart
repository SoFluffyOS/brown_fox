import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

final class _Timer {
  _Timer(
    this.id,
    this.due,
    this.callback,
    this.arguments,
    this.interval,
    this.nesting, {
    required this.throttles,
  });

  final int id;
  int due;
  final Object? callback;
  final List<Object?> arguments;
  final int? interval;

  /// How many timers deep this one was set from, as browsers count to clamp
  /// a chain of zero delays.
  final int nesting;

  /// Whether a page out of sight runs it only at its throttled wake-ups:
  /// `setTimeout` and `setInterval` are, messages and `setImmediate` are
  /// not, as in browsers.
  final bool throttles;
}

/// `setTimeout`, `setInterval` and `requestAnimationFrame` on a virtual
/// clock the host advances.
final class TimerQueue {
  TimerQueue(this.vm, this.clock);

  final Interpreter vm;

  /// Milliseconds since the document started.
  final double Function() clock;

  var _nextId = 1;
  final List<_Timer> _timers = [];
  var _frames = <(int, Object?)>[];

  /// The nesting level of the timer whose callback is running, or 0.
  var _running = 0;

  /// Called when a timer is set that is due already, so a host that runs
  /// tasks between frames can run it without waiting for the next [tick].
  void Function()? onDueNow;

  /// Whether a task of the page is stopped and the callbacks still due
  /// must wait for it: they stay queued for the next run.
  bool Function()? waits;

  /// Called whenever a timer is set, so a host that wakes a page out of
  /// sight only while it has timers knows to start again.
  void Function()? onSet;

  /// Past this nesting level a delay is at least [clampedDelay], as in
  /// browsers, so a chain of zero delays cannot keep the page busy.
  static const nestingClamp = 5;
  static const clampedDelay = 4;

  bool get hasWork => _timers.isNotEmpty || _frames.isNotEmpty;

  /// Whether a timeout, interval, message or `setImmediate` is waiting.
  bool get hasTimers => _timers.isNotEmpty;

  /// Whether an animation frame callback waits for the next frame.
  bool get hasFrames => _frames.isNotEmpty;

  /// When the earliest timer is due, in milliseconds on the clock, or
  /// `null` when none is set.
  int? get nextDue {
    int? earliest;
    for (final timer in _timers) {
      if (earliest == null || timer.due < earliest) earliest = timer.due;
    }
    return earliest;
  }

  /// Sets a timer. [clamp] follows the browsers' rule for `setTimeout` and
  /// `setInterval` that a deeply nested timer waits at least
  /// [clampedDelay]; `setImmediate` and messages are not clamped.
  int setTimeout(
    Object? callback,
    num delay,
    List<Object?> arguments, {
    required bool repeat,
    bool clamp = false,
  }) {
    final requested = switch (delay.isNaN || delay < 0) {
      true => 0,
      false => delay.toInt(),
    };
    final nesting = _running + 1;
    final isClamped =
        clamp && nesting > nestingClamp && requested < clampedDelay;
    final milliseconds = switch (isClamped) {
      true => clampedDelay,
      false => requested,
    };
    final id = _nextId++;
    final now = clock().toInt();
    _timers.add(
      _Timer(
        id,
        now + milliseconds,
        callback,
        arguments,
        switch (repeat) {
          true => milliseconds < 1 ? 1 : milliseconds,
          false => null,
        },
        nesting,
        throttles: clamp,
      ),
    );
    if (milliseconds == 0) onDueNow?.call();
    onSet?.call();
    return id;
  }

  /// Whether a timer is due at the clock's time.
  bool get hasDue => hasDueNow();

  /// Whether a timer is due at the clock's time, leaving out the timers
  /// that throttle when [holdThrottled] is set.
  bool hasDueNow({bool holdThrottled = false}) {
    final now = clock().toInt();
    for (final timer in _timers) {
      if (holdThrottled && timer.throttles) continue;
      if (timer.due <= now) return true;
    }
    return false;
  }

  void clear(Object? id) {
    if (id is! num) return;
    _timers.removeWhere((timer) => timer.id == id.toInt());
  }

  int requestFrame(Object? callback) {
    final id = _nextId++;
    _frames.add((id, callback));
    return id;
  }

  void cancelFrame(Object? id) {
    if (id is! num) return;
    _frames.removeWhere((frame) => frame.$1 == id.toInt());
  }

  /// Runs due timers in order, then animation frame callbacks queued so far.
  /// [run] executes one callback with its error handling.
  void tick(
    void Function(Object? callback, List<Object?> arguments) run,
    double frameTime,
  ) {
    runDue(run);
    final frames = _frames;
    _frames = [];
    final waiting = waits;
    for (var index = 0; index < frames.length; index++) {
      if (waiting != null && waiting()) {
        // The rest run with the next frame, ahead of those asked since.
        _frames = [...frames.sublist(index), ..._frames];
        return;
      }
      run(frames[index].$2, [frameTime]);
    }
  }

  /// Runs the timers due at the clock's time, in order, and not the
  /// animation frame callbacks; timers they set wait for the next call.
  /// With [holdThrottled], `setTimeout` and `setInterval` wait too, for a
  /// page out of sight between its throttled wake-ups.
  void runDue(
    void Function(Object? callback, List<Object?> arguments) run, {
    bool holdThrottled = false,
  }) {
    final now = clock().toInt();
    bool isDue(_Timer timer) =>
        timer.due <= now && !(holdThrottled && timer.throttles);
    final due = _timers.where(isDue).toList()
      ..sort((a, b) {
        final byTime = a.due.compareTo(b.due);
        if (byTime != 0) return byTime;
        return a.id.compareTo(b.id);
      });
    final waiting = waits;
    for (final timer in due) {
      if (waiting != null && waiting()) return;
      if (!_timers.contains(timer)) continue;
      final interval = timer.interval;
      if (interval == null) {
        _timers.remove(timer);
      } else {
        timer.due = now + interval;
      }
      final outer = _running;
      _running = timer.nesting;
      try {
        run(timer.callback, timer.arguments);
      } finally {
        _running = outer;
      }
    }
  }

  void clearAll() {
    _timers.clear();
    _frames = [];
  }

  /// Whether [callback] is something a timer can call.
  bool isCallable(Object? callback) => callback is JsFunction;
}
