import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_markdown/src/editing/list_marker.dart';
import 'package:fluffy_markdown/src/editing/markdown_tree.dart';

/// Maps carets between a Markdown document's text nodes and its Markdown.
///
/// A caret takes the form of the character before it, so text typed at the
/// end of emphasis or code goes inside it; at the start of a line, with no
/// character before it, it takes the form of the one after it. Links never
/// grow: text typed at either end of a link goes outside it.
final class MarkdownCarets {
  const MarkdownCarets(this.tree);

  final MarkdownTree tree;

  static const int _noNode = MarkdownTree.noNode;

  /// Where text typed at [offset] of [node] goes.
  int? caretOffset(int node, int offset) {
    if (node < 0 || node >= tree.arena.length) return null;
    final block = tree.leafBlockOf(node);
    if (!tree.isMappedText(node)) {
      // The line a break at the end of a paragraph shows: text typed on it
      // goes after the break.
      final previous = tree.arena.prevSiblingIdx[node];
      final afterBreak =
          previous != _noNode &&
          tree.isMapped(previous) &&
          tree.tagOf(previous) == Atoms.br;
      if (afterBreak) return tree.rangeOf(previous)?.$2;
      if (block == _noNode) return null;
      return contentStart(block);
    }
    final offsets = tree.offsetsOf(node);
    final length = offsets.length;
    if (length == 0) return tree.rangeOf(node)?.$1;
    final index = offset.clamp(0, length);
    if (index > 0) {
      final link = tree.linkAround(node, block);
      final endsLink =
          index == length && link != _noNode && _lastTextIn(link) == node;
      if (endsLink) return tree.rangeOf(link)?.$2;
      return offsets.endOf(index - 1);
    }
    final previous = _textBefore(node, block);
    if (previous != _noNode) {
      final before = tree.offsetsOf(previous);
      final link = tree.linkAround(previous, block);
      if (link != _noNode && !tree.holds(link, node)) {
        return tree.rangeOf(link)?.$2;
      }
      return before.endOf(before.length - 1);
    }
    final link = tree.linkAround(node, block);
    if (link != _noNode && _firstTextIn(link) == node) {
      return tree.rangeOf(link)?.$1;
    }
    return offsets.startOf(0);
  }

  /// The Markdown character [index] of [node] comes from, or that of the
  /// element [node] when it shows as one thing, as a picture does.
  (int, int)? characterRange(int node, int index) {
    if (tree.isElement(node)) return tree.atomRangeOf(node);
    if (!tree.isMappedText(node)) return null;
    final offsets = tree.offsetsOf(node);
    if (index < 0 || index >= offsets.length) return null;
    return (offsets.startOf(index), offsets.endOf(index));
  }

  /// The Markdown of the picture, task box, line break or host's mark a
  /// caret at [offset] stands right after, with [backward], or right
  /// before.
  (int, int)? atomNextTo(int offset, {required bool backward}) {
    final probe = switch (backward) {
      true => (offset - 1).clamp(0, tree.text.length),
      false => offset,
    };
    final block = tree.leafBlockAt(probe);
    if (block == _noNode) return null;
    final item = switch (tree.parentOf(block)) {
      final parent when parent != _noNode && tree.tagOf(parent) == Atoms.li =>
        parent,
      _ => _noNode,
    };
    for (final holder in [block, item]) {
      if (holder == _noNode) continue;
      for (final node in tree.inlineNodes(holder)) {
        final range = tree.atomRangeOf(node);
        if (range == null) continue;
        final edge = switch (backward) {
          true => range.$2,
          false => range.$1,
        };
        if (edge == offset) return range;
      }
    }
    return null;
  }

