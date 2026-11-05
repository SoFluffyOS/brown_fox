import 'package:fluffy_core/fluffy_core.dart';

/// Where the nodes of a Markdown document come from in its Markdown, read
/// off the arena's source lanes: every element and text node the Markdown
/// made records the range of the Markdown it stands for, for scroll sync,
/// click to source and copying a selection as the Markdown it was.
final class MarkdownSourceMap {
  const MarkdownSourceMap(
    this.arena, {
    required this.buffer,
    required this.text,
  });

  final DocumentArena arena;

  /// The buffer the Markdown's spans point into.
  final int buffer;

  /// The Markdown.
  final String text;

  /// The node [node] takes its range from: itself when it was made from the
  /// Markdown, else the nearest element above it that was, as text the
  /// Markdown does not hold, such as a code block's last line ending, takes
  /// its element's.
  int _mapped(int node) {
    var cursor = node;
    while (cursor != DocumentArena.noNode && arena.bufferId[cursor] != buffer) {
      cursor = arena.parentIdx[cursor];
    }
    return cursor;
  }

  /// The range `(start, end)` of the Markdown [node] comes from, or `null`
  /// when nothing in it was made from the Markdown.
  (int, int)? rangeOf(int node) {
    if (node < 0 || node >= arena.length) return null;
    final mapped = _mapped(node);
    if (mapped == DocumentArena.noNode) return null;
    final start = arena.sourceStart[mapped];
    final end = arena.sourceEnd[mapped];
    if (start < 0 || end > text.length || end < start) return null;
    return (start, end);
  }

  /// The Markdown [node] comes from, as written.
  String markdownOf(int node) => switch (rangeOf(node)) {
    (final start, final end) => text.substring(start, end),
    null => '',
  };

  /// The deepest node whose Markdown holds [offset], or the deepest whose
  /// Markdown ends at it; the document node when none does.
  int nodeAt(int offset) {
    var node = 0;
    while (true) {
      var found = DocumentArena.noNode;
      var child = arena.firstChildIdx[node];
      while (child != DocumentArena.noNode) {
        final mapped = arena.bufferId[child] == buffer;
        final holds =
            mapped &&
            arena.sourceStart[child] <= offset &&
            offset <= arena.sourceEnd[child];
        final passesThrough = !mapped && arena.isElement(child);
        if (holds || (passesThrough && _holdsInside(child, offset))) {
          found = child;
          if (holds && offset < arena.sourceEnd[child]) break;
        }
        child = arena.nextSiblingIdx[child];
      }
      if (found == DocumentArena.noNode) return node;
      node = found;
    }
  }

  /// Whether an element made from no Markdown, such as a `<body>`, holds a
  /// node that holds [offset].
  bool _holdsInside(int element, int offset) {
    var child = arena.firstChildIdx[element];
    while (child != DocumentArena.noNode) {
      if (arena.bufferId[child] == buffer &&
          arena.sourceStart[child] <= offset &&
          offset <= arena.sourceEnd[child]) {
        return true;
      }
      if (arena.bufferId[child] != buffer &&
          arena.isElement(child) &&
          _holdsInside(child, offset)) {
        return true;
      }
      child = arena.nextSiblingIdx[child];
    }
    return false;
  }

  /// The offset in the Markdown of the character at [index] of the text of
  /// [textNode]: exact for text that is a span of the Markdown, the start
  /// of its range for text of its own.
  int sourceOffset(int textNode, int index) {
    final range = rangeOf(textNode);
    if (range == null) return 0;
    final (start, end) = range;
    final isSpan =
        arena.bufferId[textNode] == buffer &&
        !arena.textOverrides.containsKey(textNode);
    if (!isSpan) return start;
    final offset = start + index;
    return switch (offset > end) {
      true => end,
      false => offset,
    };
  }
}
