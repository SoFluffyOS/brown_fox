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
