import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/src/interaction/pointer_dispatcher.dart';

final class _Finger {
  _Finger(this.id, this.target, this.startX, this.startY)
    : x = startX,
      y = startY;

  final int id;
  final int target;
  final double startX;
  final double startY;
  double x;
  double y;
  double radiusX = 1;
  double radiusY = 1;
  double force = 0;

  /// Whether the finger left its slop region, after which every move is
  /// reported.
  bool slopped = false;

  /// Whether a `touchstart` or `touchend` was cancelled, which leaves the
  /// mouse events of the tap out.
  bool cancelledTap = false;
}

/// Makes the touch events of the fingers on the page: `touchstart` after
/// the `pointerdown` of the same finger, `touchmove` once it leaves its
/// slop region, `touchend` and `touchcancel` after the pointer events of
/// its lifting. Each goes to the node the finger landed on.
final class TouchDispatcher {
  TouchDispatcher(this._arena, this._dispatch, {this.slop = 15});

  final DocumentArena _arena;
  final void Function(DomEvent event) _dispatch;

  /// How far a lone finger may drift before `touchmove` is sent, in CSS
  /// pixels.
  final double slop;

  late final int _start = _arena.atoms.intern('touchstart');
  late final int _move = _arena.atoms.intern('touchmove');
  late final int _end = _arena.atoms.intern('touchend');
  late final int _cancel = _arena.atoms.intern('touchcancel');

  final Map<int, _Finger> _fingers = {};
  var _nextIdentifier = 0;

  /// Whether a script listens for touch events.
  bool get isListening => _arena.pointers.touchListened;

  /// Whether the finger of [input] is down.
  bool isDown(PointerInput input) => _fingers.containsKey(input.id);

  /// Whether the mouse events of the tap of [input] are left out because
  /// `touchstart` or `touchend` was cancelled.
  bool leavesOutTap(PointerInput input) =>
      _fingers[input.id]?.cancelledTap ?? false;

  TouchPoint _point(_Finger finger) => TouchPoint(
    id: finger.id,
    target: finger.target,
    clientX: finger.x,
    clientY: finger.y,
    radiusX: finger.radiusX,
    radiusY: finger.radiusY,
    force: finger.force,
  );

  DomEvent _event(
    int type,
    _Finger finger,
    List<_Finger> changed, {
    required bool cancelable,
    required int modifiers,
  }) {
    final down = _fingers.values.toList();
    return DomEvent(
      type,
      finger.target,
      clientX: finger.x,
      clientY: finger.y,
      cancelable: cancelable,
      modifiers: modifiers,
      touches: TouchLists(
        touches: [for (final other in down) _point(other)],
        targetTouches: [
          for (final other in down)
            if (other.target == finger.target) _point(other),
        ],
        changedTouches: [for (final other in changed) _point(other)],
      ),
    );
  }

  /// A finger landed on [node]. Returns whether `touchstart` was cancelled.
  bool start(
    PointerInput input,
    int node,
    double x,
    double y, {
    int modifiers = 0,
  }) {
    final finger = _Finger(_nextIdentifier++, node, x, y)
      ..radiusX = input.width / 2
      ..radiusY = input.height / 2
      ..force = input.pressure;
    final joined = _fingers.isNotEmpty;
    _fingers[input.id] = finger;
    // Slop only holds back the one finger of a gesture that may still be a
    // tap; a second finger makes it a gesture of its own.
    if (joined) {
      for (final other in _fingers.values) {
        other.slopped = true;
      }
    }
    if (!isListening) return false;
    final event = _event(
      _start,
      finger,
      [finger],
      cancelable: true,
      modifiers: modifiers,
    );
    _dispatch(event);
    if (event.defaultPrevented) finger.cancelledTap = true;
    return event.defaultPrevented;
  }

  /// A finger moved to ([x], [y]). Returns whether a script cancelled the
  /// `touchmove`; [cancelable] is `false` once the browser scrolls.
  bool move(
    PointerInput input,
    double x,
    double y, {
    required bool cancelable,
    int modifiers = 0,
  }) {
    final finger = _fingers[input.id];
    if (finger == null) return false;
    finger
      ..x = x
      ..y = y
      ..radiusX = input.width / 2
      ..radiusY = input.height / 2
      ..force = input.pressure;
    if (!finger.slopped) {
      final drift = math.sqrt(
        math.pow(x - finger.startX, 2) + math.pow(y - finger.startY, 2),
      );
      if (drift <= slop) return false;
      finger.slopped = true;
    }
    if (!isListening) return false;
    final event = _event(
      _move,
      finger,
      [finger],
      cancelable: cancelable,
      modifiers: modifiers,
    );
    _dispatch(event);
    return event.defaultPrevented;
  }

  /// A finger lifted. Returns whether the mouse events of its tap are left
  /// out, because a script cancelled `touchstart` or this `touchend`.
  bool end(
    PointerInput input,
    double x,
    double y, {
    required bool cancelable,
    int modifiers = 0,
  }) {
    final finger = _fingers[input.id];
    if (finger == null) return false;
    finger
      ..x = x
      ..y = y;
    if (isListening) {
      _fingers.remove(input.id);
      final event = _event(
        _end,
        finger,
        [finger],
        cancelable: cancelable,
        modifiers: modifiers,
      );
      _dispatch(event);
      return finger.cancelledTap || event.defaultPrevented;
    }
    _fingers.remove(input.id);
    return finger.cancelledTap;
  }

  /// The system took a finger away.
  void cancel(PointerInput input, {int modifiers = 0}) {
    final finger = _fingers.remove(input.id);
    if (finger == null || !isListening) return;
    _dispatch(
      _event(
        _cancel,
        finger,
        [finger],
        cancelable: false,
        modifiers: modifiers,
      ),
    );
  }
}
