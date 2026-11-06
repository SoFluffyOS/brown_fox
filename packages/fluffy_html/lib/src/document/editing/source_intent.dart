/// What a person editing a rendered document asks for, in offsets into the
/// text it is built from; an [EditableSource] works out the [SourceChange]
/// that does it in that text, so the text stays the one truth.
sealed class SourceIntent {
  const SourceIntent();
}

/// Puts [text] in place of the characters from [start] to [end], as typing,
/// pasting, a composing input method and deleting a selection do; the
/// markup between them stays unless all the text it marks goes.
final class ReplaceText extends SourceIntent {
  const ReplaceText(this.start, this.end, this.text);

  final int start;
  final int end;
  final String text;
}

/// Deletes across the edge of the block the caret at [offset] stands at
/// the start of ([backward]) or at the end of, as Backspace and Delete do
/// there: joins the blocks, or undoes the block's own form first, such as
/// a heading's or a list item's.
final class JoinBlock extends SourceIntent {
  const JoinBlock(this.offset, {required this.backward});

  final int offset;
  final bool backward;
}

/// Breaks the block at the selection from [start] to [end] in two, as
/// Enter does: a list item goes on with a new item, and an empty one ends
/// its list.
final class SplitBlock extends SourceIntent {
  const SplitBlock(this.start, this.end);

  final int start;
  final int end;
}

/// Breaks the line inside the block, as Shift+Enter does.
final class BreakLine extends SourceIntent {
  const BreakLine(this.start, this.end);

  final int start;
  final int end;
}

/// Moves the list items the selection from [start] to [end] touches one
/// level in, or out with [outdent], as Tab and Shift+Tab do.
final class IndentItems extends SourceIntent {
  const IndentItems(this.start, this.end, {this.outdent = false});

  final int start;
  final int end;
  final bool outdent;
}

/// Checks or unchecks the task list item whose box is [node].
final class ToggleTask extends SourceIntent {
  const ToggleTask(this.node);

  final int node;
}
