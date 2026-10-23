import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

void main() {
  group('FenwickTree', () {
    test('prefix sums follow appended values', () {
      final tree = FenwickTree(2);
      for (final height in [10.0, 20.0, 30.0, 40.0, 50.0]) {
        tree.add(height);
      }
      expect(tree.length, 5);
      expect(tree.prefixSum(0), 0);
      expect(tree.prefixSum(3), 60);
      expect(tree.total, 150);
    });

    test('set updates later prefixes by the delta', () {
      final tree = FenwickTree();
      for (var index = 0; index < 8; index++) {
        tree.add(10);
      }
      tree.set(2, 25);
      expect(tree[2], 25);
      expect(tree.prefixSum(2), 20);
      expect(tree.prefixSum(3), 45);
      expect(tree.total, 95);
    });

    test('indexAt finds the block under a scroll offset', () {
      final tree = FenwickTree();
      for (final height in [100.0, 50.0, 200.0, 25.0]) {
        tree.add(height);
      }
      expect(tree.indexAt(-5), 0);
      expect(tree.indexAt(0), 0);
      expect(tree.indexAt(99.9), 0);
      expect(tree.indexAt(100), 1);
      expect(tree.indexAt(149), 1);
      expect(tree.indexAt(150), 2);
      expect(tree.indexAt(349), 2);
      expect(tree.indexAt(350), 3);
      expect(tree.indexAt(10000), 3);
    });

    test('indexAt agrees with a linear scan on random heights', () {
      final tree = FenwickTree(4);
      final heights = <double>[];
      for (var index = 0; index < 300; index++) {
        final height = ((index * 37) % 91 + 1).toDouble();
        heights.add(height);
        tree.add(height);
      }
      for (var offset = 0.0; offset < tree.total; offset += 17.5) {
        var running = 0.0;
        var expected = heights.length - 1;
        for (var index = 0; index < heights.length; index++) {
          running += heights[index];
          if (running > offset) {
            expected = index;
            break;
          }
        }
        expect(tree.indexAt(offset), expected, reason: 'offset $offset');
      }
    });

    test('empty tree has no index', () {
      expect(FenwickTree().indexAt(10), -1);
    });
  });
}
