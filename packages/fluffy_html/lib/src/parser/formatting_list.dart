import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';

/// The HTML tree builder's list of active formatting elements: the `a` and
/// text formatting elements opened in the body and not yet closed by their
/// own end tags, so text after a block that closed them early is set in
/// them again, with markers that keep them from leaking out of table cells,
/// captions and objects.
final class FormattingList {
  FormattingList(this.arena);

  final DocumentArena arena;

  /// A marker's entry.
  static const int marker = -1;

  var _nodes = Int32List(8);
  var _length = 0;

  int get length => _length;

  bool get isEmpty => _length == 0;

  /// The element at [index], or [marker].
  int operator [](int index) => _nodes[index];

  void operator []=(int index, int node) => _nodes[index] = node;

  void clear() => _length = 0;

  /// Adds [node], a formatting element just opened. As the tree builder's
  /// Noah's Ark clause has it, a fourth element since the last marker with
  /// the same tag and attributes as three already there drops the earliest
  /// of them.
  void push(int node) {
    var same = 0;
    var earliest = -1;
    final tag = arena.tagAtom[node];
    for (var index = _length - 1; index >= 0; index--) {
      final entry = _nodes[index];
      if (entry == marker) break;
      if (arena.tagAtom[entry] != tag) continue;
      if (!_sameAttributes(entry, node)) continue;
      same++;
      earliest = index;
    }
    if (same >= 3) removeAt(earliest);
    insertAt(_length, node);
  }

  void pushMarker() => insertAt(_length, marker);

  /// Drops the entries back to and including the last marker.
  void clearToMarker() {
    while (_length > 0) {
      _length--;
      if (_nodes[_length] == marker) return;
    }
  }

  /// The index of the last element tagged [tag] after the last marker, or
  /// -1.
  int lastWithTag(int tag) {
    for (var index = _length - 1; index >= 0; index--) {
      final entry = _nodes[index];
      if (entry == marker) return -1;
      if (arena.tagAtom[entry] == tag) return index;
    }
    return -1;
  }

  /// The index of [node], or -1.
  int indexOf(int node) {
    for (var index = _length - 1; index >= 0; index--) {
      if (_nodes[index] == node) return index;
    }
    return -1;
  }

  void insertAt(int index, int node) {
    if (_length == _nodes.length) {
      _nodes = Int32List(_length * 2)..setRange(0, _length, _nodes);
    }
    _nodes.setRange(index + 1, _length + 1, _nodes, index);
    _nodes[index] = node;
    _length++;
  }

  void removeAt(int index) {
    _nodes.setRange(index, _length - 1, _nodes, index + 1);
    _length--;
  }

  /// Removes [node] when it is in the list.
  void remove(int node) {
    final index = indexOf(node);
    if (index >= 0) removeAt(index);
  }

  bool _sameAttributes(int a, int b) {
    var count = 0;
    var slot = arena.firstAttr[a];
    while (slot != DocumentArena.noNode) {
      count++;
      final name = arena.attrName[slot];
      if (arena.attribute(b, name) != arena.attribute(a, name)) return false;
      slot = arena.attrNext[slot];
    }
    slot = arena.firstAttr[b];
    while (slot != DocumentArena.noNode) {
      count--;
      slot = arena.attrNext[slot];
    }
    return count == 0;
  }
}
