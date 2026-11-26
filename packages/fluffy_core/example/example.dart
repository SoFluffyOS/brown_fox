// ignore_for_file: avoid_print

import 'package:fluffy_core/fluffy_core.dart';

/// Builds a small tree in a [DocumentArena] and reads it back: a node is an
/// `int` index into the arena's lanes, names are atoms.
void main() {
  final atoms = AtomTable();
  final arena = DocumentArena(atoms);

  final list = arena.createElement(atoms.intern('ul'));
  for (final label in ['one', 'two', 'three']) {
    final item = arena.createElement(atoms.intern('li'));
    arena.setAttribute(item, atoms.intern('class'), 'item');
    arena.appendChild(item, arena.createTextNode(label));
    arena.appendChild(list, item);
  }

  print(arena.textContent(list)); // onetwothree
  for (final node in arena.descendants(list)) {
    if (arena.tagAtom[node] != atoms.intern('li')) continue;
    print(
      '${arena.textContent(node)}: ${arena.attribute(node, atoms.intern('class'))}',
    );
  }

  // A Fenwick tree keeps prefix sums, such as the heights of blocks, cheap to
  // update and to search.
  final heights = FenwickTree()
    ..add(20)
    ..add(40)
    ..add(30);
  print(heights.prefixSum(2)); // 60.0
  print(heights.indexAt(65)); // 2, the block that holds offset 65
}