  /// Where a caret at [offset] shows.
  DocumentCaret caretAt(int offset) {
    final block = tree.leafBlockAt(offset);
    if (block == _noNode) return GapCaret(gapBefore(offset));
    if (_breakLine(block) case (final lineStart, final line)) {
      if (offset >= lineStart) return TextCaret(line, 0);
    }
    final texts = tree.textsOf(block);
    if (texts.isEmpty) return ElementCaret(block);
    var best = _noNode;
    for (final node in texts) {
      if (tree.offsetsOf(node).startOf(0) > offset) break;
      best = node;
    }
    if (best == _noNode) return TextCaret(texts.first, 0);
    final offsets = tree.offsetsOf(best);
    var index = 0;
    while (index < offsets.length && offsets.endOf(index) <= offset) {
      index++;
    }
    return TextCaret(best, index);
  }

  /// Where the empty line a line break at the end of [block] shows starts
  /// in the Markdown, and the text not from the Markdown that holds it, as
  /// a document built for editing writes them.
  (int, int)? _breakLine(int block) {
    final arena = tree.arena;
    final line = arena.lastChildIdx[block];
    if (line == _noNode || tree.isElement(line) || tree.isMapped(line)) {
      return null;
    }
    final lineBreak = arena.prevSiblingIdx[line];
    if (lineBreak == _noNode || tree.tagOf(lineBreak) != Atoms.br) return null;
    final start = tree.rangeOf(lineBreak)?.$2;
    if (start == null) return null;
    return (start, line);
  }

  /// The block a caret at [offset], in no block, stands after: the
  /// outermost that ends before it and is not around it.
  int gapBefore(int offset) {
    var found = _noNode;
    var foundEnd = -1;
    for (final block in tree.leavesInOrder()) {
      final range = tree.rangeOf(block);
      if (range == null) continue;
      final end = range.$2;
      if (end > offset) continue;
      if (end >= foundEnd) {
        found = block;
        foundEnd = end;
      }
    }
    if (found == _noNode) return _noNode;
    var outer = found;
    while (true) {
      final parent = tree.parentOf(outer);
      if (parent == _noNode) break;
      final tag = tree.tagOf(parent);
      if (tag == Atoms.body || tag == Atoms.html) break;
      final range = tree.rangeOf(parent);
      if (range == null || range.$2 >= offset) break;
      outer = parent;
    }
    return outer;
  }

  /// Where [block]'s text starts: its first character, or where its first
  /// would go when it has none, after a list item's marker or a heading's.
  int contentStart(int block) {
    final inline = tree.inlineRange(block);
    if (inline != null) return inline.$1;
    final range = tree.rangeOf(block);
    if (range == null) return 0;
    final (start, end) = range;
    if (tree.tagOf(block) == Atoms.li) {
      return _markerEnd(start, end);
    }
    if (tree.isHeading(block)) return end;
    return start;
  }

  /// Where [block]'s own text ends, its marks included, or where it would
  /// go when it has none.
  int contentEnd(int block) {
    final inline = tree.inlineRange(block);
    if (inline != null) return inline.$2;
    return contentStart(block);
  }

  int _markerEnd(int start, int end) {
    final marker = ListMarker.read(tree.text, start);
    if (marker == null) return start;
    if (!marker.isTask) return marker.end.clamp(start, end);
    return (marker.taskStart + 4).clamp(start, end);
  }

  /// The text node before [node] in [block]'s text with nothing but marks
  /// between: none past a break, a picture or a box.
  int _textBefore(int node, int block) {
    final order = tree.inlineNodes(block).toList();
    final at = order.indexOf(node);
    for (var index = at - 1; index >= 0; index--) {
      final candidate = order[index];
      if (tree.isElement(candidate)) {
        if (tree.isInlineMarkup(candidate)) continue;
        return _noNode;
      }
      if (!tree.isMappedText(candidate)) return _noNode;
      if (tree.offsetsOf(candidate).length == 0) continue;
      return candidate;
    }
    return _noNode;
  }

  int _firstTextIn(int element) {
    for (final node in tree.inlineNodes(element)) {
      if (tree.isMappedText(node) && tree.offsetsOf(node).length > 0) {
        return node;
      }
    }
    return _noNode;
  }

  int _lastTextIn(int element) {
    var last = _noNode;
    for (final node in tree.inlineNodes(element)) {
      if (tree.isMappedText(node) && tree.offsetsOf(node).length > 0) {
        last = node;
      }
    }
    return last;
  }
}
