import 'package:fluffy_html/src/document/editing/source_intent.dart';

/// One replacement in a document's source text: [text] in place of the
/// characters from [start] to [end].
final class SourceEdit {
  const SourceEdit(this.start, this.end, this.text);

  /// An insertion of [text] at [offset].
  const SourceEdit.insert(int offset, this.text) : start = offset, end = offset;

  /// The removal of the characters from [start] to [end].
  const SourceEdit.delete(this.start, this.end) : text = '';

  final int start;
  final int end;
  final String text;

  /// How far the edit moves the text after it.
  int get delta => text.length - (end - start);

  @override
  bool operator ==(Object other) =>
      other is SourceEdit &&
      other.start == start &&
      other.end == end &&
      other.text == text;

  @override
  int get hashCode => Object.hash(start, end, text);

  @override
  String toString() => 'SourceEdit($start, $end, ${_quoted(text)})';

  static String _quoted(String text) =>
      "'${text.replaceAll('\n', r'\n').replaceAll("'", r"\'")}'";
}

/// A selection in a document's source text: [base] stays as it grows,
/// [extent] moves and is where the caret is.
typedef SourceSelection = ({int base, int extent});

/// What an edit made in a rendered document does to the text the document
/// is built from: the [edits], in order and apart, with offsets into the
/// text before any of them, and where the selection stands after them, as
/// offsets into the edited text, or `null` to keep it where it maps to.
final class SourceChange {
  const SourceChange(this.edits, {this.selection, this.intent});

  /// A change that only moves the selection.
  const SourceChange.select(SourceSelection this.selection)
    : edits = const [],
      intent = null;

  final List<SourceEdit> edits;

  final SourceSelection? selection;

  /// What the person asked for, so a host can group the change with the
  /// ones before it as its undo history groups typing.
  final SourceIntent? intent;

  /// This change, made for [intent].
  SourceChange forIntent(SourceIntent intent) =>
      SourceChange(edits, selection: selection, intent: intent);

  /// Whether the change leaves the text as it is.
  bool get keepsText => edits.isEmpty;

  /// [text] with the [edits] made.
  String applyTo(String text) {
    final buffer = StringBuffer();
    var from = 0;
    for (final edit in edits) {
      buffer
        ..write(text.substring(from, edit.start))
        ..write(edit.text);
      from = edit.end;
    }
    buffer.write(text.substring(from));
    return buffer.toString();
  }

  /// Where [offset] of the text before the change is after it: text an
  /// edit replaced moves to the end of what replaced it, and an insertion
  /// at [offset] goes before it.
  int mapOffset(int offset) {
    var shift = 0;
    for (final edit in edits) {
      if (edit.start > offset) break;
      if (edit.start == offset && edit.end == offset) {
        shift += edit.delta;
        continue;
      }
      if (edit.start == offset) break;
      if (edit.end > offset) return edit.start + shift + edit.text.length;
      shift += edit.delta;
    }
    return offset + shift;
  }

  @override
  String toString() => 'SourceChange($edits, selection: $selection)';
}
