import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

final class _Timer {
  _Timer(this.id, this.due, this.callback, this.arguments, this.interval);

  final int id;
  int due;
  final Object? callback;
  final List<Object?> arguments;
  final int? interval;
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

  bool get hasWork => _timers.isNotEmpty || _frames.isNotEmpty;

  int setTimeout(
    Object? callback,
    num delay,
    List<Object?> arguments, {
    required bool repeat,
  }) {
    final milliseconds = switch (delay.isNaN || delay < 0) {
      true => 0,
      false => delay.toInt(),
    };
    final id = _nextId++;
    _timers.add(
      _Timer(
        id,
        clock().toInt() + milliseconds,
        callback,
        arguments,
        switch (repeat) {
          true => milliseconds < 1 ? 1 : milliseconds,
          false => null,
        },
      ),
    );
    return id;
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
    final now = clock().toInt();
    final due = _timers.where((timer) => timer.due <= now).toList()
      ..sort((a, b) {
        final byTime = a.due.compareTo(b.due);
        if (byTime != 0) return byTime;
        return a.id.compareTo(b.id);
      });
    for (final timer in due) {
      if (!_timers.contains(timer)) continue;
      final interval = timer.interval;
      if (interval == null) {
        _timers.remove(timer);
      } else {
        timer.due = now + interval;
      }
      run(timer.callback, timer.arguments);
    }
    final frames = _frames;
    _frames = [];
    for (final (_, callback) in frames) {
      run(callback, [frameTime]);
    }
  }

  void clearAll() {
    _timers.clear();
    _frames = [];
  }

  /// Whether [callback] is something a timer can call.
  bool isCallable(Object? callback) => callback is JsFunction;
}
