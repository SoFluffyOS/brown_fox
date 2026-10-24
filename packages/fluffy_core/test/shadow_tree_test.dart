import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

/// document > host(light children a, b[slot=x], text) with a shadow tree
/// `div > (slot, slot[name=x])`.
final class Fixture {
  Fixture() {
    arena = DocumentArena(atoms, capacity: 2);
    document = arena.createElement(Atoms.document);
    host = arena.createElement(atoms.intern('x-host'));
    arena.appendChild(document, host);
    plain = arena.createElement(Atoms.span);
    named = arena.createElement(Atoms.p);
    arena.setAttribute(named, atoms.intern('slot'), 'x');
    unmatched = arena.createElement(Atoms.em);
    arena.setAttribute(unmatched, atoms.intern('slot'), 'nowhere');
    arena
      ..appendChild(host, plain)
      ..appendChild(host, named)
      ..appendChild(host, unmatched);
    root = arena.shadow.attach(host);
    wrapper = arena.createElement(Atoms.div);
    defaultSlot = arena.createElement(arena.shadow.slotAtom);
    namedSlot = arena.createElement(arena.shadow.slotAtom);
    arena.setAttribute(namedSlot, arena.shadow.nameAtom, 'x');
    fallback = arena.createElement(Atoms.b);
    arena
      ..appendChild(root, wrapper)
      ..appendChild(wrapper, defaultSlot)
      ..appendChild(wrapper, namedSlot)
      ..appendChild(namedSlot, fallback);
  }

  final atoms = AtomTable();
  late final DocumentArena arena;
  late final int document, host, plain, named, unmatched, root, wrapper;
  late final int defaultSlot, namedSlot, fallback;

  List<int> flatChildren(int node) {
    final out = <int>[];
    var child = arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      out.add(child);
      child = arena.flatNextSibling(child);
    }
    return out;
  }
}

