/// What a host's input needs from a page's dialogs and popovers: pressing an
/// invoker, and the close request of the Escape key.
abstract interface class TopLayerHost {
  /// Whether a popover is showing or a modal dialog is open, so the host
  /// can skip asking for the Escape key at all.
  bool get hasTopLayer;

  /// Runs what pressing [node] does when it names a popover to toggle, and
  /// returns whether it did.
  bool activateInvoker(int node);

  /// Hands the Escape key to the topmost modal dialog or popover that
  /// closes by it; returns whether one took it.
  bool closeRequest();

  /// A pointer's button went down at [target], at ([x], [y]) of the view,
  /// for light dismiss to note what was pressed. Only the [primary] button
  /// takes part.
  void pointerPressed(
    int target, {
    required bool primary,
    required double x,
    required double y,
  });

  /// The button came up at [target], after the page's listeners for the
  /// release ran: a press that began and ended outside a popover or a
  /// dialog that closes by it dismisses it.
  void pointerReleased(
    int target, {
    required bool primary,
    required double x,
    required double y,
  });
}
