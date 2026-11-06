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

  /// The innermost block element whose Markdown holds [offset], such as the
  /// paragraph, heading, list item, table cell or code block an editor's
  /// cursor stands in, or [DocumentArena.noNode] between blocks.
  int blockAt(int offset) {
    for (
      var cursor = nodeAt(offset);
      cursor != DocumentArena.noNode;
      cursor = arena.parentIdx[cursor]
    ) {
      final tag = arena.tagAtom[cursor];
      if (tag == Atoms.body || tag == Atoms.html) break;
      final isBlock = arena.isElement(cursor) && _blocks.contains(tag);
      if (isBlock && rangeOf(cursor) != null) return cursor;
    }
    return DocumentArena.noNode;
  }

  static const Set<int> _blocks = {
    Atoms.p,
    Atoms.h1,
    Atoms.h2,
    Atoms.h3,
    Atoms.h4,
    Atoms.h5,
    Atoms.h6,
    Atoms.blockquote,
    Atoms.ul,
    Atoms.ol,
    Atoms.li,
    Atoms.pre,
    Atoms.hr,
    Atoms.table,
    Atoms.tr,
    Atoms.td,
    Atoms.th,
    Atoms.dl,
    Atoms.dt,
    Atoms.dd,
    Atoms.div,
    Atoms.section,
    Atoms.article,
    Atoms.aside,
    Atoms.nav,
    Atoms.header,
    Atoms.footer,
    Atoms.main,
    Atoms.figure,
    Atoms.figcaption,
    Atoms.address,
    Atoms.details,
    Atoms.summary,
    Atoms.center,
    Atoms.fieldset,
  };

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

  /// The Markdown a selection from [startNode] to [endNode] stands for, as
  /// written: a text node's ends at offsets [startOffset] and [endOffset]
  /// into its data, an element's whole.
  ///
  /// An end inside an element the Markdown cannot cut, such as emphasis, a
  /// link, inline code, a code block or a table, moves out to that
  /// element's edge, up to the element both ends are in, so `word here` of
  /// `A *word* here` is `*word* here`. Paragraphs, headings, quotes, lists
  /// and their items are cut where the selection is. Empty when an end
  /// maps to no Markdown.
  String markdownBetween(
    int startNode,
    int startOffset,
    int endNode,
    int endOffset,
  ) {
    final common = _commonAncestor(startNode, endNode);
    final from = _edge(startNode, startOffset, common, start: true);
    final to = _edge(endNode, endOffset, common, start: false);
    if (from == null || to == null || to < from) return '';
    return text.substring(from, to);
  }

  static const Set<int> _cuttable = {
    Atoms.html,
    Atoms.body,
    Atoms.p,
    Atoms.h1,
    Atoms.h2,
    Atoms.h3,
    Atoms.h4,
    Atoms.h5,
    Atoms.h6,
    Atoms.blockquote,
    Atoms.ul,
    Atoms.ol,
    Atoms.li,
    Atoms.div,
    Atoms.section,
    Atoms.details,
  };

  /// The offset in the Markdown of an end of a selection at [node], moved
  /// out of the outermost element below [common] that cannot be cut.
  int? _edge(int node, int offset, int common, {required bool start}) {
    var whole = DocumentArena.noNode;
    for (
      var cursor = node;
      cursor != DocumentArena.noNode && cursor != common;
      cursor = arena.parentIdx[cursor]
    ) {
      final uncuttable =
          arena.isElement(cursor) && !_cuttable.contains(arena.tagAtom[cursor]);
      if (uncuttable) whole = cursor;
    }
    final isText = !arena.isElement(node);
    final edgeOf = switch ((whole == DocumentArena.noNode, isText)) {
      (true, true) => null,
      (true, false) => node,
      (false, _) => whole,
    };
    if (edgeOf == null) {
      if (rangeOf(node) == null) return null;
      return sourceOffset(node, offset);
    }
    return switch (rangeOf(edgeOf)) {
      (final from, final to) => switch (start) {
        true => from,
        false => to,
      },
      null => null,
    };
  }

  int _commonAncestor(int a, int b) {
    final above = <int>{};
    for (
      var cursor = a;
      cursor != DocumentArena.noNode;
      cursor = arena.parentIdx[cursor]
    ) {
      above.add(cursor);
    }
    for (
      var cursor = b;
      cursor != DocumentArena.noNode;
      cursor = arena.parentIdx[cursor]
    ) {
      if (above.contains(cursor)) return cursor;
    }
    return DocumentArena.noNode;
  }
}
