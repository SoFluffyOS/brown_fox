/// Where a caret at an offset of a document's source text shows in the
/// document.
sealed class DocumentCaret {
  const DocumentCaret();
}

/// In the text node [node], before its character [offset].
final class TextCaret extends DocumentCaret {
  const TextCaret(this.node, this.offset);

  final int node;
  final int offset;

  @override
  bool operator ==(Object other) =>
      other is TextCaret && other.node == node && other.offset == offset;

  @override
  int get hashCode => Object.hash(node, offset);

  @override
  String toString() => 'TextCaret($node, $offset)';
}

/// At the start of [node], an element with no text yet, such as an empty
/// list item or heading.
final class ElementCaret extends DocumentCaret {
  const ElementCaret(this.node);

  final int node;

  @override
  bool operator ==(Object other) => other is ElementCaret && other.node == node;

  @override
  int get hashCode => node.hashCode;

  @override
  String toString() => 'ElementCaret($node)';
}

/// On a line of its own after the block [after], where text typed starts a
/// new block; at the top of the document when [after] is no node (`-1`).
final class GapCaret extends DocumentCaret {
  const GapCaret(this.after);

  final int after;

  @override
  bool operator ==(Object other) => other is GapCaret && other.after == after;

  @override
  int get hashCode => after.hashCode;

  @override
  String toString() => 'GapCaret($after)';
}
