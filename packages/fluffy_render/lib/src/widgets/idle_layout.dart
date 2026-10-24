import 'dart:async';
import 'dart:math' as math;

import 'package:fluffy_render/src/document/document.dart';

/// Lays out the page below the view in the time between frames, so a
/// scroll finds it laid out and the whole page is laid out soon after it
/// first shows.
///
/// The work runs in slices of one layout pass each, sized from the last
/// slice to take about [slice], every one its own event-loop task so input
/// waits for at most one. After a frame, slices run until [budget] is used;
/// then they wait for the next frame, or a frame interval when none comes.
/// A scroll gives what is left of the budget to the frame it asks for.
final class IdleLayout {
  IdleLayout({required this.onLaidOut});

  /// Called with the document height after a slice laid out more.
  final void Function(double height) onLaidOut;

  /// Idle work allowed between two frames.
  static const Duration budget = Duration(milliseconds: 8);

  /// What one slice aims to take.
  static const Duration slice = Duration(milliseconds: 3);

  /// The wait for a new budget when no frame comes: one frame at 60 Hz.
  static const Duration frameInterval = Duration(microseconds: 16667);

  FluffyDocument? _document;
  Timer? _timer;
  var _spentMicros = 0;

  /// Page pixels the last slice laid out per microsecond.
  var _pixelsPerMicro = 0.0;

  /// How many slices ran, for tests and profiling.
  int slices = 0;

  /// A frame of [document] was painted: a new budget starts after it.
  void framePainted(FluffyDocument document) {
    _document = document;
    _startBudget();
  }

  /// Input wants the next frame: the slices wait until it is painted.
  void yieldToInput() => _spentMicros = budget.inMicroseconds;

  void cancel() {
    _timer?.cancel();
    _timer = null;
    _document = null;
  }

  void _startBudget() {
    _spentMicros = 0;
    _schedule(Duration.zero);
  }

  void _schedule(Duration delay) {
    _timer?.cancel();
    _timer = null;
    final hasWork = _document?.hasEstimates ?? false;
    if (!hasWork) return;
    _timer = Timer(delay, _run);
  }

  void _run() {
    _timer = null;
    final document = _document;
    if (document == null || document.isDisposed) return;
    if (_spentMicros >= budget.inMicroseconds) {
      _timer = Timer(frameInterval, _startBudget);
      return;
    }
    final view = document.layout.viewportHeight;
    // Until a slice was timed, half a screen: on a heavy page that is
    // already more than one slice should take.
    final distance = switch (_pixelsPerMicro > 0) {
      true => (slice.inMicroseconds * _pixelsPerMicro).clamp(
        view / 4,
        view * 100,
      ),
      false => view / 2,
    };
    final clock = Stopwatch()..start();
    // Nothing to do now: all is laid out, or a change waits for a frame,
    // which lays it out and starts a new budget when painted.
    final height = document.layoutAhead(distance);
    if (height == null) return;
    final spent = math.max(1, clock.elapsedMicroseconds);
    slices++;
    _spentMicros += spent;
    _pixelsPerMicro = distance / spent;
    onLaidOut(height);
    _schedule(Duration.zero);
  }
}
