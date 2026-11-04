import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview_turbo/src/load_trace.dart';

/// Keeps the [LoadTrace] of the load in progress or the last one, from what
/// the session tells its loader.
final class LoadTracer {
  /// Told when a load reaches a milestone, with its trace.
  LoadTraceListener? onTrace;

  /// The trace of the load in progress or the last one, or `null`.
  LoadTrace? trace;
  Stopwatch? _clock;

  /// When the page was parsed and its files asked for, on the load's clock.
  var _parsedAt = Duration.zero;

  /// Time since the load began.
  Duration get elapsed => _clock?.elapsed ?? Duration.zero;

  /// A load began.
  void started() => _clock = Stopwatch()..start();

  /// The page of the load at [address] is parsed, [here] of it on this
  /// isolate.
  void parsed(String address, Duration here) {
    _parsedAt = elapsed;
    trace = LoadTrace(address)
      ..parse = _parsedAt
      ..parseHere = here;
  }

  /// Page scripts ran for [spent].
  void scriptRan(Duration spent) {
    final current = trace;
    if (current != null) current.script += spent;
  }

  /// Fills the trace in for [milestone] and tells the listener.
  void reached(LoadMilestone milestone, LoaderSession session) {
    final current = trace;
    if (current == null) return;
    switch (milestone) {
      case LoadMilestone.started:
        break;
      case LoadMilestone.committed:
        current
          ..committedAt = elapsed
          ..fetchWait = elapsed - _parsedAt;
      case LoadMilestone.firstPaint:
        current.firstPaintAt = elapsed;
      case LoadMilestone.settled:
        current.settledAt = elapsed;
    }
    final (:requested, :arrived) = session.files;
    current
      ..filesRequested = requested
      ..filesArrived = arrived;
    if (session.shownDocument case final document?) {
      current
        ..style = Duration(microseconds: document.styleMicros)
        ..layout = Duration(microseconds: document.layoutMicros);
    }
    onTrace?.call(milestone, current);
  }

  /// Forgets the trace, for a page shown again or dropped.
  void clear() {
    trace = null;
    _clock = null;
  }
}
