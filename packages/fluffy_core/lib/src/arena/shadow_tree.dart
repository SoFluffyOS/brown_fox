import 'package:fluffy_core/src/arena/document_arena.dart';
import 'package:fluffy_core/src/atoms/atoms.dart';
import 'package:fluffy_core/src/flags/flags.dart';

/// Shadow roots and slot assignment, kept in sparse tables beside the arena
/// lanes. A page without shadow DOM pays one emptiness check.
///
/// The arena's own links are the light tree, what scripts see. The flat
/// tree is what style and layout walk: a host's children are its shadow
/// root's children, and a slot's children are the nodes assigned to it, or
/// its own children when nothing is assigned.
final class ShadowTree {
  ShadowTree(this._arena);

  final DocumentArena _arena;

  /// The roots and slots, made when the first root is attached: a document
  /// that never has one, as a standalone SVG, never reaches their code.
  _Shadows? _shadows;

  late final int rootTag = _arena.atoms.intern('#shadow-root');
  late final int slotAtom = _arena.atoms.intern('slot');
  late final int nameAtom = _arena.atoms.intern('name');
  late final int modeAtom = _arena.atoms.intern('shadowrootmode');
  late final int delegatesFocusAtom = _arena.atoms.intern(
    'shadowrootdelegatesfocus',
  );

  /// Whether the page has no shadow roots at all.
  bool get isEmpty => _shadows?._rootOf.isEmpty ?? true;

  /// The shadow root of [host], or [DocumentArena.noNode].
  int rootOf(int host) => _shadows?._rootOf[host] ?? DocumentArena.noNode;

  /// The host of the shadow [root], or [DocumentArena.noNode].
  int hostOf(int root) => _shadows?._hostOf[root] ?? DocumentArena.noNode;

  bool isRoot(int node) => _shadows?._hostOf.containsKey(node) ?? false;

  /// Whether the shadow [root] was attached in `closed` mode.
  bool isClosed(int root) => _shadows?._closed.contains(root) ?? false;

  /// Whether the shadow [root] was attached with `delegatesFocus`: focus on
  /// its host, or on a part of the tree that cannot take it, goes to the
  /// first focusable element inside.
  bool delegatesFocus(int root) =>
      _shadows?._delegatingFocus.contains(root) ?? false;

  /// Every shadow root, with its host, in the order they were attached.
  Iterable<MapEntry<int, int>> get roots =>
      _shadows?._rootOf.entries ?? const [];

  void clear() => _shadows?.clear();

  /// Gives [host] a shadow root and returns it. The root is a detached node
  /// of its own tag whose children are the shadow tree.
  int attach(int host, {bool closed = false, bool delegatesFocus = false}) =>
      (_shadows ??= _Shadows(this, _arena)).attach(
        host,
        closed: closed,
        delegatesFocus: delegatesFocus,
      );

  /// The top of the tree [node] lives in: the document node, a shadow root,
  /// or the root of a detached tree.
  int scopeOf(int node) {
    var cursor = node;
    while (true) {
      final parent = _arena.parentIdx[cursor];
      if (parent == DocumentArena.noNode) return cursor;
      cursor = parent;
    }
  }

  /// [node] as seen from the tree whose top is [scope]: [node] itself when it
  /// lives there, else the host in that tree that contains it, or
  /// [DocumentArena.noNode] when [node] is not inside [scope] at all.
  int retarget(int node, int scope) {
    var cursor = node;
    while (true) {
      final tree = scopeOf(cursor);
      if (tree == scope) return cursor;
      final host = hostOf(tree);
      if (host == DocumentArena.noNode) return DocumentArena.noNode;
      cursor = host;
    }
  }

  /// Climbs from [node] through shadow roots to their hosts, to the top of
  /// the page: the document node when [node] is connected.
  int shadowIncludingRoot(int node) {
    var cursor = scopeOf(node);
    while (true) {
      final host = hostOf(cursor);
      if (host == DocumentArena.noNode) return cursor;
      cursor = scopeOf(host);
    }
  }

