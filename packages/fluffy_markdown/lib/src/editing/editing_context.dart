import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_markdown/src/editing/container_prefix.dart';
import 'package:fluffy_markdown/src/editing/edit_list.dart';
import 'package:fluffy_markdown/src/editing/markdown_carets.dart';
import 'package:fluffy_markdown/src/editing/markdown_tree.dart';
import 'package:fluffy_markdown/src/editing/text_removal.dart';

/// What the edits of one Markdown document share: its tree, carets,
/// container prefixes and how text is taken out.
final class EditingContext {
  EditingContext(this.tree)
    : carets = MarkdownCarets(tree),
      prefixes = ContainerPrefix(tree),
      removal = TextRemoval(tree);

  final MarkdownTree tree;
  final MarkdownCarets carets;
  final ContainerPrefix prefixes;
  final TextRemoval removal;

  String get text => tree.text;

  static const int noNode = MarkdownTree.noNode;

  /// The leaf block a caret at [offset] stands in: the one whose Markdown
  /// holds it, or the empty one it shows in.
  int blockAt(int offset) => tree.leafBlockAt(offset);

  /// Removes the text from [start] to [end], marks kept, across blocks too:
  /// the block the removal ends in joins the one it starts in.
  void removeRange(EditList edits, int start, int end, {int? keep}) {
    if (end <= start) return;
    final first = _blockOfCharacter(start, after: true);
    final last = _blockOfCharacter(end, after: false);
    if (first == noNode || last == noNode) {
      edits.delete(start, end);
      return;
    }
    if (first == last) {
      removal.remove(edits, first, start, end, keep: keep);
      return;
    }
    final firstEnd = carets.contentEnd(first);
    final lastStart = carets.contentStart(last);
    removal.remove(edits, first, start, firstEnd, keep: keep);
    if (lastStart > firstEnd) edits.delete(firstEnd, lastStart);
    removal.remove(edits, last, lastStart, end);
  }

  /// The leaf block of the character after [offset], or before it.
  int _blockOfCharacter(int offset, {required bool after}) {
    final probe = switch (after) {
      true => offset,
      false => (offset - 1).clamp(0, text.length),
    };
    final block = tree.leafBlockAt(probe);
    if (block != noNode) return block;
    return tree.leafBlockAt(offset);
  }

  /// [inserted] with each line after the first starting with the prefix of
  /// the containers around [offset], so it stays in them.
  String continued(String inserted, int offset) {
    final normalized = inserted.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    if (!normalized.contains('\n')) return normalized;
    final block = blockAt(offset);
    final holder = switch (block) {
      noNode => tree.map.nodeAt(offset),
      _ => block,
    };
    final prefix = prefixes.within(holder);
    if (prefix.isEmpty) return normalized;
    return normalized.replaceAll('\n', '\n$prefix');
  }

  /// Whether [block] is a cell of a table.
  bool isCell(int block) =>
      tree.tagOf(block) == Atoms.td || tree.tagOf(block) == Atoms.th;

  bool isCode(int block) => tree.tagOf(block) == Atoms.pre;

  bool isItem(int block) => tree.tagOf(block) == Atoms.li;

  /// The list item whose first block [block] is: the item itself when its
  /// text is its own, or the item a paragraph opens.
  int itemOpenedBy(int block) {
    if (isItem(block)) return block;
    final parent = tree.parentOf(block);
    if (parent == noNode || !isItem(parent)) return noNode;
    if (_firstElementChild(parent) != block) return noNode;
    final hasOwnText = tree.textsOf(parent).isNotEmpty;
    if (hasOwnText) return noNode;
    return parent;
  }

  int _firstElementChild(int node) {
    var child = tree.arena.firstChildIdx[node];
    while (child != noNode) {
      if (tree.isElement(child) && tree.isMapped(child)) return child;
      child = tree.arena.nextSiblingIdx[child];
    }
    return noNode;
  }

  /// Whether [block] is the first block of a quote.
  bool opensQuote(int block) {
    final parent = tree.parentOf(block);
    if (parent == noNode || tree.tagOf(parent) != Atoms.blockquote) {
      return false;
    }
    return _firstElementChild(parent) == block;
  }

  /// The leaf before [block] as the document reads, or [noNode].
  int leafBefore(int block) {
    final leaves = tree.leavesInOrder();
    final at = leaves.indexOf(block);
    if (at <= 0) return noNode;
    return leaves[at - 1];
  }

  /// The leaf after [block], not one inside it, or [noNode].
  int leafAfter(int block) {
    final leaves = tree.leavesInOrder();
    final at = leaves.indexOf(block);
    if (at < 0 || at + 1 >= leaves.length) return noNode;
    return leaves[at + 1];
  }

  /// The previous and next items of [item] in its list.
  int siblingItem(int item, {required bool after}) {
    var sibling = switch (after) {
      true => tree.arena.nextSiblingIdx[item],
      false => tree.arena.prevSiblingIdx[item],
    };
    while (sibling != noNode && !isItem(sibling)) {
      sibling = switch (after) {
        true => tree.arena.nextSiblingIdx[sibling],
        false => tree.arena.prevSiblingIdx[sibling],
      };
    }
    return sibling;
  }

  /// The line starts from the line of [start] to the one [end] is on.
  List<int> lineStarts(int start, int end) {
    final starts = <int>[];
    var line = tree.lineStart(start);
    while (true) {
      starts.add(line);
      final next = tree.nextLineStart(line);
      if (next <= line || next >= end || next >= text.length) break;
      line = next;
    }
    return starts;
  }
}
