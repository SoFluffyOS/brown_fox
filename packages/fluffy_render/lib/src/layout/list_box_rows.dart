import 'package:fluffy_core/fluffy_core.dart';

/// The rows of a select shown as a list box, as Chrome lists them: each
/// option among its children a row, and each optgroup a row for its label
/// followed by a row for each option in it.
final class ListBoxRows {
  const ListBoxRows._();

  /// The nodes of the rows of [select], in order: an option, or an
  /// optgroup for its label row.
  static List<int> of(DocumentArena arena, int select) {
    final rows = <int>[];
    var child = arena.flatFirstChild(select);
    while (child != DocumentArena.noNode) {
      final tag = arena.tagAtom[child];
      if (tag == Atoms.option) {
        rows.add(child);
      } else if (tag == Atoms.optgroup) {
        rows.add(child);
        var option = arena.flatFirstChild(child);
        while (option != DocumentArena.noNode) {
          if (arena.tagAtom[option] == Atoms.option) rows.add(option);
          option = arena.flatNextSibling(option);
        }
      }
      child = arena.flatNextSibling(child);
    }
    return rows;
  }

  /// The select whose rows the option or optgroup [node] is in: its
  /// parent, or for an option in an optgroup the optgroup's parent;
  /// [DocumentArena.noNode] when it is in none.
  static int selectOf(DocumentArena arena, int node) {
    var parent = arena.flatParent(node);
    final inGroup =
        arena.tagAtom[node] == Atoms.option &&
        parent != DocumentArena.noNode &&
        arena.tagAtom[parent] == Atoms.optgroup;
    if (inGroup) parent = arena.flatParent(parent);
    if (parent == DocumentArena.noNode) return DocumentArena.noNode;
    return switch (arena.tagAtom[parent] == Atoms.select) {
      true => parent,
      false => DocumentArena.noNode,
    };
  }

  /// The first row of [node] among [rows] and how many rows it covers: one
  /// for an option, its label and its options for an optgroup; `null` when
  /// it has no row.
  static (int, int)? span(DocumentArena arena, List<int> rows, int node) {
    final first = rows.indexOf(node);
    if (first < 0) return null;
    if (arena.tagAtom[node] != Atoms.optgroup) return (first, 1);
    var count = 1;
    while (first + count < rows.length &&
        arena.flatParent(rows[first + count]) == node) {
      count++;
    }
    return (first, count);
  }

  /// Whether the row [node] is an option inside an optgroup, which Chrome
  /// starts further in.
  static bool inGroup(DocumentArena arena, int node) {
    if (arena.tagAtom[node] != Atoms.option) return false;
    final parent = arena.flatParent(node);
    return parent != DocumentArena.noNode &&
        arena.tagAtom[parent] == Atoms.optgroup;
  }

  /// How much further in Chrome starts an option inside an optgroup.
  static const double groupIndent = 18;
}
