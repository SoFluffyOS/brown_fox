/// Bitmasks for incremental pipeline invalidation, one byte per node.
abstract final class DirtyFlags {
  static const int clean = 0x00;

  /// Re-run the CSS cascade for the node and its subtree.
  static const int style = 0x01;

  /// Re-run layout for the node's formatting context.
  static const int layout = 0x02;

  /// Repaint only, no layout work.
  static const int paint = 0x04;

  /// The node has at least one event listener.
  static const int hasEventListener = 0x08;

  /// A descendant has [style] set, so a restyle must look below this node.
  static const int subtreeStyle = 0x10;

  static const int all = style | layout | paint;
}

/// Interaction state bits per node, read by `:hover`, `:active` and `:focus`.
abstract final class StateFlags {
  static const int none = 0x00;
  static const int hover = 0x01;
  static const int active = 0x02;
  static const int focus = 0x04;
}
