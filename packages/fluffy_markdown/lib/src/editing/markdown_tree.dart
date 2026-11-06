import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_markdown/src/document/markdown_source_map.dart';
import 'package:fluffy_markdown/src/editing/character_offsets.dart';
import 'package:fluffy_markdown/src/editing/list_marker.dart';

/// What editing reads of a Markdown document's tree: its blocks, the text
/// in them and where every character of that text comes from.
final class MarkdownTree {
  MarkdownTree(this.map) : _del = map.arena.atoms.lookup('del');

  final MarkdownSourceMap map;
  final int _del;
  final Map<int, CharacterOffsets> _offsets = {};

  DocumentArena get arena => map.arena;

  String get text => map.text;

  static const int noNode = DocumentArena.noNode;

  /// Blocks that hold text of their own, where a caret stands.
  static const Set<int> _leafBlocks = {
    Atoms.p,
    Atoms.h1,
    Atoms.h2,
    Atoms.h3,
    Atoms.h4,
    Atoms.h5,
    Atoms.h6,
    Atoms.li,
    Atoms.pre,
    Atoms.td,
    Atoms.th,
    Atoms.dt,
    Atoms.dd,
    Atoms.summary,
  };

  static const Set<int> _headings = {
    Atoms.h1,
    Atoms.h2,
    Atoms.h3,
    Atoms.h4,
    Atoms.h5,
    Atoms.h6,
  };

  /// Blocks around others: their own text is none.
  static const Set<int> _containers = {
    Atoms.blockquote,
    Atoms.ul,
    Atoms.ol,
    Atoms.table,
    Atoms.thead,
    Atoms.tbody,
    Atoms.tr,
    Atoms.dl,
    Atoms.div,
    Atoms.section,
    Atoms.details,
    Atoms.body,
    Atoms.html,
  };

  bool isElement(int node) => arena.isElement(node);

  int tagOf(int node) => arena.tagAtom[node];

  bool isHeading(int node) => _headings.contains(tagOf(node));

  bool isLeafBlock(int node) =>
      isElement(node) && _leafBlocks.contains(tagOf(node));

  bool isContainer(int node) =>
      isElement(node) && _containers.contains(tagOf(node));

  /// Whether [node] is a block of either kind, or a rule.
  bool isBlock(int node) =>
      isLeafBlock(node) || isContainer(node) || tagOf(node) == Atoms.hr;

  /// Emphasis, links, code and the like: elements inside a block's text
  /// whose Markdown is a mark at each end.
  bool isInlineMarkup(int node) {
    if (!isElement(node)) return false;
    final tag = tagOf(node);
    return tag == Atoms.em ||
        tag == Atoms.strong ||
        tag == Atoms.code ||
        tag == Atoms.a ||
        tag == _del;
  }

  bool isLink(int node) => isElement(node) && tagOf(node) == Atoms.a;

  bool isMapped(int node) =>
      node >= 0 && node < arena.length && arena.bufferId[node] == map.buffer;

  /// Whether [node] is text made from the Markdown.
  bool isMappedText(int node) => isMapped(node) && !isElement(node);

  (int, int)? rangeOf(int node) {
    if (!isMapped(node)) return null;
    return map.rangeOf(node);
  }

  /// Where each character of the text node [node] comes from.
  CharacterOffsets offsetsOf(int node) => _offsets[node] ??= _align(node);

  CharacterOffsets _align(int node) {
    final shown = arena.textOf(node);
    final range = rangeOf(node);
    if (range == null) return CharacterOffsets.span(0, 0);
    final (start, end) = range;
    final raw = text.substring(start, end);
    final offsets = switch (raw == shown) {
      true => CharacterOffsets.span(shown.length, start),
      false => CharacterOffsets.align(shown, raw, start),
    };
    // A text that starts with an escaped mark leaves its backslash out of
    // its range: the escape is the character's.
    if (shown.isNotEmpty && _escapedBefore(start)) {
      offsets.ranges[0] = start - 1;
    }
    return offsets;
  }

