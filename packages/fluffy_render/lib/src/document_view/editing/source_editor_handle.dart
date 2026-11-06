import 'package:fluffy_html/fluffy_html.dart';

/// What a host asks of the editor of an editable document view, through
/// its `HtmlDocumentController`.
abstract interface class SourceEditorHandle {
  /// The selection in offsets of the text, or `null` before the person
  /// places a caret.
  SourceSelection? get selection;

  /// Puts the selection at [selection] of the text the view shows.
  void select(SourceSelection selection);

  /// Works out the change [intent] makes and reports it as the person's
  /// own edits are; `false` when it changes nothing.
  bool edit(SourceIntent intent);

  /// Reports [change], worked out by the host, as an edit made here.
  void apply(SourceChange change);

  /// Takes the keyboard focus to edit.
  void focus();

  /// Takes the caret back from the block widget standing for [node], which
  /// took it: to the text after it, [forward], or before it.
  void leaveSlot(int node, {required bool forward});
}
