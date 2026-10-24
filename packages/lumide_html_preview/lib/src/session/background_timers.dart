import 'dart:async';

/// Wakes the scripts of a page out of sight at a throttled rate, as
/// browsers do for background tabs: once a second, and once a minute after
/// [intensiveAfter] out of sight. Each wake hands over the time spent out
/// of sight, counted in whole wake intervals.
final class BackgroundTimers {
  BackgroundTimers(this._wake);

  /// How often the timers of a page out of sight run.
  static const interval = Duration(seconds: 1);

  /// How long a page is out of sight before its timers run only once per
  /// [intensiveInterval].
  static const intensiveAfter = Duration(minutes: 5);
  static const intensiveInterval = Duration(minutes: 1);

  final void Function(Duration hiddenFor) _wake;
  Timer? _timer;
  var _hiddenFor = Duration.zero;

  /// Whether the page is out of sight and woken.
  bool get isRunning => _timer != null;

  /// The page went out of sight.
  void start() {
    if (_timer != null) return;
    _hiddenFor = Duration.zero;
    _timer = Timer.periodic(interval, _fire);
  }

  void _fire(Timer timer) {
    final every = switch (_hiddenFor >= intensiveAfter) {
      true => intensiveInterval,
      false => interval,
    };
    _hiddenFor += every;
    _wake(_hiddenFor);
    final becomesIntensive =
        identical(every, interval) && _hiddenFor >= intensiveAfter;
    if (!becomesIntensive) return;
    timer.cancel();
    _timer = Timer.periodic(intensiveInterval, _fire);
  }

  /// The page is shown again, or gone.
  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
