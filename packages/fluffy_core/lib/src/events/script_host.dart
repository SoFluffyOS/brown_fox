import 'package:fluffy_core/src/events/dom_event.dart';

/// What the document needs from a script engine: event delivery, and a clock
/// for timers and animation frames. The widget drives [tick] while
/// [needsFrame] is true.
abstract interface class ScriptHost implements EventHost {
  /// Whether timers or animation frames are pending.
  bool get needsFrame;

  /// Runs everything due at [now], measured from when the document loaded.
  void tick(Duration now);

  void dispose();
}
