import 'dart:math';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

/// The walk as the recursive generator did it, to compare with.
List<int> reference(DocumentArena arena, int node) {
  final out = <int>[];
  void visit(int parent) {
    var child = arena.firstChildIdx[parent];
    while (child != DocumentArena.noNode) {
      out.add(child);
      visit(child);
      child = arena.nextSiblingIdx[child];
    }
  }

  visit(node);
  return out;
}

void main() {
  group('DescendantWalk', () {
    test('matches a recursive walk of a random tree edited by script', () {
      final random = Random(7);
      final arena = DocumentArena(AtomTable());
      final root = arena.openNode(tag: Atoms.document);
      final open = [root];
      for (var step = 0; step < 3000; step++) {
        final parent = open[random.nextInt(open.length)];
        final node = arena.createElement(Atoms.div);
        arena.appendChild(parent, node);
        open.add(node);
      }
      for (var step = 0; step < 300; step++) {
        final node = open[1 + random.nextInt(open.length - 1)];
        final reference = open[1 + random.nextInt(open.length - 1)];
        final isAncestor = arena.isInside(reference, node) || reference == node;
        if (isAncestor) continue;
        final parent = arena.parentIdx[reference];
        if (parent == DocumentArena.noNode) continue;
        arena.insertBefore(parent, node, reference);
      }
      expect(arena.descendants(root).toList(), reference(arena, root));
      for (final node in open.take(50)) {
        expect(arena.descendants(node).toList(), reference(arena, node));
      }
    });

    test('a leaf and an empty document have no descendants', () {
      final arena = DocumentArena(AtomTable());
      final root = arena.openNode(tag: Atoms.document);
      expect(arena.descendants(root), isEmpty);
      final leaf = arena.createElement(Atoms.span);
      arena.appendChild(root, leaf);
      expect(arena.descendants(leaf), isEmpty);
      expect(arena.descendants(root).toList(), [leaf]);
    });

    test('walks 4000 levels and 30,000 nodes quickly', () {
      final arena = DocumentArena(AtomTable());
      final root = arena.openNode(tag: Atoms.document);
      var parent = root;
      for (var level = 0; level < 4000; level++) {
        final node = arena.createElement(Atoms.div);
        arena.appendChild(parent, node);
        parent = node;
      }
      var best = double.infinity;
      for (var run = 0; run < 5; run++) {
        final watch = Stopwatch()..start();
        var count = 0;
        for (final _ in arena.descendants(root)) {
          count++;
        }
        best = min(best, watch.elapsedMicroseconds / 1000);
        expect(count, 4000);
      }
      expect(best, lessThan(10));
      final bushy = DocumentArena(AtomTable());
      final top = bushy.openNode(tag: Atoms.document);
      void grow(int node, int depth) {
        if (depth == 0) return;
        for (var branch = 0; branch < 3; branch++) {
          final child = bushy.createElement(Atoms.div);
          bushy.appendChild(node, child);
          grow(child, depth - 1);
        }
      }

      grow(top, 9);
      var fastest = double.infinity;
      for (var run = 0; run < 5; run++) {
        final watch = Stopwatch()..start();
        expect(bushy.descendants(top).length, 29523);
        fastest = min(fastest, watch.elapsedMicroseconds / 1000);
      }
      // The recursive generator took 1.7 ms here, this walk 0.2 ms.
      expect(fastest, lessThan(1.5));
    });
  });
}
