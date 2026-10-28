import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

void main() {
  test('a page notes a pointer listener once, and only for pointer events', () {
    final arena = DocumentArena(AtomTable());
    final node = arena.createElement(arena.atoms.intern('div'));
    arena.addEventListener(node, arena.atoms.intern('click'), 1);
    expect(arena.pointers.listened, isFalse);
    arena.addEventListener(node, arena.atoms.intern('pointerdown'), 2);
    expect(arena.pointers.listened, isTrue);
  });

  test('gotpointercapture and lostpointercapture count as listeners', () {
    final pointers = PointerRegistry()..noteListener('lostpointercapture');
    expect(pointers.listened, isTrue);
  });

  test('capture is ignored while nothing is down and unknown ids fail', () {
    final pointers = PointerRegistry();
    expect(pointers.requestCapture(99, 5), isFalse);
    expect(pointers.requestCapture(1, 5), isTrue);
    expect(pointers.pendingOf(1), -1);
    pointers.setDown(1, down: true);
    pointers.requestCapture(1, 5);
    expect(pointers.pendingOf(1), 5);
    expect(pointers.captureOf(1), -1);
  });

  test('settling reports what lost and what gained the capture', () {
    final pointers = PointerRegistry()
      ..activate(2, PointerKind.touch, down: true)
      ..captureImplicitly(2, 7);
    expect(pointers.settle(2), (lost: -1, gained: 7));
    expect(pointers.settle(2), isNull);
    pointers.requestCapture(2, 9);
    expect(pointers.settle(2), (lost: 7, gained: 9));
    pointers.release(2, 9);
    pointers.releaseAll(2);
    expect(pointers.settle(2), (lost: 9, gained: -1));
  });

  test('touch and raw update listeners are noted apart from pointer ones', () {
    final pointers = PointerRegistry();
    expect(pointers.touchListened, isFalse);
    pointers.noteListener('touchmove');
    expect(pointers.touchListened, isTrue);
    expect(pointers.listened, isFalse);
    expect(pointers.rawListened, isFalse);
    pointers.noteListener('pointerrawupdate');
    expect(pointers.rawListened, isTrue);
    expect(pointers.listened, isTrue);
    expect(pointers.listenedToAll, isTrue);
  });
}
