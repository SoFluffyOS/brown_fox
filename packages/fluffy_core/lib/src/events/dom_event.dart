/// An event travelling through the tree: a pointer, keyboard or form event.
final class DomEvent {
  DomEvent(
    this.type,
    this.target, {
    this.clientX = 0,
    this.clientY = 0,
    this.button = 0,
    this.key = '',
    this.bubbles = true,
  }) : currentTarget = target;

  /// The event name as an atom: `click`, `mouseover`, `keydown`, ...
  final int type;

  /// The node the event started at.
  final int target;

  /// The node whose listeners are running now.
  int currentTarget;

  final double clientX;
  final double clientY;
  final int button;
  final String key;
  final bool bubbles;

  /// Set by a listener to cancel the browser's default action.
  bool defaultPrevented = false;

  /// Set by a listener to stop the event reaching ancestors.
  bool propagationStopped = false;
}

/// Runs the listeners registered on a node. The script engine implements it.
abstract interface class EventHost {
  /// Calls every listener of [event]'s type on `event.currentTarget`.
  void invokeListeners(DomEvent event);

  /// Calls the listeners registered on `window` for [event]'s type, after
  /// the event bubbled through the document.
  void invokeWindowListeners(DomEvent event);
}

/// A host that walks the whole event path itself, capture phase included.
abstract interface class EventPathHost implements EventHost {
  /// Delivers [event] from its target through the capture, target and
  /// bubble phases, up to the window.
  void dispatchEvent(DomEvent event);
}
