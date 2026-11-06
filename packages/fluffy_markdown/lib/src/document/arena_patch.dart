import 'package:fluffy_core/fluffy_core.dart';

/// Makes an arena show the tree built in another, when the two trees are
/// the same elements and only their text and where it comes from differ,
/// as most edits of a document's text leave them: the nodes stay, so what a
/// renderer kept of them stays, and only the text nodes whose text changed
/// are to be laid out again.
final class ArenaPatch {
  const ArenaPatch._();

  /// Copies into [target] the text and source ranges of [built], whose
  /// buffers map to [target]'s by [buffers]; returns the text nodes whose
  /// text changed, or `null`, changing nothing, when the trees differ.
  ///
  /// The text changed from [changeStart] to [changeEnd] of the text
  /// before, and what follows moved by [shift]: a span of the text outside
  /// that stretch that moved with it reads as it did, unread.
  static List<int>? apply(
    DocumentArena target,
    DocumentArena built,
    Map<int, int> buffers, {
    required int changeStart,
    required int changeEnd,
    required int shift,
  }) {
    bool sameSpan(int oldStart, int oldLength, int newStart, int newLength) {
      if (oldLength != newLength) return false;
      final before =
          oldStart + oldLength <= changeStart && newStart == oldStart;
      final after = oldStart >= changeEnd && newStart == oldStart + shift;
      return before || after;
    }

    bool sameText(int node) {
      final override = target.textOverrides[node];
      final builtOverride = built.textOverrides[node];
      if (override != null || builtOverride != null) {
        return target.textOf(node) == built.textOf(node);
      }
      final unread = sameSpan(
        target.sourceStart[node],
        target.sourceLength[node],
        built.sourceStart[node],
        built.sourceLength[node],
      );
      return unread || target.textOf(node) == built.textOf(node);
    }

    bool sameAttribute(int mine, int theirs) {
      final overridden =
          target.attrOverrides.containsKey(mine) ||
          built.attrOverrides.containsKey(theirs);
      final unread =
          !overridden &&
          sameSpan(
            target.attrStart[mine],
            target.attrLength[mine],
            built.attrStart[theirs],
            built.attrLength[theirs],
          );
      return unread || target.attributeAt(mine) == built.attributeAt(theirs);
    }

    final length = target.length;
    if (built.length != length) return null;
    final changed = <int>[];
    for (var node = 0; node < length; node++) {
      if (target.tagAtom[node] != built.tagAtom[node]) return null;
      if (target.parentIdx[node] != built.parentIdx[node]) return null;
      if (target.nextSiblingIdx[node] != built.nextSiblingIdx[node]) {
        return null;
      }
      if (!buffers.containsKey(built.bufferId[node])) return null;
      if (target.isElement(node)) {
        if (!_sameAttributes(target, built, node, buffers, sameAttribute)) {
          return null;
        }
        continue;
      }
      if (!sameText(node)) changed.add(node);
    }
    for (var node = 0; node < length; node++) {
      target
        ..bufferId[node] = buffers[built.bufferId[node]] ?? 0
        ..sourceStart[node] = built.sourceStart[node]
        ..sourceLength[node] = built.sourceLength[node]
        ..sourceEnd[node] = built.sourceEnd[node];
      switch (built.textOverrides[node]) {
        case final override?:
          target.textOverrides[node] = override;
        case null:
          target.textOverrides.remove(node);
      }
      if (target.isElement(node)) _copyAttributes(target, built, node, buffers);
    }
    return changed;
  }

  static bool _sameAttributes(
    DocumentArena target,
    DocumentArena built,
    int node,
    Map<int, int> buffers,
    bool Function(int mine, int theirs) same,
  ) {
    var mine = target.firstAttr[node];
    var theirs = built.firstAttr[node];
    while (mine != DocumentArena.noNode && theirs != DocumentArena.noNode) {
      if (target.attrName[mine] != built.attrName[theirs]) return false;
      if (!buffers.containsKey(built.attrBuffer[theirs])) return false;
      if (!same(mine, theirs)) return false;
      mine = target.attrNext[mine];
      theirs = built.attrNext[theirs];
    }
    return mine == DocumentArena.noNode && theirs == DocumentArena.noNode;
  }

  static void _copyAttributes(
    DocumentArena target,
    DocumentArena built,
    int node,
    Map<int, int> buffers,
  ) {
    var mine = target.firstAttr[node];
    var theirs = built.firstAttr[node];
    while (mine != DocumentArena.noNode && theirs != DocumentArena.noNode) {
      target
        ..attrBuffer[mine] = buffers[built.attrBuffer[theirs]] ?? 0
        ..attrStart[mine] = built.attrStart[theirs]
        ..attrLength[mine] = built.attrLength[theirs];
      switch (built.attrOverrides[theirs]) {
        case final override?:
          target.attrOverrides[mine] = override;
        case null:
          target.attrOverrides.remove(mine);
      }
      mine = target.attrNext[mine];
      theirs = built.attrNext[theirs];
    }
  }
}
