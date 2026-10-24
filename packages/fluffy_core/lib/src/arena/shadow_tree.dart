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
  final Map<int, int> _rootOf = {};
  final Map<int, int> _hostOf = {};
  final Map<int, List<int>> _assigned = {};
  final Map<int, int> _slotOf = {};
  final Map<int, int> _nextAssigned = {};
  var _assignedVersion = -1;

  late final int rootTag = _arena.atoms.intern('#shadow-root');
  late final int slotAtom = _arena.atoms.intern('slot');
  late final int nameAtom = _arena.atoms.intern('name');

  /// Whether the page has no shadow roots at all.
  bool get isEmpty => _rootOf.isEmpty;

  /// The shadow root of [host], or [DocumentArena.noNode].
  int rootOf(int host) => _rootOf[host] ?? DocumentArena.noNode;

  /// The host of the shadow [root], or [DocumentArena.noNode].
  int hostOf(int root) => _hostOf[root] ?? DocumentArena.noNode;

  bool isRoot(int node) => _hostOf.containsKey(node);

  void clear() {
    _rootOf.clear();
    _hostOf.clear();
    _assigned.clear();
    _slotOf.clear();
    _nextAssigned.clear();
    _assignedVersion = -1;
  }

  /// Gives [host] a shadow root and returns it. The root is a detached node
  /// of its own tag whose children are the shadow tree.
  int attach(int host) {
    final root = _arena.createElement(rootTag);
    _rootOf[host] = root;
    _hostOf[root] = host;
    _arena.structureVersion++;
    _arena.markDirty(host, DirtyFlags.all);
    return root;
  }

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

  /// Climbs from [node] through shadow roots to their hosts, to the top of
  /// the page: the document node when [node] is connected.
  int shadowIncludingRoot(int node) {
    var cursor = scopeOf(node);
    while (true) {
      final host = _hostOf[cursor];
      if (host == null) return cursor;
      cursor = scopeOf(host);
    }
  }

  // ───────────── slots ─────────────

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
      host = _hostOf[scopeOf(node)] ?? DocumentArena.noNode;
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

  // ───────────── flat tree ─────────────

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
    if (parent == DocumentArena.noNode) {
      return _hostOf[node] ?? DocumentArena.noNode;
    }
    if (_hostOf[parent] case final host?) return host;
    if (_rootOf.containsKey(parent)) return slotOf(node);
    return parent;
  }
}
