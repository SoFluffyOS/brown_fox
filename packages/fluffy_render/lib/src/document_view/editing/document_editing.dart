import 'package:fluffy_html/fluffy_html.dart';
import 'package:flutter/widgets.dart';

/// Makes an `HtmlDocumentView` of a document built from another format,
/// such as Markdown, editable where it is shown: a caret and a selection,
/// typing, input methods, deleting, Enter and Tab, each reported to the
/// host as a [SourceChange] of the text the document is built from. The
/// host makes the change and gives the view the new text; the view does
/// not change its document itself, so the text stays the one truth.
@immutable
class DocumentEditing {
  const DocumentEditing({
    required this.onChange,
    this.onSelectionChanged,
    this.focusNode,
    this.autofocus = false,
    this.caretColor,
    this.selectionColor,
    this.blinks = true,
  });

  /// Called with each change to make in the text.
  final void Function(SourceChange change) onChange;

  /// Called when the person moves the caret or the selection, in offsets of
  /// the text.
  final void Function(SourceSelection selection)? onSelectionChanged;

  /// The focus the view takes to edit; one of its own when unset.
  final FocusNode? focusNode;

  final bool autofocus;

  /// The caret's color; the text's when unset.
  final Color? caretColor;

  /// The selection's color; the [DefaultSelectionStyle]'s when unset.
  final Color? selectionColor;

  /// Whether the caret blinks; tests turn it off.
  final bool blinks;

  @override
  bool operator ==(Object other) =>
      other is DocumentEditing &&
      other.onChange == onChange &&
      other.onSelectionChanged == onSelectionChanged &&
      other.focusNode == focusNode &&
      other.autofocus == autofocus &&
      other.caretColor == caretColor &&
      other.selectionColor == selectionColor &&
      other.blinks == blinks;

  @override
  int get hashCode => Object.hash(
    onChange,
    onSelectionChanged,
    focusNode,
    autofocus,
    caretColor,
    selectionColor,
    blinks,
  );
}
