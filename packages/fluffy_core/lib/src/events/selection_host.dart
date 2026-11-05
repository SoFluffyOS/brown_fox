/// A script engine that mirrors the text the user selects, so
/// `getSelection()` reads what is highlighted. Offsets are into the text
/// nodes' data.
abstract interface class SelectionHost {
  /// The user selected from ([anchorNode], [anchorOffset]) to
  /// ([focusNode], [focusOffset]), or placed a caret when both are equal.
  void userSelected(
    int anchorNode,
    int anchorOffset,
    int focusNode,
    int focusOffset,
  );

  /// The user's selection went away.
  void userClearedSelection();
}

/// A place in the tree as the DOM names one: a node and an offset into its
/// data, or into its children for an element.
typedef BoundaryPoint = ({int node, int offset});

/// A script engine whose selection script can change, so the host can draw
/// what script selected.
abstract interface class SelectionSource {
  /// Calls [listener] after script changed the selection, with its anchor
  /// and focus, both `null` when script emptied it.
  void listenForScriptSelection(
    void Function(BoundaryPoint? anchor, BoundaryPoint? focus)? listener,
  );
}
