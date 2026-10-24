import 'dart:typed_data';

import 'package:fluffy_core/src/arena/arena.dart';
import 'package:fluffy_core/src/atoms/atoms.dart';
import 'package:fluffy_core/src/flags/flags.dart';
import 'package:fluffy_core/src/stream/arena_chunk.dart';

/// Adds the nodes of a streamed parse to the arena that shows the page, as
/// their chunks arrive and as far as script lets the parser go.
///
/// The parser's node ids become this arena's through a map, so nodes script
/// made in between do not collide with them. Each node goes under the
/// element the parser put it in, wherever script moved that element, as a
/// browser's parser does. Nodes arrive in document order; while nothing else
/// changed the tree, [DocumentArena.subtreeSize] stays exact.
final class ArenaChunkApplier {
  ArenaChunkApplier(this.arena, this.buffer);

  final DocumentArena arena;

  /// The source id the spans of every node name in [arena].
  final int buffer;

  /// The parser's node id to this arena's.
  var _map = Int32List(1024)..fillRange(0, 1024, DocumentArena.noNode);

  /// The open elements as this arena's ids, outermost first, and the
  /// parser's ids beside them.
  var _open = Int32List(64);
  var _openParsed = Int32List(64);
  var _depth = 0;

  /// The chunk being applied and where its attributes and classes landed.
  ArenaChunk? _chunk;
  var _attrBase = 0;
  var _classBase = 0;

  /// This arena's id of the parser's [node], or [DocumentArena.noNode].
  int nodeFor(int node) => switch (node >= 0 && node < _map.length) {
    true => _map[node],
    false => DocumentArena.noNode,
  };

  /// Adds the chunk's nodes from the parser's id [from] up to [to] and
  /// returns the first new node of this arena; the new nodes run from there
  /// to the arena's end. [to] defaults to the end of the chunk.
  int apply(ArenaChunk chunk, {int? from, int? to}) {
    if (!identical(_chunk, chunk)) _begin(chunk);
    final start = from ?? chunk.firstNode;
    final end = to ?? chunk.endNode;
    final first = arena.length;
    if (end <= start) return first;
    final base = arena.reserveNodes(end - start);
    _ensureMap(end);
    for (var parsed = start; parsed < end; parsed++) {
      _add(chunk, parsed, base + parsed - start, base);
    }
    for (var depth = 0; depth < _depth; depth++) {
      final node = _open[depth];
      arena.subtreeSize[node] = arena.length - node;
    }
    arena.structureVersion++;
    return first;
  }

  void _begin(ArenaChunk chunk) {
    _chunk = chunk;
    final attrs = chunk.attrCount;
    _attrBase = arena.reserveAttrs(attrs);
    for (var index = 0; index < attrs; index++) {
      final slot = _attrBase + index;
      arena
        ..attrName[slot] = chunk.attrName[index]
        ..attrNext[slot] = _slotFor(chunk.attrNext[index])
        ..attrBuffer[slot] = buffer
        ..attrStart[slot] = chunk.attrStart[index]
        ..attrLength[slot] = chunk.attrLength[index];
    }
    final classes = chunk.classPool.length;
    _classBase = arena.reserveClasses(classes);
    arena.classPool.setRange(_classBase, _classBase + classes, chunk.classPool);
    final closed = chunk.closed;
    for (var index = 0; index + 1 < closed.length; index += 2) {
      final node = nodeFor(closed[index]);
      if (node == DocumentArena.noNode) continue;
      arena.sourceEnd[node] = closed[index + 1];
    }
    final late = chunk.lateAttrs;
    for (var index = 0; index + 1 < late.length; index += 2) {
      final node = nodeFor(late[index]);
      if (node == DocumentArena.noNode) continue;
      final local = late[index + 1] - chunk.firstAttr;
      arena.addAttribute(
        node,
        name: chunk.attrName[local],
        buffer: buffer,
        start: chunk.attrStart[local],
        length: chunk.attrLength[local],
      );
    }
  }

  int _slotFor(int parsedSlot) {
    final chunk = _chunk;
    if (parsedSlot == DocumentArena.noNode || chunk == null) {
      return DocumentArena.noNode;
    }
    return _attrBase + parsedSlot - chunk.firstAttr;
  }

  void _add(ArenaChunk chunk, int parsed, int node, int base) {
    final local = parsed - chunk.firstNode;
    final parsedParent = chunk.parentIdx[local];
    // Elements the parser closed since the last node end here.
    while (_depth > 0 && _openParsed[_depth - 1] != parsedParent) {
      _depth--;
      final closing = _open[_depth];
      arena.subtreeSize[closing] = node - closing;
    }
    _map[parsed] = node;
    final parent = nodeFor(parsedParent);
    final classCount = chunk.classCount[local];
    arena
      ..tagAtom[node] = chunk.tagAtom[local]
      ..idAtom[node] = chunk.idAtom[local]
      ..parentIdx[node] = parent
      ..firstChildIdx[node] = DocumentArena.noNode
      ..lastChildIdx[node] = DocumentArena.noNode
      ..nextSiblingIdx[node] = DocumentArena.noNode
      ..prevSiblingIdx[node] = DocumentArena.noNode
      ..subtreeSize[node] = 1
      ..bufferId[node] = buffer
      ..sourceStart[node] = chunk.sourceStart[local]
      ..sourceLength[node] = chunk.sourceLength[local]
      ..sourceEnd[node] = chunk.sourceEnd[local]
      ..firstAttr[node] = _slotFor(chunk.nodeAttr[local])
      ..classCount[node] = classCount
      ..classStart[node] = switch (classCount) {
        0 => 0,
        _ => _classBase + chunk.classStart[local] - chunk.firstClass,
      };
    final id = chunk.idAtom[local];
    if (id != Atoms.none) arena.idIndex[id] = node;
    if (parent != DocumentArena.noNode) {
      final last = arena.lastChildIdx[parent];
      arena.prevSiblingIdx[node] = last;
      switch (last == DocumentArena.noNode) {
        case true:
          arena.firstChildIdx[parent] = node;
        case false:
          arena.nextSiblingIdx[last] = node;
      }
      arena.lastChildIdx[parent] = node;
      // The parent was there before: its layout and its children's styles
      // must see the new child.
      if (parent < base) arena.markDirty(parent, DirtyFlags.all);
    }
    _push(node, parsed);
  }

  void _push(int node, int parsed) {
    if (_depth == _open.length) {
      _open = Int32List(_depth * 2)..setRange(0, _depth, _open);
      _openParsed = Int32List(_depth * 2)..setRange(0, _depth, _openParsed);
    }
    _open[_depth] = node;
    _openParsed[_depth] = parsed;
    _depth++;
  }

  void _ensureMap(int length) {
    if (length <= _map.length) return;
    var capacity = _map.length * 2;
    while (capacity < length) {
      capacity *= 2;
    }
    _map = Int32List(capacity)
      ..fillRange(0, capacity, DocumentArena.noNode)
      ..setRange(0, _map.length, _map);
  }
}
