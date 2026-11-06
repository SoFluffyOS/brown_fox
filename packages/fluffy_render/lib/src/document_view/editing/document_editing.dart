import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/src/document_view/editing/editor_keys.dart';
import 'package:fluffy_render/src/widgets/page_clipboard.dart';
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
    this.commandOf,
    this.enterSlot,
    this.clipboard,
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

  /// The command a key stands for in the host's keymap, or `null`. When
  /// set, the keymap's keys select all, copy, cut and paste, in place of
  /// the platform's; other keys the view leaves, such as undo's, reach the
  /// host.
  final EditCommand? Function(KeyEvent event)? commandOf;

  /// Called when the caret, moved by a key, reaches the widget standing as
  /// a block for the element [node], coming [down] the page or up it:
  /// `true` when the widget takes the caret, as an editor of a code block
  /// shown there does, which gives it back with
  /// `HtmlDocumentController.leaveSlot`. The caret steps over it otherwise.
  final bool Function(int node, {required bool down})? enterSlot;

  /// Where copy and cut put the selected text, with the HTML of what it
  /// shows when [PageClipboard.acceptsHtml]; Flutter's clipboard, which
  /// keeps the text alone, when unset.
  final PageClipboard? clipboard;

  @override
  bool operator ==(Object other) =>
      other is DocumentEditing &&
      other.onChange == onChange &&
      other.onSelectionChanged == onSelectionChanged &&
      other.focusNode == focusNode &&
      other.autofocus == autofocus &&
      other.caretColor == caretColor &&
      other.selectionColor == selectionColor &&
      other.blinks == blinks &&
      other.commandOf == commandOf &&
      other.enterSlot == enterSlot &&
      other.clipboard == clipboard;

  @override
  int get hashCode => Object.hash(
    onChange,
    onSelectionChanged,
    focusNode,
    autofocus,
    caretColor,
    selectionColor,
    blinks,
    commandOf,
    enterSlot,
    clipboard,
  );
}
