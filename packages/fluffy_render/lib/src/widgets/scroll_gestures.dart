import 'package:fluffy_render/src/interaction/interaction.dart';
import 'package:fluffy_render/src/widgets/page_swipe.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Scrolls the page at a view position by a delta in view pixels, positive
/// down and right as a wheel gives it. Answers whether a scroll box under the
/// position took part of it, as opposed to the page.
typedef ScrollAt = bool Function(Offset position, Offset delta);

/// Trackpad and touch scrolling for the page view: two-finger pans and touch
/// drags move the page with the fingers, and a flick keeps it moving after
/// they lift, slowing down as the platform's own scroll views do. A pinch
/// does not scroll; its scale goes to [onPinch].
final class ScrollGestures {
  ScrollGestures({
    required TickerProvider vsync,
    required this.scrollAt,
    this.onPinch,
    this.onPinchEnd,
    this.onSwipe,
    TargetPlatform? platform,
  }) : _platform = platform {
    _ticker = vsync.createTicker(_tick);
  }

  final ScrollAt scrollAt;

  /// Called with the scale of a pinch since it began.
  void Function(double scale)? onPinch;

  /// Called when the fingers of a pinch lift.
  void Function()? onPinchEnd;

  /// Called when a two-finger pan that moved mostly sideways, further than
  /// [swipeDistance], ends and no scroll box took any of it. The page never
  /// moved while it was under way, so a host can go back or forward.
  void Function(PageSwipe swipe)? onSwipe;

  final TargetPlatform? _platform;
  late final Ticker _ticker;

  VelocityTracker? _tracker;
  Offset _position = Offset.zero;
  Offset _touchStart = Offset.zero;
  var _touching = false;
  var _dragging = false;
  var _refused = false;
  var _slopped = false;
  var _allowed = TouchAction.all;
  var _pinching = false;
  var _pinched = false;
  var _swipeVoid = false;
  var _swipeLocked = false;
  var _lastPan = Offset.zero;

  Simulation? _flight;
  Offset _direction = Offset.zero;
  var _travelled = 0.0;

  /// Whether the page is still moving after a flick.
  bool get isFlying => _ticker.isActive;

  /// Whether the touch in progress has become a scroll, so lifting it must
  /// not click.
  bool get isDragging => _dragging;

  /// Stops a flick, as a new touch, a wheel turn or a key does.
  void stop() {
    if (_ticker.isActive) _ticker.stop();
    _flight = null;
  }

  void panZoomStart(PointerPanZoomStartEvent event) {
    stop();
    _pinching = false;
    _pinched = false;
    _swipeVoid = false;
    _swipeLocked = false;
    _lastPan = Offset.zero;
    _position = event.localPosition;
    _tracker = VelocityTracker.withKind(PointerDeviceKind.trackpad)
      ..addPosition(event.timeStamp, Offset.zero);
  }

  void panZoomUpdate(PointerPanZoomUpdateEvent event) {
    final scale = event.scale;
    if ((scale - 1).abs() > _pinchSlop) {
      _pinching = true;
      _pinched = true;
    }
    if (_pinching) {
      onPinch?.call(scale);
      return;
    }
    _tracker?.addPosition(event.timeStamp, event.pan);
    _lastPan = event.pan;
    final delta = event.localPanDelta;
    if (delta == Offset.zero || _swipeLocked) return;
    if (scrollAt(_position, -delta)) _swipeVoid = true;
    final sideways =
        event.pan.dx.abs() > _swipeSlop &&
        event.pan.dx.abs() > 2 * event.pan.dy.abs();
    if (sideways && !_swipeVoid) _swipeLocked = true;
  }

  void panZoomEnd(PointerPanZoomEndEvent event) {
    final tracker = _tracker;
    _tracker = null;
    if (_pinched) {
      onPinchEnd?.call();
      return;
    }
    if (_swipeLocked) {
      _swipeLocked = false;
      if (_lastPan.dx.abs() >= swipeDistance) {
        onSwipe?.call(
          switch (_lastPan.dx > 0) {
            true => PageSwipe.right,
            false => PageSwipe.left,
          },
        );
      }
      return;
    }
    if (tracker == null) return;
    _fling(tracker.getVelocity().pixelsPerSecond);
  }

