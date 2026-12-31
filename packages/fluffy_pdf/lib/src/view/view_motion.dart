import 'dart:async';
import 'dart:math' as math;

import 'package:fluffy_pdf/src/view/trackpad_scroll.dart';
import 'package:fluffy_pdf/src/view/viewport.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Moves a viewport over time.
final class ViewMotion {
  ViewMotion(TickerProvider provider, {PdfTrackpadScrollBuilder? trackpad}) {
    _ticker = provider.createTicker(_tick);
    _trackpad = trackpad?.call(provider, _moveBy);
  }

  /// Slower than this, in logical pixels per second, a glide is over: nobody
  /// sees it, but it would go on for seconds.
  static const _restingSpeed = 10.0;

  late final Ticker _ticker;

  /// How the app scrolls with a trackpad, if not the way of the view.
  late final PdfTrackpadScroll? _trackpad;
  bool _isTrackpadGliding = false;
  PdfViewport? viewport;

  /// Moves the view for a time in seconds. Returns whether it goes on.
  bool Function(double seconds)? _step;
  Completer<void>? _arrival;

  bool get isActive => _step != null || _isTrackpadGliding;

  /// Calls [step] for each frame until it returns false. The future ends then,
  /// or when something else moves the view.
  Future<void> run(bool Function(double seconds) step) {
    halt();
    _step = step;
    viewport?.isMoving = true;
    unawaited(_ticker.start());
    return (_arrival = Completer<void>()).future;
  }

  /// Stops whatever moves the view.
  void halt() {
    if (_ticker.isActive) _ticker.stop();
    _trackpad?.stop();
    _isTrackpadGliding = false;
    _step = null;
    _arrival?.complete();
    _arrival = null;
  }

  void _tick(Duration elapsed) {
    final goesOn = _step?.call(_seconds(elapsed)) ?? false;
    if (goesOn) return;
    halt();
    viewport?.isMoving = false;
  }

  static double _seconds(Duration time) =>
      time.inMicroseconds / Duration.microsecondsPerSecond;

  Future<void> showPage(
    int page, {
    required Duration duration,
    required Curve curve,
    double? x,
    double? y,
  }) {
    final viewport = this.viewport;
    if (viewport == null) return Future.value();
    final from = viewport.offset;
    final index = page.clamp(0, viewport.layout.count - 1);
    final seconds = _seconds(duration);
    return run((time) {
      final share = curve.transform(math.min(1, time / seconds));
      // Looked up each time: pages above can turn out to be taller.
      final to = viewport.offsetOf(index, x: x, y: y);
      viewport.moveTo(from + (to - from) * share);
      return time < seconds;
    });
  }

  Future<void> zoom(
    double zoom,
    Offset focal, {
    required Duration duration,
    required Curve curve,
  }) {
    final viewport = this.viewport;
    if (viewport == null) return Future.value();
    final from = viewport.zoom;
    final seconds = _seconds(duration);
    return run((time) {
      final share = curve.transform(math.min(1, time / seconds));
      viewport.zoomTo(from + (zoom - from) * share, focal);
      return time < seconds;
    });
  }

  /// The trackpad's own way, except where the view stops at each page.
  PdfTrackpadScroll? _ownWay({required bool isTrackpad}) {
    final isFree = !(viewport?.isPaged ?? true);
    return switch (isTrackpad && isFree) {
      true => _trackpad,
      false => null,
    };
  }

  void _moveBy(Offset delta) {
    final viewport = this.viewport;
    if (viewport == null) return;
    final hasMoved = viewport.moveTo(viewport.offset + delta);
    // At the edge of the document, a glide is over.
    if (hasMoved || !_isTrackpadGliding) return;
    halt();
    viewport.isMoving = false;
  }

  /// Moves the view by [delta] along with the fingers that hold it.
  void follow(Offset delta, {bool isTrackpad = false}) {
    if (_ownWay(isTrackpad: isTrackpad) case final trackpad?) {
      return trackpad.scroll(delta);
    }
    _moveBy(delta);
  }

  /// Lets go of the view with [velocity] in logical pixels per second.
  void release(Offset velocity, {bool isTrackpad = false}) {
    final viewport = this.viewport;
    if (viewport == null) return;
    if (_ownWay(isTrackpad: isTrackpad) case final trackpad?) {
      _isTrackpadGliding = true;
      return trackpad.release(_rest);
    }
    final isThrown = velocity.distance >= kMinFlingVelocity;
    if (!viewport.isPaged) {
      if (isThrown) return fling(velocity);
      viewport.isMoving = false;
      return;
    }
    final place = viewport.restingPlace(velocity);
    if (place != null) return unawaited(glideTo(place));
    if (isThrown) return fling(velocity);
    viewport.isMoving = false;
  }

  void _rest() {
    _isTrackpadGliding = false;
    viewport?.isMoving = false;
  }

  /// Shows the page [step] further on, or the two that are side by side.
  void turnPage(int step) {
    final viewport = this.viewport;
    if (viewport == null) return;
    unawaited(glideTo(viewport.offsetOf(viewport.pageAfter(step))));
  }

  /// Moves to [offset] in a moment, as a page that is turned.
  Future<void> glideTo(
    Offset offset, {
    Duration duration = const Duration(milliseconds: 260),
  }) {
    final viewport = this.viewport;
    if (viewport == null) return Future.value();
    final from = viewport.offset;
    if ((offset - from).distance < 0.5) {
      viewport
        ..moveTo(offset)
        ..isMoving = false;
      return Future.value();
    }
    final seconds = _seconds(duration);
    return run((time) {
      final share = Curves.easeOutCubic.transform(math.min(1, time / seconds));
      viewport.moveTo(from + (offset - from) * share);
      return time < seconds;
    });
  }

  /// Lets the view glide on with [velocity] in logical pixels per second.
  void fling(Offset velocity) {
    final viewport = this.viewport;
    if (viewport == null) return;
    final start = viewport.offset;
    final horizontal = _friction(start.dx, velocity.dx);
    final vertical = _friction(start.dy, velocity.dy);
    unawaited(
      run((time) {
        final next = Offset(horizontal.x(time), vertical.x(time));
        final hasMoved = switch (viewport.isPaged) {
          true => viewport.moveWithinRow(next),
          false => viewport.moveTo(next),
        };
        if (viewport.isPaged && !hasMoved && time > 0.05) return false;
        final max = viewport.maxOffset;
        final offset = viewport.offset;
        final isDoneX =
            horizontal.isDone(time) || offset.dx <= 0 || offset.dx >= max.dx;
        final isDoneY =
            vertical.isDone(time) || offset.dy <= 0 || offset.dy >= max.dy;
        return !isDoneX || !isDoneY;
      }),
    );
  }

  static Simulation _friction(double position, double velocity) =>
      switch (defaultTargetPlatform) {
        TargetPlatform.iOS || TargetPlatform.macOS => FrictionSimulation(
          0.135,
          position,
          velocity,
          tolerance: const Tolerance(velocity: _restingSpeed),
        ),
        _ => ClampingScrollSimulation(position: position, velocity: velocity),
      };

  void dispose() {
    halt();
    _trackpad?.dispose();
    _ticker.dispose();
  }
}
