import 'dart:typed_data';

import 'package:fluffy_core/src/arena/arena.dart';

/// The nodes a streamed parse added since its last chunk, as plain typed
/// data that crosses isolates cheaply: lanes for the nodes from
/// [firstNode] on and the attributes from [firstAttr] on, the class atoms
/// they use, and what changed on nodes sent before.
///
/// Node, attribute and atom ids are those of the arena that parsed them; an
/// [ArenaChunkApplier] maps them onto the arena that shows the page.
final class ArenaChunk {
  const ArenaChunk({
    required this.firstNode,
    required this.firstAttr,
    required this.firstClass,
    required this.tagAtom,
    required this.idAtom,
    required this.parentIdx,
    required this.sourceStart,
    required this.sourceLength,
    required this.sourceEnd,
    required this.nodeAttr,
    required this.classStart,
    required this.classCount,
    required this.attrName,
    required this.attrNext,
    required this.attrStart,
    required this.attrLength,
    required this.classPool,
    required this.closed,
    required this.lateAttrs,
    required this.open,
  });

  /// Copies what [arena] gained past [fromNode], [fromAttr] and [fromClass].
  /// [wasOpen] holds the elements that were open when the last chunk was
  /// taken: those closed since are sent again with their end offset, and
  /// attributes a repeated `<html>` or `<body>` tag added to them travel in
  /// [lateAttrs]. [openNow] is the parser's stack of open elements.
  factory ArenaChunk.take(
    DocumentArena arena, {
    required int fromNode,
    required int fromAttr,
    required int fromClass,
    required Int32List wasOpen,
    required Int32List openNow,
  }) {
    final nodes = arena.length;
    final attrs = arena.attrCount;
    Int32List nodeLane(Int32List lane) => lane.sublist(fromNode, nodes);
    Int32List attrLane(Int32List Function() lane) => switch (attrs > fromAttr) {
      true => lane().sublist(fromAttr, attrs),
      false => Int32List(0),
    };
    final stillOpen = openNow.toSet();
    final closed = <int>[];
    final late = <int>[];
    for (final node in wasOpen) {
      if (node >= fromNode) continue;
      if (!stillOpen.contains(node)) {
        closed
          ..add(node)
          ..add(arena.sourceEnd[node]);
      }
      var slot = arena.firstAttr[node];
      while (slot != DocumentArena.noNode) {
        if (slot >= fromAttr) {
          late
            ..add(node)
            ..add(slot);
        }
        slot = arena.attrNext[slot];
      }
    }
    return ArenaChunk(
      firstNode: fromNode,
      firstAttr: fromAttr,
      firstClass: fromClass,
      tagAtom: nodeLane(arena.tagAtom),
      idAtom: nodeLane(arena.idAtom),
      parentIdx: nodeLane(arena.parentIdx),
      sourceStart: nodeLane(arena.sourceStart),
      sourceLength: nodeLane(arena.sourceLength),
      sourceEnd: nodeLane(arena.sourceEnd),
      nodeAttr: nodeLane(arena.firstAttr),
      classStart: nodeLane(arena.classStart),
      classCount: nodeLane(arena.classCount),
      attrName: attrLane(() => arena.attrName),
      attrNext: attrLane(() => arena.attrNext),
      attrStart: attrLane(() => arena.attrStart),
      attrLength: attrLane(() => arena.attrLength),
      classPool: arena.classPool.sublist(fromClass, arena.classPoolLength),
      closed: Int32List.fromList(closed),
      lateAttrs: Int32List.fromList(late),
      open: Int32List.fromList(openNow),
    );
  }

  /// The parser's id of the first node in this chunk.
  final int firstNode;

  /// The parser's slot of the first attribute in this chunk.
  final int firstAttr;

  /// Where [classPool] starts in the parser's class pool.
  final int firstClass;

  final Int32List tagAtom;
  final Int32List idAtom;
  final Int32List parentIdx;
  final Int32List sourceStart;
  final Int32List sourceLength;
  final Int32List sourceEnd;

  /// Each node's first attribute slot, or [DocumentArena.noNode].
  final Int32List nodeAttr;

  /// Where each node's class atoms start in the parser's class pool.
  final Int32List classStart;
  final Int32List classCount;

  final Int32List attrName;
  final Int32List attrNext;
  final Int32List attrStart;
  final Int32List attrLength;

  /// The class atoms the new nodes use, from the parser's pool at the
  /// length it had when the last chunk was taken.
  final Int32List classPool;

  /// `(node, sourceEnd)` pairs of elements sent before that closed since.
  final Int32List closed;

  /// `(node, slot)` pairs of attributes added to elements sent before.
  final Int32List lateAttrs;

  /// The parser's open elements, outermost first, once this chunk ends.
  final Int32List open;

  /// Number of nodes in the chunk.
  int get nodeCount => tagAtom.length;

  /// Number of attributes in the chunk.
  int get attrCount => attrName.length;

  /// One past the parser's id of the last node.
  int get endNode => firstNode + nodeCount;

  /// Rewrites atom ids at or past [from] to `map[id - from]`.
  void remapAtoms(int from, Int32List map) {
    void remap(Int32List lane) {
      for (var index = 0; index < lane.length; index++) {
        final atom = lane[index];
        if (atom >= from) lane[index] = map[atom - from];
      }
    }

    remap(tagAtom);
    remap(idAtom);
    remap(attrName);
    remap(classPool);
  }

  /// The attribute slot of the parser's [node] named [name], or
  /// [DocumentArena.noNode].
  int findAttribute(int node, int name) {
    var slot = nodeAttr[node - firstNode];
    while (slot != DocumentArena.noNode && slot >= firstAttr) {
      final local = slot - firstAttr;
      if (attrName[local] == name) return slot;
      slot = attrNext[local];
    }
    return DocumentArena.noNode;
  }
}
