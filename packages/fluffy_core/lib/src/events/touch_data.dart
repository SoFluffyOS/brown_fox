/// One finger on the page as a `Touch` object shows it.
final class TouchPoint {
  const TouchPoint({
    required this.id,
    required this.target,
    required this.clientX,
    required this.clientY,
    this.radiusX = 1,
    this.radiusY = 1,
    this.rotationAngle = 0,
    this.force = 0,
  });

  /// `Touch.identifier`, fixed from the finger landing until it lifts.
  final int id;

  /// The node the finger landed on: every event of the touch goes there.
  final int target;
  final double clientX;
  final double clientY;
  final double radiusX;
  final double radiusY;
  final double rotationAngle;
  final double force;
}

/// The three lists a touch event carries.
final class TouchLists {
  const TouchLists({
    required this.touches,
    required this.targetTouches,
    required this.changedTouches,
  });

  /// Every finger on the page.
  final List<TouchPoint> touches;

  /// The fingers that landed on the event's target.
  final List<TouchPoint> targetTouches;

  /// The fingers this event is about.
  final List<TouchPoint> changedTouches;
}
