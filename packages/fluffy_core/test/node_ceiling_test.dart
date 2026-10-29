import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

DocumentArena arenaWithRoot() {
  final arena = DocumentArena(AtomTable(), capacity: 4);
  arena.registerSource(const StringSourceText(''));
  arena.openNode(tag: Atoms.document);
  return arena;
}

void main() {
  group('node ceiling', () {
    test('stops script that creates nodes without end', () {
      final arena = arenaWithRoot()..nodeCeiling = 10;
      var created = 0;
      expect(() {
        // Bounded by the test itself: it ends however the ceiling acts.
        for (var turn = 0; turn < 1000; turn++) {
          arena.createElement(Atoms.div);
          created++;
        }
      }, throwsA(isA<BudgetExceeded>()));
      expect(created, 9);
      expect(arena.length, 10);
    });

    test('names what ran out and its limit', () {
      final arena = arenaWithRoot()..nodeCeiling = 2;
      arena.createTextNode('a');
      final error = switch (() {
        try {
          arena.createComment('b');
        } on BudgetExceeded catch (exceeded) {
          return exceeded;
        }
        return null;
      }()) {
        final BudgetExceeded exceeded => exceeded,
        null => fail('no budget error'),
      };
      expect(error.budget, 'DOM nodes');
      expect(error.limit, 2);
      expect(error.message, contains('DOM nodes'));
    });

    test('stops a parse that adds nodes under the ceiling too', () {
      final arena = arenaWithRoot()..nodeCeiling = 3;
      arena.openNode(tag: Atoms.div);
      arena.openNode(tag: Atoms.div);
      expect(
        () => arena.openNode(tag: Atoms.div),
        throwsA(isA<BudgetExceeded>()),
      );
      expect(() => arena.reserveNodes(5), throwsA(isA<BudgetExceeded>()));
    });

    test('lets generated boxes through, for a style pass is no script', () {
      final arena = arenaWithRoot();
      final element = arena.createElement(Atoms.div);
      arena.nodeCeiling = arena.length;
      final box = arena.createPseudo(element, before: true, text: 'x');
      expect(box, greaterThan(element));
    });

    test('is lifted by default', () {
      final arena = arenaWithRoot();
      expect(arena.nodeCeiling, DocumentArena.noCeiling);
      for (var turn = 0; turn < 100; turn++) {
        arena.createElement(Atoms.div);
      }
      expect(arena.length, 101);
    });
  });
}
