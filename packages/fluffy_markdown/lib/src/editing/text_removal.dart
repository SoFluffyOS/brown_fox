import 'package:fluffy_markdown/src/editing/edit_list.dart';
import 'package:fluffy_markdown/src/editing/markdown_tree.dart';

/// Takes text out of the Markdown and leaves the marks around it: deleting
/// `ord` of `*word*` gives `*w*`. Emphasis, a link or code whose text all
/// goes goes with its marks, unless it holds the place text is put in
/// instead; a picture or a break between goes too.
final class TextRemoval {
  const TextRemoval(this.tree);

  final MarkdownTree tree;

  /// Removes from [block]'s own text the characters from [start] to [end],
  /// keeping the marks of what holds [keep] even when its text all goes.
  void remove(EditList edits, int block, int start, int end, {int? keep}) {
    final texts = tree.textsOf(block);
    final emptied = <int>{};
    for (var index = 0; index < texts.length; index++) {
      final node = texts[index];
      final offsets = tree.offsetsOf(node);
      var all = offsets.length > 0;
      int? runStart;
      var runEnd = 0;
      for (var char = 0; char < offsets.length; char++) {
        final from = offsets.startOf(char);
        final to = offsets.endOf(char);
        final inside = from >= start && to <= end && to > from;
        if (!inside) {
          all = false;
          if (runStart != null) edits.delete(runStart, runEnd);
          runStart = null;
          continue;
        }
        // What the text skips between two characters that both go, such
        // as a quote's marks between two lines, goes with them.
        runStart ??= from;
        runEnd = to;
        final nextGoes =
            char + 1 < offsets.length &&
            offsets.startOf(char + 1) <= end &&
            offsets.startOf(char + 1) >= start;
        if (nextGoes) runEnd = offsets.startOf(char + 1);
      }
      if (runStart != null) edits.delete(runStart, runEnd);
      if (all) emptied.add(node);
      _joinSiblings(edits, texts, index, start, end);
    }
    _removeEmptied(edits, block, emptied, start, end, keep);
  }

  /// Removes the Markdown between the text node at [index] and the next
  /// when both are siblings whose touching characters go: the Markdown
  /// between is a container's, such as the `> ` of a quote's next line.
  void _joinSiblings(
    EditList edits,
    List<int> texts,
    int index,
    int start,
    int end,
  ) {
    if (index + 1 >= texts.length) return;
    final node = texts[index];
    final next = texts[index + 1];
    if (tree.arena.nextSiblingIdx[node] != next) return;
    final before = tree.offsetsOf(node);
    final after = tree.offsetsOf(next);
    if (before.length == 0 || after.length == 0) return;
    final gapStart = before.endOf(before.length - 1);
    final gapEnd = after.startOf(0);
    final bothGo =
        before.startOf(before.length - 1) >= start &&
        gapStart <= end &&
        gapEnd >= start &&
        after.endOf(0) <= end;
    if (bothGo) edits.delete(gapStart, gapEnd);
  }

  void _removeEmptied(
    EditList edits,
    int block,
    Set<int> emptied,
    int start,
    int end,
    int? keep,
  ) {
    final arena = tree.arena;
    final removed = <int>[];
    for (final node in tree.inlineNodes(block)) {
      if (!tree.isElement(node)) continue;
      if (removed.any((outer) => tree.holds(outer, node))) continue;
      if (tree.taskBoxOf(node) case (final from, final to)) {
        if (from >= start && to <= end) edits.delete(from, to);
        continue;
      }
      final range = tree.rangeOf(node);
      if (range == null) continue;
      final (from, to) = range;
      final holdsKeep = keep != null && from < keep && keep < to;
      if (holdsKeep) continue;
      if (tree.isInlineMarkup(node)) {
        final texts = [
          for (final inner in tree.inlineNodes(node))
            if (tree.isMappedText(inner) && arena.textOf(inner).isNotEmpty)
              inner,
        ];
        final allGo = texts.isNotEmpty && texts.every(emptied.contains);
        if (!allGo) continue;
        removed.add(node);
        edits.delete(from, to);
        continue;
      }
      final hasText = arena.firstChildIdx[node] != MarkdownTree.noNode;
      final within = from >= start && to <= end && to > from;
      if (!hasText && within) edits.delete(from, to);
    }
  }
}
