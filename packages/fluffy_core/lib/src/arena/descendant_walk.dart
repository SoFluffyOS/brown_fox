import 'dart:collection';

import 'package:fluffy_core/src/arena/document_arena.dart';

/// The descendants of one node in document order, following the child and
/// sibling links as they are when each step is taken.
///
/// It keeps the path from the top in a list. The recursive generator it
/// replaces nested an iterator per level and was 8 times slower over a tree
/// of 30,000 nodes, and the page load walks the document many times.
final class DescendantWalk extends IterableBase<int> {
  const DescendantWalk(this.arena, this.top);

  final DocumentArena arena;
  final int top;

  @override
  Iterator<int> get iterator => _DescendantIterator(arena, top);
}

final class _DescendantIterator implements Iterator<int> {
  _DescendantIterator(this._arena, this._top);

  final DocumentArena _arena;
  final int _top;

  /// The node visited at each level below the top, the deepest last.
  final List<int> _path = [];
  var _started = false;
  var _current = DocumentArena.noNode;

  @override
  int get current => _current;

  @override
  bool moveNext() {
    final arena = _arena;
    if (!_started) {
      _started = true;
      // An empty arena keeps the links of what it held before.
      if (_top < 0 || _top >= arena.length) return false;
      return _enter(arena.firstChildIdx[_top]);
    }
    if (_path.isEmpty) return false;
    final child = arena.firstChildIdx[_current];
    if (child != DocumentArena.noNode) return _enter(child);
    while (_path.isNotEmpty) {
      final sibling = arena.nextSiblingIdx[_path.removeLast()];
      if (sibling != DocumentArena.noNode) return _enter(sibling);
    }
    _current = DocumentArena.noNode;
    return false;
  }

  bool _enter(int node) {
    if (node == DocumentArena.noNode) {
      _current = DocumentArena.noNode;
      return false;
    }
    _path.add(node);
    _current = node;
    return true;
  }
}