  /// A finger touched the page. [allowed] is what the page's `touch-action`
  /// lets it scroll, as [TouchAction] bits.
  void touchDown(PointerDownEvent event, {int allowed = TouchAction.all}) {
    stop();
    _allowed = allowed;
    _touching = true;
    _dragging = false;
    _refused = false;
    _slopped = false;
    _touchStart = event.localPosition;
    _position = event.localPosition;
    _tracker = VelocityTracker.withKind(PointerDeviceKind.touch)
      ..addPosition(event.timeStamp, event.localPosition);
  }

  /// The finger moved; returns whether it is scrolling the page.
  bool touchMove(PointerMoveEvent event) {
    if (!_touching) return false;
    _tracker?.addPosition(event.timeStamp, event.localPosition);
    if ((event.localPosition - _touchStart).distance > kTouchSlop) {
      _slopped = true;
    }
    if (_refused) return false;
    final past = (event.localPosition - _touchStart).distance > kTouchSlop;
    if (!_dragging && !past) return false;
    // The first move past the slop scrolls by all it travelled.
    final travelled = switch (_dragging) {
      true => event.localDelta,
      false => event.localPosition - _touchStart,
    };
    final allowX = _allowed & TouchAction.panX != 0;
    final allowY = _allowed & TouchAction.panY != 0;
    if (!_dragging) {
      // The direction the finger first takes decides whether the page may
      // be scrolled by it; a page that forbids it keeps the touch.
      final sideways = travelled.dx.abs() > travelled.dy.abs();
      final permitted = switch (sideways) {
        true => allowX,
        false => allowY,
      };
      if (!permitted) {
        _refused = true;
        return false;
      }
    }
    final delta = Offset(
      switch (allowX) {
        true => travelled.dx,
        false => 0.0,
      },
      switch (allowY) {
        true => travelled.dy,
        false => 0.0,
      },
    );
    _dragging = true;
    _position = event.localPosition;
    scrollAt(_position, -delta);
    return true;
  }

  /// Whether the finger of the touch in progress, or the last one, moved
  /// farther than a tap allows.
  bool get slopped => _slopped;

  /// The page took the touch with a cancelled `touchstart` or `touchmove`:
  /// it does not scroll.
  void refuse() {
    _refused = true;
  }

  /// The finger lifted; returns whether the touch was a scroll.
  bool touchUp(PointerUpEvent event) {
    final dragged = _dragging;
    final tracker = _tracker;
    _touching = false;
    _dragging = false;
    _tracker = null;
    if (!dragged || tracker == null) return dragged;
    _fling(tracker.getVelocity().pixelsPerSecond);
    return true;
  }

  void touchCancel() {
    _touching = false;
    _dragging = false;
    _tracker = null;
  }

  void _fling(Offset fingers) {
    final velocity = -fingers;
    final speed = velocity.distance;
    if (speed < kMinFlingVelocity) return;
    final clamped = speed.clamp(0.0, kMaxFlingVelocity);
    _direction = velocity / speed;
    _travelled = 0;
    _flight = switch (_platform ?? defaultTargetPlatform) {
      TargetPlatform.macOS || TargetPlatform.iOS => BouncingScrollSimulation(
        position: 0,
        velocity: clamped,
        leadingExtent: 0,
        trailingExtent: double.maxFinite,
        spring: SpringDescription.withDampingRatio(mass: 0.5, stiffness: 100),
      ),
      _ => ClampingScrollSimulation(position: 0, velocity: clamped),
    };
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    final flight = _flight;
    if (flight == null) {
      _ticker.stop();
      return;
    }
    final seconds = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    final reached = flight.x(seconds);
    final step = reached - _travelled;
    _travelled = reached;
    if (step != 0) scrollAt(_position, _direction * step);
    if (flight.isDone(seconds)) stop();
  }

  void dispose() {
    _ticker.dispose();
  }

  /// How far the scale may drift from 1 before a pan counts as a pinch.
  static const double _pinchSlop = 0.02;

  /// How far a pan must go sideways, and how much further than up or down,
  /// before it is a swipe and the page stops following it.
  static const double _swipeSlop = 24;

  /// How far a swipe must travel to count, in view pixels.
  static const double swipeDistance = 80;
}
