import 'dart:typed_data';

/// The lanes a parse fills in a `DocumentArena`, as plain typed data, so a
/// document parsed on a worker isolate can be adopted by the isolate that
/// shows it.
///
/// Sent through a `SendPort` within the isolate group, the lists are copied
/// by the sending isolate and arrive as ordinary `Int32List`s at no cost to
/// the receiver. `TransferableTypedData` would arrive as views, which the hot
/// loops over the lanes would then see beside plain lists and slow down for.
final class ArenaLanes {
  const ArenaLanes({
    required this.nodeCount,
    required this.attrCount,
    required this.classPoolLength,
    required this.isLinear,
    required this.tagAtom,
    required this.idAtom,
    required this.parentIdx,
    required this.firstChildIdx,
    required this.lastChildIdx,
    required this.nextSiblingIdx,
    required this.prevSiblingIdx,
    required this.subtreeSize,
    required this.bufferId,
    required this.sourceStart,
    required this.sourceLength,
    required this.sourceEnd,
    required this.firstAttr,
    required this.classStart,
    required this.classCount,
    required this.attrName,
    required this.attrNext,
    required this.attrBuffer,
    required this.attrStart,
    required this.attrLength,
    required this.classPool,
    required this.idIndex,
  });

  /// Nodes, attributes and class atoms in use.
  final int nodeCount;
  final int attrCount;
  final int classPoolLength;
  final bool isLinear;

  final Int32List tagAtom;
  final Int32List idAtom;
  final Int32List parentIdx;
  final Int32List firstChildIdx;
  final Int32List lastChildIdx;
  final Int32List nextSiblingIdx;
  final Int32List prevSiblingIdx;
  final Int32List subtreeSize;
  final Int32List bufferId;
  final Int32List sourceStart;
  final Int32List sourceLength;
  final Int32List sourceEnd;
  final Int32List firstAttr;
  final Int32List classStart;
  final Int32List classCount;

  final Int32List attrName;
  final Int32List attrNext;
  final Int32List attrBuffer;
  final Int32List attrStart;
  final Int32List attrLength;

  final Int32List classPool;

  /// The id index as `(id atom, node)` pairs.
  final Int32List idIndex;

  /// Rewrites every atom id at or past [from] to `map[id - from]`, for lanes
  /// parsed against a table whose newer ids differ from the adopting one's.
  void remapAtoms(int from, Int32List map) {
    _remap(tagAtom, nodeCount, from, map);
    _remap(idAtom, nodeCount, from, map);
    _remap(attrName, attrCount, from, map);
    _remap(classPool, classPoolLength, from, map);
    for (var index = 0; index < idIndex.length; index += 2) {
      final atom = idIndex[index];
      if (atom >= from) idIndex[index] = map[atom - from];
    }
  }

  static void _remap(Int32List lane, int count, int from, Int32List map) {
    for (var index = 0; index < count; index++) {
      final atom = lane[index];
      if (atom >= from) lane[index] = map[atom - from];
    }
  }
}
