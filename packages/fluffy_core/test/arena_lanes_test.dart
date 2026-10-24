import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

/// `<div id="a" class="x y">hi</div>` built by hand, as the parser would.
DocumentArena _sample(AtomTable atoms) {
  final arena = DocumentArena(atoms, capacity: 4);
  final source = arena.registerSource(
    const StringSourceText('a x y hi'),
  );
  final root = arena.openNode(tag: Atoms.document);
  final div = arena.openNode(tag: Atoms.div, parent: root);
  arena
    ..addAttribute(div, name: Atoms.idAttr, buffer: source, start: 0, length: 1)
    ..addAttribute(
      div,
      name: Atoms.classAttr,
      buffer: source,
      start: 2,
      length: 3,
    )
    ..addLeaf(tag: Atoms.text, parent: div, buffer: source, start: 6, length: 2)
    ..closeNode(div)
    ..closeNode(root);
  return arena;
}

void main() {
  test('lanes moved to another arena keep the tree, attributes and ids', () {
    final atoms = AtomTable();
    final lanes = _sample(atoms).exportLanes();
    final adopted = DocumentArena(atoms)
      ..registerSource(const StringSourceText('a x y hi'))
      ..adoptLanes(lanes);
    expect(adopted.length, 3);
    expect(adopted.subtreeSize[0], 3);
    expect(adopted.textContent(0), 'hi');
    expect(adopted.elementById(atoms.intern('a')), 1);
    expect(adopted.hasClass(1, atoms.intern('y')), isTrue);
    expect(adopted.inlineStyleId[1], -1);
    expect(adopted.dirtyFlags[2], DirtyFlags.all);
    final added = adopted.createElement(Atoms.span);
    adopted.appendChild(0, added);
    expect(adopted.lastChildIdx[0], added);
  });

  test('remapped atoms name the same things in the adopting table', () {
    final worker = AtomTable();
    final lanes = _sample(worker).exportLanes();
    final local = AtomTable()..intern('unrelated');
    final from = Atoms.seed.length;
    final names = worker.namesFrom(from);
    final map = Int32List.fromList([
      for (final name in names) local.intern(name),
    ]);
    lanes.remapAtoms(from, map);
    final adopted = DocumentArena(local)
      ..registerSource(const StringSourceText('a x y hi'))
      ..adoptLanes(lanes);
    expect(adopted.elementById(local.intern('a')), 1);
    expect(adopted.hasClass(1, local.intern('x')), isTrue);
  });

  test('a document without attributes adopts and can take some later', () {
    final atoms = AtomTable();
    final arena = DocumentArena(atoms, capacity: 2);
    arena.closeNode(arena.openNode(tag: Atoms.document));
    final adopted = DocumentArena(atoms)..adoptLanes(arena.exportLanes());
    final div = adopted.createElement(Atoms.div);
    adopted.setAttribute(div, Atoms.classAttr, 'late');
    expect(adopted.attribute(div, Atoms.classAttr), 'late');
  });
}
