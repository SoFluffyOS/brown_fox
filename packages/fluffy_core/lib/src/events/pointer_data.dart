/// The device behind a pointer event, as `pointerType` names it.
enum PointerKind {
  mouse('mouse'),
  touch('touch'),
  pen('pen');

  const PointerKind(this.domName);

  /// The value of `PointerEvent.pointerType`.
  final String domName;
}

/// What a `PointerEvent` carries beyond a mouse event.
final class PointerData {
  const PointerData({
    required this.id,
    required this.kind,
    this.isPrimary = true,
    this.width = 1,
    this.height = 1,
    this.pressure = 0,
    this.tiltX = 0,
    this.tiltY = 0,
    this.twist = 0,
    this.coalesced = false,
  });

  /// `pointerId`: `1` for the mouse, one per contact for the others.
  final int id;
  final PointerKind kind;
  final bool isPrimary;

  /// The contact size in CSS pixels.
  final double width;
  final double height;
  final double pressure;
  final int tiltX;
  final int tiltY;
  final int twist;

  /// Whether `getCoalescedEvents()` has the event itself to return, as it
  /// has for a move.
  final bool coalesced;
}
