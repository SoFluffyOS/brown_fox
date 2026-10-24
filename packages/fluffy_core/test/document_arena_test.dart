import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

DocumentArena build(String source) {
  final arena = DocumentArena(AtomTable(), capacity: 2);
  arena.registerSource(StringSourceText(source));
  return arena;
}

void main() {
  classLaneTests();
  layoutPropagationTests();
  subtreeStyleTests();
  group('DocumentArena', () {
    test('opens nodes in pre-order with subtree sizes', () {
      final arena = build('');
      final root = arena.openNode(tag: Atoms.document);
      final a = arena.openNode(tag: Atoms.div, parent: root);
      final b = arena.openNode(tag: Atoms.span, parent: a);
      arena.closeNode(b);
      final c = arena.openNode(tag: Atoms.p, parent: a);
      arena.closeNode(c);
      arena.closeNode(a);
      final d = arena.openNode(tag: Atoms.div, parent: root);
      arena.closeNode(d);
      arena.closeNode(root);

      expect(arena.length, 5);
      expect(arena.subtreeSize[root], 5);
      expect(arena.subtreeSize[a], 3);
      expect(arena.subtreeSize[b], 1);
      expect(arena.firstChildIdx[root], a);
      expect(arena.nextSiblingIdx[a], d);
      expect(arena.lastChildIdx[root], d);
      expect(arena.childCount(a), 2);
      expect(arena.descendants(root).toList(), [a, b, c, d]);
    });

    test('grows lanes past the initial capacity without losing data', () {
      final arena = build('');
      final root = arena.openNode(tag: Atoms.document);
      for (var index = 0; index < 500; index++) {
        final node = arena.openNode(
          tag: Atoms.div,
          parent: root,
          start: index,
          length: 1,
        );
        arena.closeNode(node);
      }
      expect(arena.length, 501);
      expect(arena.sourceStart[300], 299);
      expect(arena.childCount(root), 500);
    });

    test('reads attributes zero-copy and decodes entities', () {
      const source = 'a &amp; b';
      final arena = build(source);
      final root = arena.openNode(tag: Atoms.document);
      final el = arena.openNode(tag: Atoms.div, parent: root);
      arena.addAttribute(
        el,
        name: Atoms.idAttr,
        buffer: 0,
        start: 0,
        length: source.length,
      );
      expect(arena.attribute(el, Atoms.idAttr), 'a & b');
      expect(arena.elementById(arena.atoms.intern('a & b')), el);
      expect(arena.attribute(el, Atoms.classAttr), isNull);
    });

    test('script attribute edits override the source', () {
      final arena = build('x');
      final root = arena.openNode(tag: Atoms.document);
      final el = arena.openNode(tag: Atoms.div, parent: root);
      arena.addAttribute(
        el,
        name: Atoms.classAttr,
        buffer: 0,
        start: 0,
        length: 1,
      );
      arena.setAttribute(el, Atoms.classAttr, 'one two');
      expect(arena.classAtoms(el).length, 2);
      arena.setAttribute(el, Atoms.hrefAttr, '/x');
      expect(arena.attribute(el, Atoms.hrefAttr), '/x');
      arena.removeAttribute(el, Atoms.classAttr);
      expect(arena.attribute(el, Atoms.classAttr), isNull);
    });

    test('a class or id edit leaves layout to the cascade, others do not', () {
      final arena = build('');
      final root = arena.openNode(tag: Atoms.document);
      final el = arena.openNode(tag: Atoms.div, parent: root);
      arena.clearDirty();
      arena.setAttribute(el, Atoms.classAttr, 'one');
      expect(arena.dirtyFlags[el] & DirtyFlags.style, isNonZero);
      expect(arena.dirtyFlags[el] & DirtyFlags.layout, 0);
      expect(arena.dirtyFlags[root] & DirtyFlags.layout, 0);
      arena.clearDirty();
      arena.removeAttribute(el, Atoms.classAttr);
      expect(arena.dirtyFlags[el] & DirtyFlags.layout, 0);
      arena.clearDirty();
      arena.setAttribute(el, Atoms.hrefAttr, '/x');
      expect(arena.dirtyFlags[el] & DirtyFlags.layout, isNonZero);
      expect(arena.dirtyFlags[root] & DirtyFlags.layout, isNonZero);
    });

    test('appendChild, insertBefore and detach keep links consistent', () {
      final arena = build('');
      final root = arena.openNode(tag: Atoms.document);
      final a = arena.openNode(tag: Atoms.div, parent: root);
      final b = arena.createElement(Atoms.span);
      final c = arena.createElement(Atoms.p);
      arena.appendChild(root, b);
      arena.insertBefore(root, c, b);
      expect(arena.isLinear, isFalse);
      expect(arena.descendants(root).toList(), [a, c, b]);
      arena.detach(c);
      expect(arena.descendants(root).toList(), [a, b]);
      expect(arena.parentIdx[c], DocumentArena.noNode);
      arena.appendChild(a, b);
      expect(arena.descendants(root).toList(), [a, b]);
      expect(arena.parentIdx[b], a);
      arena.clearChildren(root);
      expect(arena.childCount(root), 0);
    });

    test('textContent joins descendant text and skips comments', () {
      final arena = build('Hi <3 there');
      final root = arena.openNode(tag: Atoms.document);
      final div = arena.openNode(tag: Atoms.div, parent: root);
      arena.addLeaf(
        tag: Atoms.text,
        parent: div,
        buffer: 0,
        start: 0,
        length: 3,
      );
      arena.addLeaf(
        tag: Atoms.comment,
        parent: div,
        buffer: 0,
        start: 3,
        length: 2,
      );
      final span = arena.openNode(tag: Atoms.span, parent: div);
      arena.addLeaf(
        tag: Atoms.text,
        parent: span,
        buffer: 0,
        start: 5,
        length: 6,
      );
      expect(arena.textContent(div), 'Hi  there');
    });

    test('dirty flags propagate to the pipeline mask and clear', () {
      final arena = build('');
      final root = arena.openNode(tag: Atoms.document);
      final el = arena.openNode(tag: Atoms.div, parent: root);
      arena.clearDirty();
      expect(arena.pipelineDirtyMask, DirtyFlags.clean);
      arena.markDirty(el, DirtyFlags.paint);
      expect(arena.dirtyFlags[el], DirtyFlags.paint);
      expect(arena.pipelineDirtyMask, DirtyFlags.paint);
      arena.markDirtyUp(el, DirtyFlags.layout);
      expect(arena.dirtyFlags[root] & DirtyFlags.layout, DirtyFlags.layout);
    });

    test('event listeners are stored per node and event', () {
      final arena = build('');
      final root = arena.openNode(tag: Atoms.document);
      final el = arena.openNode(tag: Atoms.button, parent: root);
      arena.addEventListener(el, Atoms.click, 7);
      arena.addEventListener(el, Atoms.click, 9);
      expect(arena.listenersOf(el, Atoms.click), [7, 9]);
      expect(arena.listenersOf(root, Atoms.click), isEmpty);
      expect(arena.stateFlags[el] & StateFlags.hasListener, isNonZero);
      arena.removeEventListener(el, Atoms.click, 7);
      expect(arena.listenersOf(el, Atoms.click), [9]);
    });

    test('reset recycles the arena', () {
      final arena = build('');
      arena.openNode(tag: Atoms.document);
      arena.reset();
      expect(arena.length, 0);
      expect(arena.isLinear, isTrue);
      expect(arena.openNode(tag: Atoms.document), 0);
    });
  });

  group('decodeHtmlEntities', () {
    test('decodes named, decimal and hex references', () {
      expect(decodeHtmlEntities('a &lt; b &amp;&amp; c'), 'a < b && c');
      expect(decodeHtmlEntities('&#65;&#x42;'), 'AB');
      expect(decodeHtmlEntities('&unknown; & done'), '&unknown; & done');
      expect(decodeHtmlEntities('plain'), 'plain');
    });
  });
}

