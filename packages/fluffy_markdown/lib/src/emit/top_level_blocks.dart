/// What the builder noted as it began each top-level block: the block, the
/// first node it made, the element it went into and how many footnote
/// references came before it, so an update can go on from one of them.
final class TopLevelBlocks {
  final List<int> block = [];
  final List<int> firstNode = [];
  final List<int> parent = [];
  final List<int> footnoteMark = [];

  int get length => block.length;

  void add({
    required int block,
    required int firstNode,
    required int parent,
    required int footnoteMark,
  }) {
    this.block.add(block);
    this.firstNode.add(firstNode);
    this.parent.add(parent);
    this.footnoteMark.add(footnoteMark);
  }

  /// Forgets the blocks from the [first]th on.
  void truncate(int first) {
    block.length = first;
    firstNode.length = first;
    parent.length = first;
    footnoteMark.length = first;
  }

  void clear() => truncate(0);
}
