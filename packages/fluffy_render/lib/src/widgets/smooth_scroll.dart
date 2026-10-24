import 'package:flutter/animation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Glides a scroll over a short time instead of jumping, as browsers move
/// the page for the keyboard. A new step while one is under way adds to
/// what is left of it, so holding a key keeps the page moving evenly.
final class SmoothScroll {
  SmoothScroll({required TickerProvider vsync, required this.apply}) {
    _ticker = vsync.createTicker(_tick);
  }

  /// Moves a scroller (a scroll box, or `-1` for the page) by a step in
  /// page pixels. Returns whether it moved, so a scroll that hit its end
  /// stops.
  final bool Function(int scroller, Offset step) apply;

  /// How long one step takes.
  static const Duration duration = Duration(milliseconds: 160);

  late final Ticker _ticker;
  int? _target;
  Offset _total = Offset.zero;
  Offset _done = Offset.zero;
  Duration _start = Duration.zero;
  Duration _now = Duration.zero;

  bool get isActive => _ticker.isActive;

  /// Scrolls [target] by [delta], at once when [instant].
  void scrollBy(int target, Offset delta, {bool instant = false}) {
    if (instant) {
      finish();
      apply(target, delta);
      return;
    }
    if (_target case final current? when current != target) finish();
    final left = _total - _done;
    _target = target;
    _total = left + delta;
    _done = Offset.zero;
    _start = _now;
    if (!_ticker.isActive) {
      _now = Duration.zero;
      _start = Duration.zero;
      _ticker.start();
    }
  }

  /// Jumps to the end of the step under way.
  void finish() {
    final target = _target;
    if (target != null) {
      final left = _total - _done;
      if (left != Offset.zero) apply(target, left);
    }
    stop();
  }

  /// Leaves the scroll where it is, as a press or a wheel turn does.
  void stop() {
    if (_ticker.isActive) _ticker.stop();
    _target = null;
    _total = Offset.zero;
    _done = Offset.zero;
  }

  void _tick(Duration elapsed) {
    _now = elapsed;
    final target = _target;
    if (target == null) {
      stop();
      return;
    }
    final progress =
        ((elapsed - _start).inMicroseconds / duration.inMicroseconds).clamp(
          0.0,
          1.0,
        );
    final reached = _total * Curves.easeOutCubic.transform(progress);
    final step = reached - _done;
    _done = reached;
    final moved = step == Offset.zero || apply(target, step);
    if (progress >= 1 || !moved) stop();
  }

  void dispose() => _ticker.dispose();
}