  /// Turns each `<template shadowrootmode>` under [top] into a shadow root
  /// of its parent, the way the parser does for declarative shadow DOM.
  void adoptDeclarative(int top) {
    final found = <int>[];
    final stack = <int>[top];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      if (_arena.tagAtom[node] == Atoms.template &&
          _arena.hasAttribute(node, modeAtom)) {
        found.add(node);
      }
      var child = _arena.firstChildIdx[node];
      while (child != DocumentArena.noNode) {
        stack.add(child);
        child = _arena.nextSiblingIdx[child];
      }
    }
    // Inner templates first, so a nested one is still in the tree.
    for (final template in found.reversed) {
      final host = _arena.parentIdx[template];
      final mode = (_arena.attribute(template, modeAtom) ?? '').toLowerCase();
      if (host == DocumentArena.noNode ||
          !_arena.isElement(host) ||
          rootOf(host) != DocumentArena.noNode ||
          (mode != 'open' && mode != 'closed')) {
        continue;
      }
      final root = attach(
        host,
        closed: mode == 'closed',
        delegatesFocus: _arena.hasAttribute(template, delegatesFocusAtom),
      );
      var child = _arena.firstChildIdx[template];
      while (child != DocumentArena.noNode) {
        final next = _arena.nextSiblingIdx[child];
        _arena.appendChild(root, child);
        child = next;
      }
      _arena.detach(template);
    }
  }

  // ───────────── slots ─────────────

  /// The slot [node] is assigned to, or [DocumentArena.noNode].
  int slotOf(int node) => _shadows?.slotOf(node) ?? DocumentArena.noNode;

  /// The nodes assigned to [slot], in light tree order, or `null`.
  List<int>? assignedTo(int slot) => _shadows?.assignedTo(slot);

  /// A slot or slot name changed, so assignment must be redone.
  void attributeChanged(int node, int name) =>
      _shadows?.attributeChanged(node, name);

  // ───────────── flat tree ─────────────

  /// The first child of [node] in the flat tree.
  int firstChild(int node) =>
      _shadows?.firstChild(node) ?? _arena.firstChildIdx[node];

  /// The next sibling of [node] in the flat tree.
  int nextSibling(int node) =>
      _shadows?.nextSibling(node) ?? _arena.nextSiblingIdx[node];

  /// The parent of [node] in the flat tree. A shadow root's parent is its
  /// host, a slotted node's parent is its slot, and a node nothing is
  /// assigned to has none.
  int parent(int node) => _shadows?.parent(node) ?? _arena.parentIdx[node];

  /// The next node up an event's path from [node]: a shadow root is a step
  /// between its top child and its host, and a slotted node goes through its
  /// slot. A [composed] event leaves any shadow tree. Other events stop at
  /// the root of the tree they began in, [targetRoot], and no further.
  int eventParent(
    int node, {
    bool composed = true,
    int targetRoot = DocumentArena.noNode,
  }) =>
      _shadows?.eventParent(node, composed: composed, targetRoot: targetRoot) ??
      _arena.parentIdx[node];
}

/// The shadow roots and slot assignments of a document that has any.
final class _Shadows {
  _Shadows(this._tree, this._arena);

  final ShadowTree _tree;
  final DocumentArena _arena;
  final Map<int, int> _rootOf = {};
  final Map<int, int> _hostOf = {};
  final Set<int> _closed = {};
  final Set<int> _delegatingFocus = {};
  final Map<int, List<int>> _assigned = {};
  final Map<int, int> _slotOf = {};
  final Map<int, int> _nextAssigned = {};
  var _assignedVersion = -1;

  int get slotAtom => _tree.slotAtom;
  int get nameAtom => _tree.nameAtom;

  void clear() {
    _closed.clear();
    _delegatingFocus.clear();
    _rootOf.clear();
    _hostOf.clear();
    _assigned.clear();
    _slotOf.clear();
    _nextAssigned.clear();
    _assignedVersion = -1;
  }

  int attach(int host, {bool closed = false, bool delegatesFocus = false}) {
    final root = _arena.createElement(_tree.rootTag);
    _rootOf[host] = root;
    _hostOf[root] = host;
    if (closed) _closed.add(root);
    if (delegatesFocus) _delegatingFocus.add(root);
    _arena.structureVersion++;
    _arena.markDirty(host, DirtyFlags.all);
    return root;
  }

  /// The slot [node] is assigned to, or [DocumentArena.noNode].
  int slotOf(int node) {
    if (_rootOf.isEmpty) return DocumentArena.noNode;
    _refresh();
    return _slotOf[node] ?? DocumentArena.noNode;
  }

  /// The nodes assigned to [slot], in light tree order, or `null`.
  List<int>? assignedTo(int slot) {
    if (_rootOf.isEmpty) return null;
    _refresh();
    final nodes = _assigned[slot];
    if (nodes == null || nodes.isEmpty) return null;
    return nodes;
  }