  bool _escapedBefore(int start) {
    var slashes = 0;
    while (start - slashes - 1 >= 0 &&
        text.codeUnitAt(start - slashes - 1) == 0x5C) {
      slashes++;
    }
    final unit = switch (start < text.length) {
      true => text.codeUnitAt(start),
      false => 0,
    };
    final punctuation =
        (unit >= 0x21 && unit <= 0x2F) ||
        (unit >= 0x3A && unit <= 0x40) ||
        (unit >= 0x5B && unit <= 0x60) ||
        (unit >= 0x7B && unit <= 0x7E);
    return slashes.isOdd && punctuation;
  }

  int parentOf(int node) => arena.parentIdx[node];

  /// The innermost leaf block [node] is in, or [noNode].
  int leafBlockOf(int node) {
    for (var cursor = node; cursor != noNode; cursor = parentOf(cursor)) {
      if (isLeafBlock(cursor)) return cursor;
      if (isContainer(cursor)) return noNode;
    }
    return noNode;
  }

  /// The innermost block element [node] is in, leaf or not.
  int blockOf(int node) {
    for (var cursor = node; cursor != noNode; cursor = parentOf(cursor)) {
      if (isElement(cursor) && isBlock(cursor)) return cursor;
    }
    return noNode;
  }

  /// The nodes in [block]'s own text, in order, without what blocks inside
  /// it hold.
  Iterable<int> inlineNodes(int block) sync* {
    final pending = <int>[];
    var child = arena.lastChildIdx[block];
    while (child != noNode) {
      pending.add(child);
      child = arena.prevSiblingIdx[child];
    }
    while (pending.isNotEmpty) {
      final node = pending.removeLast();
      if (isElement(node) && isBlock(node)) continue;
      yield node;
      if (!isElement(node)) continue;
      var inner = arena.lastChildIdx[node];
      while (inner != noNode) {
        pending.add(inner);
        inner = arena.prevSiblingIdx[inner];
      }
    }
  }

  /// The text nodes of [block]'s own text made from the Markdown.
  List<int> textsOf(int block) => [
    for (final node in inlineNodes(block))
      if (isMappedText(node) && arena.textOf(node).isNotEmpty) node,
  ];

  /// The Markdown of the task box [input] stands for, `[ ]` and the space
  /// after it, or `null` when it is not a task list item's box.
  (int, int)? taskBoxOf(int input) {
    if (!isElement(input) || tagOf(input) != Atoms.input) return null;
    final item = parentOf(input);
    if (item == noNode || tagOf(item) != Atoms.li) return null;
    final start = rangeOf(item)?.$1;
    if (start == null) return null;
    final marker = ListMarker.read(text, start);
    if (marker == null || !marker.isTask) return null;
    final boxEnd = marker.taskStart + 3;
    final spaced = boxEnd < text.length && text.codeUnitAt(boxEnd) == 0x20;
    return (
      marker.taskStart,
      switch (spaced) {
        true => boxEnd + 1,
        false => boxEnd,
      },
    );
  }

  /// The Markdown of [element] when it shows as one thing in the text, as
  /// a picture, a task box, a line break or a host's mark does, or `null`.
  (int, int)? atomRangeOf(int element) {
    if (!isElement(element)) return null;
    if (tagOf(element) == Atoms.input) return taskBoxOf(element);
    final opaque =
        isMapped(element) && !isInlineMarkup(element) && !isBlock(element);
    if (!opaque) return null;
    for (final inner in inlineNodes(element)) {
      if (inner != element && isMappedText(inner)) return null;
    }
    final range = rangeOf(element);
    if (range == null || range.$2 <= range.$1) return null;
    return range;
  }

