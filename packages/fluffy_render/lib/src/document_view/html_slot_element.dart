import 'package:fluffy_core/fluffy_core.dart';

/// An element of a document a host may draw a widget for: its tag, its
/// attributes, its text and the markup it was parsed from.
///
/// The view asks about every element through one of these moved from node
/// to node, so it holds only for the call it is given to.
final class HtmlSlotElement {
  HtmlSlotElement(this.arena, this._node);

  final DocumentArena arena;
  int _node;

  /// The element's node in [arena].
  int get node => _node;

  /// Moves to the element [node], for the walk that asks about each.
  void moveTo(int node) => _node = node;

  /// The tag name, in lower case.
  String get tag => arena.atoms.resolve(arena.tagAtom[node]);

  /// The value of the attribute [name], or `null` when it has none.
  String? attribute(String name) =>
      arena.attribute(node, arena.atoms.intern(name));

  /// Every attribute, by name.
  Map<String, String> get attributes {
    final found = <String, String>{};
    var slot = arena.firstAttr[node];
    while (slot != DocumentArena.noNode) {
      final name = arena.atoms.resolve(arena.attrName[slot]);
      found.putIfAbsent(name, () => arena.attributeAt(slot));
      slot = arena.attrNext[slot];
    }
    return found;
  }

  /// The names in the `class` attribute.
  List<String> get classes => switch (attribute('class')) {
    null => const [],
    final value => [
      for (final name in value.split(RegExp(r'\s+')))
        if (name.isNotEmpty) name,
    ],
  };

  /// The text of the element and everything in it.
  String get text => arena.textContent(node);

  /// The element the parent of this one is, or `null` at the top.
  HtmlSlotElement? get parent {
    final parentNode = arena.parentIdx[node];
    if (parentNode == DocumentArena.noNode || !arena.isElement(parentNode)) {
      return null;
    }
    return HtmlSlotElement(arena, parentNode);
  }

  /// The first element inside this one, or `null`.
  HtmlSlotElement? get firstElementChild {
    var child = arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child)) return HtmlSlotElement(arena, child);
      child = arena.nextSiblingIdx[child];
    }
    return null;
  }

  /// Whether an element named [tagName] holds this one.
  bool isInside(String tagName) {
    for (var cursor = parent; cursor != null; cursor = cursor.parent) {
      if (cursor.tag == tagName) return true;
    }
    return false;
  }

  /// The markup the element was parsed from, its own tags included.
  String get source {
    final text = arena.sourceOf(arena.bufferId[node]);
    if (text == null) return '';
    final start = arena.sourceStart[node];
    final end = arena.sourceEnd[node];
    if (end <= start || end > text.length) return '';
    return text.slice(start, end);
  }
}