  /// A slot or slot name changed, so assignment must be redone.
  void attributeChanged(int node, int name) {
    if (_rootOf.isEmpty) return;
    if (name != slotAtom && name != nameAtom) return;
    _arena.structureVersion++;
    // The host owns what the slots show, so it restyles and lays out again.
    var host = DocumentArena.noNode;
    if (name == slotAtom) {
      final parent = _arena.parentIdx[node];
      if (parent != DocumentArena.noNode && _rootOf.containsKey(parent)) {
        host = parent;
      }
    } else {
      host = _hostOf[_tree.scopeOf(node)] ?? DocumentArena.noNode;
    }
    if (host != DocumentArena.noNode) _arena.markDirty(host, DirtyFlags.all);
  }

  void _refresh() {
    if (_assignedVersion == _arena.structureVersion) return;
    _assignedVersion = _arena.structureVersion;
    _assigned.clear();
    _slotOf.clear();
    _nextAssigned.clear();
    _rootOf.forEach(_assign);
  }

  void _assign(int host, int root) {
    final named = <String, int>{};
    _collectSlots(root, named);
    if (named.isEmpty) return;
    final last = <int, int>{};
    var child = _arena.firstChildIdx[host];
    while (child != DocumentArena.noNode) {
      final tag = _arena.tagAtom[child];
      final name = switch (_arena.isElement(child)) {
        true => _arena.attribute(child, slotAtom) ?? '',
        false => switch (tag == Atoms.text) {
          true => '',
          false => null,
        },
      };
      final slot = switch (name) {
        final String key => named[key],
        null => null,
      };
      if (slot != null) {
        (_assigned[slot] ??= []).add(child);
        _slotOf[child] = slot;
        final previous = last[slot];
        if (previous != null) _nextAssigned[previous] = child;
        last[slot] = child;
      }
      child = _arena.nextSiblingIdx[child];
    }
  }

  void _collectSlots(int node, Map<String, int> into) {
    var child = _arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      if (_arena.tagAtom[child] == slotAtom) {
        final name = _arena.attribute(child, nameAtom) ?? '';
        into.putIfAbsent(name, () => child);
      }
      if (_arena.firstChildIdx[child] != DocumentArena.noNode) {
        _collectSlots(child, into);
      }
      child = _arena.nextSiblingIdx[child];
    }
  }

  /// The first child of [node] in the flat tree.
  int firstChild(int node) {
    final root = _rootOf[node];
    if (root != null) return _arena.firstChildIdx[root];
    if (_arena.tagAtom[node] == slotAtom) {
      final assigned = assignedTo(node);
      if (assigned != null) return assigned.first;
    }
    return _arena.firstChildIdx[node];
  }

  /// The next sibling of [node] in the flat tree.
  int nextSibling(int node) {
    final parent = _arena.parentIdx[node];
    if (parent != DocumentArena.noNode && _rootOf.containsKey(parent)) {
      _refresh();
      return _nextAssigned[node] ?? DocumentArena.noNode;
    }
    return _arena.nextSiblingIdx[node];
  }

  /// The parent of [node] in the flat tree. A shadow root's parent is its
  /// host, a slotted node's parent is its slot, and a node nothing is
  /// assigned to has none.
  int parent(int node) {
    final parent = _arena.parentIdx[node];
    // Generated boxes belong to their element, wherever it sits.
    if (_arena.isPseudo(node)) return parent;
    if (parent == DocumentArena.noNode) {
      return _hostOf[node] ?? DocumentArena.noNode;
    }
    if (_hostOf[parent] case final host?) return host;
    if (_rootOf.containsKey(parent)) return slotOf(node);
    return parent;
  }

  /// The next node up an event's path from [node]: a shadow root is a step
  /// between its top child and its host, and a slotted node goes through its
  /// slot. A [composed] event leaves any shadow tree. Other events stop at
  /// the root of the tree they began in, [targetRoot], and no further.
  int eventParent(
    int node, {
    bool composed = true,
    int targetRoot = DocumentArena.noNode,
  }) {
    final parent = _arena.parentIdx[node];
    if (parent == DocumentArena.noNode) {
      final host = _hostOf[node];
      if (host == null) return DocumentArena.noNode;
      if (!composed && node == targetRoot) return DocumentArena.noNode;
      return host;
    }
    if (_rootOf.containsKey(parent)) {
      final slot = slotOf(node);
      if (slot != DocumentArena.noNode) return slot;
    }
    return parent;
  }
}