  /// Where [block]'s own text starts and ends in the Markdown, marks
  /// around it included, or `null` when it has none.
  (int, int)? inlineRange(int block) {
    int? start;
    int? end;
    for (final node in inlineNodes(block)) {
      final range = rangeOf(node);
      if (range == null) continue;
      final (from, to) = range;
      if (from == to) continue;
      if (start == null || from < start) start = from;
      if (end == null || to > end) end = to;
    }
    if (start == null || end == null) return null;
    return (start, end);
  }

  /// The blocks of the document in order.
  Iterable<int> blocksInOrder() sync* {
    for (var node = 0; node < arena.length; node++) {
      if (isMapped(node) && isBlock(node)) yield node;
    }
  }

  /// The leaf blocks and rules in document order, as text reads.
  List<int> leavesInOrder() {
    final leaves = <int>[];
    final pending = <int>[0];
    while (pending.isNotEmpty) {
      final node = pending.removeLast();
      final leafLike =
          isMapped(node) &&
          (isLeafBlock(node) || (isElement(node) && tagOf(node) == Atoms.hr));
      if (leafLike) leaves.add(node);
      // The document node is a node of its own kind, not an element.
      if (!isElement(node) && node != 0) continue;
      final children = <int>[];
      var child = arena.firstChildIdx[node];
      while (child != noNode) {
        if (isElement(child)) children.add(child);
        child = arena.nextSiblingIdx[child];
      }
      pending.addAll(children.reversed);
    }
    return leaves;
  }

  /// The innermost leaf block whose Markdown holds [offset], or [noNode].
  int leafBlockAt(int offset) {
    final block = map.blockAt(offset);
    if (block == noNode) return noNode;
    if (isLeafBlock(block)) return block;
    return noNode;
  }

  /// Whether [ancestor] holds [node].
  bool holds(int ancestor, int node) {
    for (var cursor = node; cursor != noNode; cursor = parentOf(cursor)) {
      if (cursor == ancestor) return true;
    }
    return false;
  }

  /// The outermost link [node] is in below [block], or [noNode].
  int linkAround(int node, int block) {
    var found = noNode;
    for (
      var cursor = node;
      cursor != noNode && cursor != block;
      cursor = parentOf(cursor)
    ) {
      if (isLink(cursor)) found = cursor;
    }
    return found;
  }

  /// The inline markup elements [node] is in below [block], innermost
  /// first.
  List<int> markupAround(int node, int block) => [
    for (
      var cursor = parentOf(node);
      cursor != noNode && cursor != block;
      cursor = parentOf(cursor)
    )
      if (isInlineMarkup(cursor) && isMapped(cursor)) cursor,
  ];

  // Lines.

  int lineStart(int offset) {
    var cursor = offset.clamp(0, text.length);
    while (cursor > 0) {
      final unit = text.codeUnitAt(cursor - 1);
      if (unit == 0x0A || unit == 0x0D) break;
      cursor--;
    }
    return cursor;
  }

  int lineEnd(int offset) {
    var cursor = offset.clamp(0, text.length);
    while (cursor < text.length) {
      final unit = text.codeUnitAt(cursor);
      if (unit == 0x0A || unit == 0x0D) break;
      cursor++;
    }
    return cursor;
  }

  /// The offset after the line ending at [offset], or the text's end.
  int nextLineStart(int offset) {
    final end = lineEnd(offset);
    if (end >= text.length) return text.length;
    final crlf =
        text.codeUnitAt(end) == 0x0D &&
        end + 1 < text.length &&
        text.codeUnitAt(end + 1) == 0x0A;
    return end +
        switch (crlf) {
          true => 2,
          false => 1,
        };
  }

  /// Whether the line at [lineStart] holds only spaces, tabs and quote
  /// marks: it shows nothing.
  bool showsNothing(int lineStart) {
    for (var cursor = lineStart; cursor < text.length; cursor++) {
      final unit = text.codeUnitAt(cursor);
      if (unit == 0x0A || unit == 0x0D) return true;
      if (unit != 0x20 && unit != 0x09 && unit != 0x3E) return false;
    }
    return true;
  }
}