void subtreeStyleTests() {
  group('subtree style flag', () {
    test('marking style dirty flags the ancestors once', () {
      final arena = build('');
      final root = arena.openNode(tag: Atoms.document);
      final a = arena.openNode(tag: Atoms.div, parent: root);
      final b = arena.openNode(tag: Atoms.div, parent: a);
      final c = arena.openNode(tag: Atoms.div, parent: root);
      arena.clearDirty();
      arena.markDirty(b, DirtyFlags.style);
      expect(arena.dirtyFlags[b] & DirtyFlags.style, isNonZero);
      expect(arena.dirtyFlags[a] & DirtyFlags.subtreeStyle, isNonZero);
      expect(arena.dirtyFlags[root] & DirtyFlags.subtreeStyle, isNonZero);
      expect(arena.dirtyFlags[c] & DirtyFlags.subtreeStyle, 0);
      expect(arena.dirtyFlags[a] & DirtyFlags.style, 0);
    });

    test('paint-only dirtiness does not flag ancestors', () {
      final arena = build('');
      final root = arena.openNode(tag: Atoms.document);
      final a = arena.openNode(tag: Atoms.div, parent: root);
      arena.clearDirty();
      arena.markDirty(a, DirtyFlags.paint);
      expect(arena.dirtyFlags[root], DirtyFlags.clean);
    });
  });
}

