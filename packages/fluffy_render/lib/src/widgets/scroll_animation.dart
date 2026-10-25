import 'dart:math' as math;

import 'package:flutter/scheduler.dart';

/// A scripted smooth scroll: reports an eased fraction from `0` to `1`, one
/// step per frame, until it reaches `1` or is cancelled.
final class ScrollAnimation {
  ScrollAnimation({
    required this.onStep,
    this.duration = const Duration(milliseconds: 300),
  });

  /// Receives the eased fraction of the way the scroll has come.
  final void Function(double fraction) onStep;

  final Duration duration;

  int? _callback;
  Duration? _start;

  bool get isActive => _callback != null;

  void start() {
    cancel();
    _schedule();
  }

  void cancel() {
    if (_callback case final id?) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(id);
    }
    _callback = null;
    _start = null;
  }

  void _schedule() {
    _callback = SchedulerBinding.instance.scheduleFrameCallback(_frame);
  }

  void _frame(Duration now) {
    _callback = null;
    final start = _start ??= now;
    final elapsed = (now - start).inMicroseconds / duration.inMicroseconds;
    final linear = math.min(1.0, elapsed);
    final done = linear >= 1;
    if (!done) _schedule();
    if (done) _start = null;
    onStep(_easeInOut(linear));
  }

  /// The cubic ease browsers use for smooth scrolls.
  static double _easeInOut(double t) => switch (t < 0.5) {
    true => 4 * t * t * t,
    false => 1 - math.pow(-2 * t + 2, 3) / 2,
  };
}
