/// What a context menu at a point of the page can act on: the link and the
/// image there, the selected text, and whether it opened on a text field.
final class ContextMenuTarget {
  const ContextMenuTarget({
    this.link,
    this.image,
    this.selectedText = '',
    this.editable = false,
  });

  /// The `href` of the link under the point, as written in the page.
  final String? link;

  /// The `src` of the image under the point, as written in the page.
  final String? image;

  /// The text selected in the field or on the page, empty for none.
  final String selectedText;

  /// Whether the point is on a text field the user can type in.
  final bool editable;
}
