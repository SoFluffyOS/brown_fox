import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/src/parser/formatting_tags.dart';
import 'package:fluffy_html/src/parser/tag_rules.dart';

/// Where a parsed document can take new markup that shares a beginning with
/// the markup it was parsed from, as a reply streamed into a page grows at
/// its end: the children of the body that the new markup parses to the same
/// nodes keep theirs, and the parse goes on from the first that does not
/// ([HtmlParser.resume]).
///
/// A child is kept when it ends before the first character that differs and
/// nothing that follows can reach into it: an element closed by its own end
/// tag, a void element, text that the next tag ended, or a comment. An
/// element closed only by what came after it, or by the end of the markup,
/// is parsed again with what follows, and so is one holding a formatting
/// element closed before its end tag, which text after it is set in again.
abstract final class TailCut {
  /// The first child of the body of the document [root], parsed from
  /// [before], that [after] must parse again, or [DocumentArena.noNode]
  /// when the change reaches past the body's children or the arena can no
  /// longer be cut ([DocumentArena.canTruncate]).
  static int find(
    DocumentArena arena,
    int root,
    SourceText before,
    SourceText after,
  ) {
    final body = _bodyOf(arena, root);
    if (body == DocumentArena.noNode) return DocumentArena.noNode;
    final shared = sharedLength(before, after);
    final kinds = FormattingTags(arena.atoms);
    var child = arena.firstChildIdx[body];
    while (child != DocumentArena.noNode &&
        _keeps(arena, kinds, child, before, shared)) {
      child = arena.nextSiblingIdx[child];
    }
    if (child == DocumentArena.noNode) return DocumentArena.noNode;
    if (arena.sourceStart[child] > shared) return DocumentArena.noNode;
    if (!arena.canTruncate(child)) return DocumentArena.noNode;
    return child;
  }

  /// How many code units [a] and [b] share from their start.
  static int sharedLength(SourceText a, SourceText b) {
    final end = switch (a.length < b.length) {
      true => a.length,
      false => b.length,
    };
    for (var index = 0; index < end; index++) {
      if (a.codeUnitAt(index) != b.codeUnitAt(index)) return index;
    }
    return end;
  }

  static int _bodyOf(DocumentArena arena, int root) {
    for (final node in arena.descendants(root)) {
      if (arena.tagAtom[node] == Atoms.body) return node;
    }
    return DocumentArena.noNode;
  }

  static bool _keeps(
    DocumentArena arena,
    FormattingTags kinds,
    int node,
    SourceText before,
    int shared,
  ) {
    final end = arena.sourceEnd[node];
    if (end >= shared) return false;
    final tag = arena.tagAtom[node];
    if (!arena.isElement(node)) return true;
    if (TagRules.isVoid(tag)) return true;
    if (!_endsWithEndTag(arena.atoms.resolve(tag), before, end)) return false;
    for (final inner in arena.descendants(node)) {
      final innerTag = arena.tagAtom[inner];
      if (!kinds.isFormatting(innerTag)) continue;
      final closed = _endsWithEndTag(
        arena.atoms.resolve(innerTag),
        before,
        arena.sourceEnd[inner],
      );
      if (!closed) return false;
    }
    return true;
  }

  /// Whether the text before [end] is `</name>`, in any case.
  static bool _endsWithEndTag(String name, SourceText text, int end) {
    final start = end - name.length - 3;
    if (start < 0) return false;
    const lessThan = 0x3C;
    const slash = 0x2F;
    const greaterThan = 0x3E;
    if (text.codeUnitAt(start) != lessThan ||
        text.codeUnitAt(start + 1) != slash ||
        text.codeUnitAt(end - 1) != greaterThan) {
      return false;
    }
    for (var index = 0; index < name.length; index++) {
      final unit = text.codeUnitAt(start + 2 + index);
      final lower = switch (unit >= 0x41 && unit <= 0x5A) {
        true => unit + 0x20,
        false => unit,
      };
      if (lower != name.codeUnitAt(index)) return false;
    }
    return true;
  }
}
