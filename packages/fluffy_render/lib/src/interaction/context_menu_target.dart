/// What a context menu at a point of the page can act on: the link and the
/// image there, the selected text, and whether it opened on a text field.
final class ContextMenuTarget {
  const ContextMenuTarget({
    this.link,
    this.linkReferrerPolicy,
    this.image,
    this.selectedText = '',
    this.editable = false,
    this.copy,
    this.cut,
    this.paste,
    this.selectAll,
  });

  /// The `href` of the link under the point, as written in the page.
  final String? link;

  /// The referrer policy the link asks for itself (`no-referrer` for
  /// `rel=noreferrer`, else its `referrerpolicy` attribute), or `null`.
  final String? linkReferrerPolicy;

  /// The `src` of the image under the point, as written in the page.
  final String? image;

  /// The text selected in the field or on the page, empty for none.
  final String selectedText;

  /// Whether the point is on a text field the user can type in.
  final bool editable;

  /// Copies the selection, as the menu's Copy does; `null` when the view
  /// cannot.
  final void Function()? copy;

  /// Cuts the field's selection.
  final void Function()? cut;

  /// Pastes into the field.
  final void Function()? paste;

  /// Selects the whole field, or the whole page.
  final void Function()? selectAll;

  /// This target with the view's ways to act on it.
  ContextMenuTarget withActions({
    required void Function() copy,
    required void Function() cut,
    required void Function() paste,
    required void Function() selectAll,
  }) => ContextMenuTarget(
    link: link,
    linkReferrerPolicy: linkReferrerPolicy,
    image: image,
    selectedText: selectedText,
    editable: editable,
    copy: copy,
    cut: cut,
    paste: paste,
    selectAll: selectAll,
  );
}
