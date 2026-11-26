/// Bitmasks for incremental pipeline invalidation, one byte per node.
abstract final class DirtyFlags {
  /// Nothing needs doing.
  static const int clean = 0x00;

  /// Re-run the CSS cascade for the node and its subtree.
  static const int style = 0x01;

  /// Re-run layout for the node's formatting context.
  static const int layout = 0x02;

  /// Repaint only, no layout work.
  static const int paint = 0x04;

  /// Recompute this node's own style; its subtree follows only when the
  /// result, or a relation it decides for the elements below, changed. Set
  /// for the elements a class, id or attribute change can restyle.
  static const int ownStyle = 0x08;

  /// A descendant has [style] set, so a restyle must look below this node.
  static const int subtreeStyle = 0x10;

  /// Recompute this node's own style, but not its subtree's unless the
  /// result changed: a sibling selector may now answer differently because
  /// an earlier sibling changed.
  static const int selfStyle = 0x20;

  /// Like [selfStyle], for a `:has()` selector that may now answer
  /// differently because something inside it, or after it, changed. Only
  /// elements such a selector can name need the recompute.
  static const int relationStyle = 0x40;

  /// Style, layout and paint all need redoing.
  static const int all = style | layout | paint;
}

/// Interaction state bits per node, read by `:hover`, `:active`, `:focus`,
/// `:focus-within`, `:focus-visible`, `:fullscreen`, `:modal` and
/// `:popover-open`.
abstract final class StateFlags {
  static const int none = 0x00;
  static const int hover = 0x01;
  static const int active = 0x02;
  static const int focus = 0x04;

  /// The node has at least one event listener.
  static const int hasListener = 0x08;

  /// The node or one of its flat-tree descendants has focus.
  static const int focusWithin = 0x10;

  /// The node has focus and shows it, as after keyboard or script focus.
  static const int focusVisible = 0x20;

  /// The node is the element the page shows fullscreen.
  static const int fullscreen = 0x40;

  /// The node is in the top layer: a modal dialog or a showing popover.
  static const int topLayer = 0x80;
}
