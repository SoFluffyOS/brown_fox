import 'package:fluffy_core/fluffy_core.dart';

/// Maps between positions in the source text and arena nodes, for the
/// preview's two-way inspector.
final class SourceMap {
  const SourceMap(this.arena, this.bufferId);

  final DocumentArena arena;

  /// The buffer the document was parsed from.
  final int bufferId;

  /// The deepest element whose source range contains [offset], or
  /// [DocumentArena.noNode] when the offset is outside every element.
  int elementAt(int offset) {
    var current = 0;
    var best = DocumentArena.noNode;
    while (true) {
      var next = DocumentArena.noNode;
      var child = arena.flatFirstChild(current);
      while (child != DocumentArena.noNode) {
        if (_contains(child, offset)) {
          next = child;
          break;
        }
        child = arena.flatNextSibling(child);
      }
      if (next == DocumentArena.noNode) return best;
      if (arena.isElement(next)) best = next;
      if (!arena.isElement(next)) return best;
      current = next;
    }
  }

  bool _contains(int node, int offset) {
    if (arena.bufferId[node] != bufferId) return false;
    return offset >= arena.sourceStart[node] && offset < arena.sourceEnd[node];
  }

  /// Where [node] starts in the source, or `-1` if a script made it.
  int startOf(int node) {
    if (arena.bufferId[node] != bufferId) return -1;
    return arena.sourceStart[node];
  }

  /// Where [node] ends in the source, or `-1`.
  int endOf(int node) {
    if (arena.bufferId[node] != bufferId) return -1;
    return arena.sourceEnd[node];
  }
}
