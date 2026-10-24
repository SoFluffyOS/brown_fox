import 'dart:collection';

import 'package:fluffy_core/fluffy_core.dart';

/// The elements under a node in document order, found by following the
/// parent and sibling links one step at a time instead of nesting a
/// generator per level.
final class ElementWalk extends IterableBase<int> {
  ElementWalk(this._arena, this._root);

  final DocumentArena _arena;
  final int _root;

  @override
  Iterator<int> get iterator => _ElementWalkIterator(_arena, _root);
}

final class _ElementWalkIterator implements Iterator<int> {
  _ElementWalkIterator(this._arena, this._root) : _node = _root;

  final DocumentArena _arena;
  final int _root;
  int _node;

  @override
  int get current => _node;

  @override
  bool moveNext() {
    final arena = _arena;
    final next = arena.nextSiblingIdx;
    var node = _node;
    var child = arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child)) {
        _node = child;
        return true;
      }
      child = next[child];
    }
    while (node != _root) {
      var sibling = next[node];
      while (sibling != DocumentArena.noNode) {
        if (arena.isElement(sibling)) {
          _node = sibling;
          return true;
        }
        sibling = next[sibling];
      }
      node = arena.parentIdx[node];
      if (node == DocumentArena.noNode) break;
    }
    _node = _root;
    return false;
  }
}