void layoutPropagationTests() {
  group('layout flag propagation', () {
    test('a layout change flags every ancestor', () {
      final arena = build('');
      final root = arena.openNode(tag: Atoms.document);
      final a = arena.openNode(tag: Atoms.div, parent: root);
      final b = arena.openNode(tag: Atoms.div, parent: a);
      arena.clearDirty();
      arena.markDirty(b, DirtyFlags.layout);
      expect(arena.dirtyFlags[a] & DirtyFlags.layout, isNonZero);
      expect(arena.dirtyFlags[root] & DirtyFlags.layout, isNonZero);
    });
  });
}

void classLaneTests() {
  group('class lanes', () {
    test('parse-time classes tokenize from the source slice', () {
      const source = '  a  b\tc ';
      final arena = build(source);
      final root = arena.openNode(tag: Atoms.document);
      final el = arena.openNode(tag: Atoms.div, parent: root);
      arena.addAttribute(
        el,
        name: Atoms.classAttr,
        buffer: 0,
        start: 0,
        length: source.length,
      );
      expect(arena.classCount[el], 3);
      expect(arena.classAtoms(el).map(arena.atoms.resolve).toList(), [
        'a',
        'b',
        'c',
      ]);
      expect(arena.hasClass(el, arena.atoms.intern('b')), isTrue);
      expect(arena.hasClass(el, arena.atoms.intern('z')), isFalse);
    });

    test('script edits grow, shrink and clear classes', () {
      final arena = build('');
      final root = arena.openNode(tag: Atoms.document);
      final el = arena.openNode(tag: Atoms.div, parent: root);
      arena.setAttribute(el, Atoms.classAttr, 'one');
      expect(arena.classCount[el], 1);
      arena.setAttribute(el, Atoms.classAttr, 'one two three');
      expect(arena.classAtoms(el).map(arena.atoms.resolve).toList(), [
        'one',
        'two',
        'three',
      ]);
      arena.setAttribute(el, Atoms.classAttr, 'x');
      expect(arena.classAtoms(el).map(arena.atoms.resolve).toList(), ['x']);
      final other = arena.openNode(tag: Atoms.div, parent: root);
      arena.setAttribute(other, Atoms.classAttr, 'p q');
      expect(arena.classAtoms(el).map(arena.atoms.resolve).toList(), ['x']);
      arena.removeAttribute(el, Atoms.classAttr);
      expect(arena.classCount[el], 0);
      expect(arena.classAtoms(el), isEmpty);
    });

    test('entities in class values are decoded', () {
      const source = 'a&amp;b c';
      final arena = build(source);
      final root = arena.openNode(tag: Atoms.document);
      final el = arena.openNode(tag: Atoms.div, parent: root);
      arena.addAttribute(
        el,
        name: Atoms.classAttr,
        buffer: 0,
        start: 0,
        length: source.length,
      );
      expect(arena.classAtoms(el).map(arena.atoms.resolve).toList(), [
        'a&b',
        'c',
      ]);
    });
  });

  group('attributeVersion', () {
    test('changes when script sets or removes an attribute', () {
      final arena = build('');
      final root = arena.openNode(tag: Atoms.document);
      final el = arena.openNode(tag: Atoms.div, parent: root);
      final start = arena.attributeVersion;
      arena.setAttribute(el, Atoms.classAttr, 'x');
      final afterSet = arena.attributeVersion;
      arena.removeAttribute(el, Atoms.classAttr);
      expect(afterSet, greaterThan(start));
      expect(arena.attributeVersion, greaterThan(afterSet));
    });

    test('stays put when a removal finds nothing and on tree edits', () {
      final arena = build('');
      final root = arena.openNode(tag: Atoms.document);
      final el = arena.openNode(tag: Atoms.div, parent: root);
      final start = arena.attributeVersion;
      arena.removeAttribute(el, Atoms.classAttr);
      final child = arena.createElement(Atoms.span);
      arena.appendChild(el, child);
      expect(arena.attributeVersion, start);
    });
  });
}
