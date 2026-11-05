import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

/// `<body><p id=a class=x>ab</p><ul id=a><li class=y>c</li></ul></body>`
/// built as the parser builds it, over the source `ab c x y a`.
({DocumentArena arena, int body, int p, int text, int ul, int li}) _page() {
  final arena = DocumentArena(AtomTable(), capacity: 4);
  final buffer = arena.registerSource(const StringSourceText('ab c x y a'));
  final root = arena.openNode(tag: Atoms.document);
  final body = arena.openNode(tag: Atoms.body, parent: root);
  final p = arena.openNode(tag: Atoms.p, parent: body);
  arena
    ..addAttribute(p, name: Atoms.idAttr, buffer: buffer, start: 9, length: 1)
    ..addAttribute(
      p,
      name: Atoms.classAttr,
      buffer: buffer,
      start: 5,
      length: 1,
    );
  final text = arena.addLeaf(
    tag: Atoms.text,
    parent: p,
    buffer: buffer,
    start: 0,
    length: 2,
  );
  arena
    ..closeNode(text)
    ..closeNode(p);
  final ul = arena.openNode(tag: Atoms.ul, parent: body);
  arena.addAttribute(
    ul,
    name: Atoms.idAttr,
    buffer: buffer,
    start: 9,
    length: 1,
  );
  final li = arena.openNode(tag: Atoms.li, parent: ul);
  arena
    ..addAttribute(
      li,
      name: Atoms.classAttr,
      buffer: buffer,
      start: 7,
      length: 1,
    )
    ..closeNode(li)
    ..closeNode(ul)
    ..closeNode(body)
    ..closeNode(root);
  return (arena: arena, body: body, p: p, text: text, ul: ul, li: li);
}

void main() {
  test('drops the trailing subtrees and keeps the tree linear', () {
    final (:arena, :body, :p, :text, :ul, :li) = _page();
    final attrs = arena.attrCount;
    final classes = arena.classPoolLength;
    expect(arena.canTruncate(ul), isTrue);
    arena.truncate(ul);
    expect(arena.length, ul);
    expect(arena.isLinear, isTrue);
    expect(arena.lastChildIdx[body], p);
    expect(arena.nextSiblingIdx[p], DocumentArena.noNode);
    expect(arena.subtreeSize[body], ul - body);
    expect(arena.subtreeSize[0], ul);
    expect(arena.descendants(0).toList(), [body, p, text]);
    expect(arena.attrCount, attrs - 2);
    expect(arena.classPoolLength, classes - 1);
    expect(arena.classAtoms(p), [arena.atoms.intern('x')]);
    expect(li, greaterThan(ul));
  });

  test('a dropped first child leaves its parent empty', () {
    final (:arena, :body, :p, text: _, ul: _, li: _) = _page();
    arena.truncate(p);
    expect(arena.firstChildIdx[body], DocumentArena.noNode);
    expect(arena.lastChildIdx[body], DocumentArena.noNode);
    expect(arena.subtreeSize[body], 1);
  });

  test('cutting inside a subtree trims every ancestor', () {
    final (:arena, :body, p: _, text: _, :ul, :li) = _page();
    arena.truncate(li);
    expect(arena.lastChildIdx[ul], DocumentArena.noNode);
    expect(arena.lastChildIdx[body], ul);
    expect(arena.subtreeSize[ul], 1);
    expect(arena.subtreeSize[body], li - body);
  });

  test('an id a dropped element took goes back to the kept one', () {
    final (:arena, body: _, :p, text: _, :ul, li: _) = _page();
    final id = arena.atoms.intern('a');
    expect(arena.elementById(id), p);
    arena.truncate(ul);
    expect(arena.elementById(id), p);
    expect(arena.idIndex[id], p);
  });

  test('nodes appended after a cut take the dropped indices', () {
    final (:arena, :body, :p, text: _, :ul, li: _) = _page();
    arena.truncate(ul);
    final div = arena.openNode(tag: Atoms.div, parent: body);
    arena.closeNode(div);
    arena.closeNode(body);
    expect(div, ul);
    expect(arena.nextSiblingIdx[p], div);
    expect(arena.subtreeSize[body], div + 1 - body);
    expect(arena.dirtyFlags[div], DirtyFlags.all);
    expect(arena.classCount[div], 0);
  });

  test('is refused once script or style made nodes out of order', () {
    final (:arena, :body, p: _, text: _, :ul, li: _) = _page();
    arena.appendChild(body, arena.createElement(Atoms.div));
    expect(arena.canTruncate(ul), isFalse);
  });

  test('a new source stands in for the old one', () {
    final (:arena, body: _, p: _, :text, ul: _, li: _) = _page();
    arena.replaceSource(0, const StringSourceText('ab c x y a and more'));
    expect(arena.textOf(text), 'ab');
    expect(arena.sourceOf(0)?.length, 19);
  });
}
