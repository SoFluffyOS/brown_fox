import 'dart:async';

/// Wakes the scripts of a page out of sight at a throttled rate, as
/// browsers do for background tabs: once a second, and once a minute after
/// [intensiveAfter] out of sight. It runs only while the page has timers
/// waiting, so a hidden page without any costs nothing. Each wake hands over
/// how long the page has been out of sight, counted in whole wake intervals
/// while it was woken.
final class BackgroundTimers {
  BackgroundTimers({required this.wake, required this.hasWork});

  /// How often the timers of a page out of sight run.
  static const interval = Duration(seconds: 1);

  /// How long a page is out of sight before its timers run only once per
  /// [intensiveInterval].
  static const intensiveAfter = Duration(minutes: 5);
  static const intensiveInterval = Duration(minutes: 1);

  final void Function(Duration hiddenFor) wake;

  /// Whether the page has timers waiting.
  final bool Function() hasWork;

  Timer? _timer;
  var _hidden = false;
  var _hiddenFor = Duration.zero;

  /// Whether a wake is scheduled.
  bool get isRunning => _timer != null;

  /// The page went out of sight.
  void hide() {
    if (_hidden) return;
    _hidden = true;
    _hiddenFor = Duration.zero;
    poke();
  }

  /// The page may have set a timer: wake it while it is out of sight.
  void poke() {
    if (!_hidden || _timer != null || !hasWork()) return;
    _timer = Timer.periodic(_every, _fire);
  }

  Duration get _every => switch (_hiddenFor >= intensiveAfter) {
    true => intensiveInterval,
    false => interval,
  };

  void _fire(Timer timer) {
    final every = _every;
    _hiddenFor += every;
    wake(_hiddenFor);
    final changesRate = !identical(every, _every);
    if (changesRate || !hasWork()) {
      timer.cancel();
      _timer = null;
      poke();
    }
  }

  /// The page is shown again, or gone.
  void show() {
    _hidden = false;
    _timer?.cancel();
    _timer = null;
  }
}
