import 'dart:async';

/// The time web fonts are held to: how long each has been loading and when
/// its block and swap periods end.
abstract interface class FontClock {
  /// Milliseconds since an arbitrary start.
  int get nowMs;

  /// Runs [run] once after [ms] milliseconds; the returned function cancels
  /// it.
  void Function() after(int ms, void Function() run);
}

/// A [FontClock] on the wall clock, as a browser counts font loads in real
/// time.
final class WallFontClock implements FontClock {
  WallFontClock() {
    _watch.start();
  }

  final Stopwatch _watch = Stopwatch();

  @override
  int get nowMs => _watch.elapsedMilliseconds;

  @override
  void Function() after(int ms, void Function() run) {
    final timer = Timer(Duration(milliseconds: ms), run);
    return timer.cancel;
  }
}
