import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/src/interaction/interaction.dart';
import 'package:flutter/gestures.dart';

/// Reads the device, pressure and contact size off Flutter's pointer
/// events and keeps what a touch had when it landed, so every event of it
/// reaches the page as the same `pointerId`.
final class PointerInputReader {
  PointerInputReader(this._pointers);

  final PointerDispatcher _pointers;
  final Map<int, PointerInput> _touches = {};
  final Set<int> _cancelled = {};

  static PointerKind kindOf(PointerDeviceKind kind) => switch (kind) {
    PointerDeviceKind.touch => PointerKind.touch,
    PointerDeviceKind.stylus ||
    PointerDeviceKind.invertedStylus => PointerKind.pen,
    _ => PointerKind.mouse,
  };

  double _pressure(PointerEvent event, {required bool down}) {
    final range = event.pressureMax - event.pressureMin;
    if (range <= 0) {
      return switch (down) {
        true => 0.5,
        false => 0.0,
      };
    }
    return ((event.pressure - event.pressureMin) / range).clamp(0.0, 1.0);
  }

  /// The input of a mouse or pen event. A touch has [touch] instead, and one
  /// that has none, as a touch pressed with a button of its own, is read as
  /// the mouse.
  PointerInput mouseOrPen(PointerEvent event, double zoom) {
    final kind = kindOf(event.kind);
    if (kind != PointerKind.pen) return PointerInput.mouse;
    final (tiltX, tiltY) = _tilt(event);
    return PointerInput(
      kind: kind,
      id: _pointers.idFor(kind, event.device),
      pressure: _pressure(event, down: event.down),
      width: _size(event.radiusMajor, zoom),
      height: _size(event.radiusMinor, zoom),
      tiltX: tiltX,
      tiltY: tiltY,
    );
  }

  /// The pen's lean as `tiltX` and `tiltY`. Flutter reports the angle from
  /// the surface's normal and the direction the pen points, measured from
  /// the top of the screen; a pen that reports neither stands upright.
  (int, int) _tilt(PointerEvent event) {
    if (event.tilt <= 0) return (0, 0);
    final altitude = math.pi / 2 - event.tilt;
    final azimuth = event.orientation - math.pi / 2;
    return PenAngles.toTilt(
      altitude,
      switch (azimuth < 0) {
        true => azimuth + 2 * math.pi,
        false => azimuth,
      },
    );
  }

  double _size(double radius, double zoom) =>
      (2 * radius / zoom).clamp(1.0, double.infinity);

  /// The input of a finger landing: it gets its `pointerId` here.
  PointerInput landing(PointerEvent event, double zoom) {
    final id = _pointers.idFor(PointerKind.touch, event.pointer);
    final input = PointerInput(
      kind: PointerKind.touch,
      id: id,
      isPrimary: _pointers.landsPrimary(id),
      pressure: _pressure(event, down: true),
      width: _size(event.radiusMajor, zoom),
      height: _size(event.radiusMinor, zoom),
    );
    _touches[event.pointer] = input;
    return input;
  }

  /// The input of a finger that is down, or `null` for one that never
  /// landed here.
  PointerInput? touch(PointerEvent event) => _touches[event.pointer];

  /// Whether the page was told the touch was cancelled; asks once.
  bool wasCancelled(PointerEvent event) => _cancelled.remove(event.pointer);

  /// Records that the page was told the touch was cancelled.
  void markCancelled(PointerEvent event) => _cancelled.add(event.pointer);

  bool isCancelled(PointerEvent event) => _cancelled.contains(event.pointer);

  void lifted(PointerEvent event) => _touches.remove(event.pointer);
}
