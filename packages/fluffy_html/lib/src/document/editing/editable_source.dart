import 'package:fluffy_html/src/document/editing/document_caret.dart';
import 'package:fluffy_html/src/document/editing/source_change.dart';
import 'package:fluffy_html/src/document/editing/source_intent.dart';

/// A document builder whose document can be edited where it is shown: it
/// maps places in the document to offsets of the text it was built from and
/// back, and turns what a person asks for into edits of that text, which
/// the host makes, so the text stays the one truth.
abstract interface class EditableSource {
  /// The text the document was last built from.
  String get text;

  /// Where text typed at character [offset] of the text node [node] goes,
  /// or `null` when the node is not made from the text. A caret between
  /// two characters takes the form of the one before it, so text typed at
  /// the end of emphasis goes inside it.
  int? caretOffset(int node, int offset);

  /// The text from which character [index] of the text node [node] comes,
  /// `(start, end)`, or `null` when it comes from none.
  (int, int)? characterRange(int node, int index);

  /// The text of what shows as one piece next to a caret at [offset], such
  /// as a picture, a box or a line break, `(start, end)`: the one it ends
  /// at with [backward], the one it starts at otherwise, which Backspace
  /// and Delete take whole; `null` when there is none.
  (int, int)? atomNextTo(int offset, {required bool backward});

  /// The HTML of what the text from [start] to [end] shows, for the
  /// clipboard's `text/html`, or `''` when nothing shows there.
  String htmlOfSource(int start, int end);

  /// Where a caret at [offset] of the text shows.
  DocumentCaret caretAt(int offset);

  /// The change of the text that does [intent], or `null` when it does
  /// nothing there.
  SourceChange? change(SourceIntent intent);
}