void main() {
  group('ShadowTree', () {
    test('a host shows its shadow tree, not its light children', () {
      final f = Fixture();
      expect(f.flatChildren(f.host), [f.wrapper]);
      expect(f.flatChildren(f.wrapper), [f.defaultSlot, f.namedSlot]);
    });

    test('slots show the nodes assigned by name', () {
      final f = Fixture();
      expect(f.flatChildren(f.defaultSlot), [f.plain]);
      expect(f.flatChildren(f.namedSlot), [f.named]);
      expect(f.arena.shadow.slotOf(f.unmatched), DocumentArena.noNode);
    });

    test('a slot with nothing assigned shows its fallback content', () {
      final f = Fixture();
      f.arena.removeAttribute(f.named, f.arena.shadow.slotAtom);
      // `named` now goes to the default slot beside `plain`.
      expect(f.flatChildren(f.namedSlot), [f.fallback]);
      expect(f.flatChildren(f.defaultSlot), [f.plain, f.named]);
    });

    test('changing a slot attribute reassigns', () {
      final f = Fixture();
      f.arena.setAttribute(f.plain, f.arena.shadow.slotAtom, 'x');
      expect(f.flatChildren(f.namedSlot), [f.plain, f.named]);
      expect(f.flatChildren(f.defaultSlot), isEmpty);
    });

    test('flat parents', () {
      final f = Fixture();
      expect(f.arena.flatParent(f.wrapper), f.host);
      expect(f.arena.flatParent(f.root), f.host);
      expect(f.arena.flatParent(f.plain), f.defaultSlot);
      expect(f.arena.flatParent(f.unmatched), DocumentArena.noNode);
      expect(f.arena.flatParent(f.fallback), f.namedSlot);
    });

    test('connectedness goes through hosts', () {
      final f = Fixture();
      expect(f.arena.isConnected(f.wrapper), isTrue);
      final loose = f.arena.createElement(Atoms.div);
      expect(f.arena.isConnected(loose), isFalse);
      f.arena.detach(f.host);
      expect(f.arena.isConnected(f.wrapper), isFalse);
    });

    test('dirty flags climb through slots and shadow roots', () {
      final f = Fixture();
      f.arena.clearDirty();
      f.arena.markDirty(f.plain, DirtyFlags.style);
      expect(
        f.arena.dirtyFlags[f.defaultSlot] & DirtyFlags.subtreeStyle,
        isNot(0),
      );
      expect(f.arena.dirtyFlags[f.host] & DirtyFlags.subtreeStyle, isNot(0));
      expect(
        f.arena.dirtyFlags[f.document] & DirtyFlags.subtreeStyle,
        isNot(0),
      );
    });

    test('a page without shadow roots walks real links', () {
      final arena = DocumentArena(AtomTable(), capacity: 2);
      final a = arena.createElement(Atoms.div);
      final b = arena.createElement(Atoms.span);
      arena.appendChild(a, b);
      expect(arena.flatFirstChild(a), b);
      expect(arena.flatNextSibling(b), DocumentArena.noNode);
      expect(arena.flatParent(b), a);
    });

    test('event paths pass through slots, shadow roots and hosts', () {
      final f = Fixture();
      final path = <int>[];
      var cursor = f.plain;
      while (cursor != DocumentArena.noNode) {
        path.add(cursor);
        cursor = f.arena.eventParent(cursor);
      }
      expect(path, [
        f.plain,
        f.defaultSlot,
        f.wrapper,
        f.root,
        f.host,
        f.document,
      ]);
    });

    test('an event that is not composed stops at the shadow root', () {
      final f = Fixture();
      expect(f.arena.eventParent(f.wrapper, composed: false), f.root);
      expect(
        f.arena.eventParent(f.root, composed: false, targetRoot: f.root),
        DocumentArena.noNode,
      );
      // Beginning outside the shadow tree, the event still passes through it.
      expect(
        f.arena.eventParent(f.root, composed: false, targetRoot: f.document),
        f.host,
      );
    });

    test('declarative templates become shadow roots', () {
      final atoms = AtomTable();
      final arena = DocumentArena(atoms, capacity: 2);
      final document = arena.createElement(Atoms.document);
      final host = arena.createElement(Atoms.div);
      final template = arena.createElement(Atoms.template);
      arena.setAttribute(template, atoms.intern('shadowrootmode'), 'closed');
      final inside = arena.createElement(Atoms.span);
      arena
        ..appendChild(document, host)
        ..appendChild(host, template)
        ..appendChild(template, inside);
      arena.shadow.adoptDeclarative(document);
      final root = arena.shadow.rootOf(host);
      expect(root, isNot(DocumentArena.noNode));
      expect(arena.shadow.isClosed(root), isTrue);
      expect(arena.firstChildIdx[root], inside);
      expect(arena.firstChildIdx[host], DocumentArena.noNode);
    });

    test('delegatesFocus comes from attach or the declarative attribute', () {
      final f = Fixture();
      expect(f.arena.shadow.delegatesFocus(f.root), isFalse);
      final other = f.arena.createElement(Atoms.div);
      f.arena.appendChild(f.document, other);
      final delegating = f.arena.shadow.attach(other, delegatesFocus: true);
      expect(f.arena.shadow.delegatesFocus(delegating), isTrue);

      final template = f.arena.createElement(Atoms.template);
      final declarative = f.arena.createElement(Atoms.div);
      f.arena
        ..appendChild(f.document, declarative)
        ..appendChild(declarative, template);
      f.arena.setAttribute(
        template,
        f.atoms.intern('shadowrootmode'),
        'open',
      );
      f.arena.setAttribute(
        template,
        f.atoms.intern('shadowrootdelegatesfocus'),
        '',
      );
      f.arena.shadow.adoptDeclarative(f.document);
      final root = f.arena.shadow.rootOf(declarative);
      expect(f.arena.shadow.delegatesFocus(root), isTrue);
    });

    test('retarget climbs to the host that lives in the asked tree', () {
      final f = Fixture();
      final inner = f.arena.createElement(Atoms.span);
      f.arena.appendChild(f.wrapper, inner);
      expect(f.arena.shadow.retarget(inner, f.root), inner);
      expect(f.arena.shadow.retarget(inner, f.document), f.host);
      expect(f.arena.shadow.retarget(f.plain, f.root), DocumentArena.noNode);
      expect(f.arena.shadow.retarget(f.plain, f.document), f.plain);
    });
  });
}
