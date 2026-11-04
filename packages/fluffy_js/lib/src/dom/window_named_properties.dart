import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// `WindowProperties`, the prototype between `Window.prototype` and
/// `EventTarget.prototype` that answers a name with the document's elements
/// of that id, and the `embed`, `form`, `img` and `object` elements of that
/// name: one element, or a live `HTMLCollection` when several have it.
///
/// A name is answered only when nothing else on the window's prototype
/// chain has it, so a global, a `var` or a built-in always wins, as in
/// Chrome. The names are indexed once per tree or attribute change, so a
/// miss on the global (`typeof define`) costs a map lookup.
final class WindowNamedProperties extends JsObject {
  WindowNamedProperties(super.proto, this._ctx) {
    propShape = Shape.exotic;
    hidesFromEnumeration = true;
  }

  final DomContext _ctx;
  Map<String, List<int>> _index = const {};
  int _structure = -1;
  int _attributes = -1;

  /// What the window's name [key] stands for, or [missing].
  Object? named(String key) {
    if (key.isEmpty || key.startsWith('@@')) return missing;
    final nodes = _current()[key];
    if (nodes == null) return missing;
    if (nodes.length == 1) return _ctx.wrap(nodes.first);
    return _ctx.htmlCollection(() => _current()[key] ?? const []);
  }

  bool _inherited(String key) {
    final parent = proto;
    return parent != null && !identical(parent.lookup(key), missing);
  }

  @override
  Object? lookup(String key) {
    final own = rawGet(key);
    if (own != null || rawHas(key)) return own;
    final parent = proto;
    if (parent != null) {
      final inherited = parent.lookup(key);
      if (!identical(inherited, missing)) return inherited;
    }
    return named(key);
  }

  @override
  bool hasOwn(String key) {
    if (rawHas(key)) return true;
    if (_inherited(key)) return false;
    return !identical(named(key), missing);
  }

  @override
  Object? getOwn(String key) {
    if (rawHas(key)) return rawGet(key);
    if (_inherited(key)) return null;
    return switch (named(key)) {
      final Object? found when identical(found, missing) => null,
      final found => found,
    };
  }

  Map<String, List<int>> _current() {
    final arena = _ctx.arena;
    final structure = _ctx.treeStamp;
    final attributes = arena.attributeVersion;
    if (structure == _structure && attributes == _attributes) return _index;
    _structure = structure;
    _attributes = attributes;
    final objectTag = arena.atoms.lookup('object');
    final index = <String, List<int>>{};
    void add(String name, int node) {
      final list = index[name] ??= [];
      if (list.isEmpty || list.last != node) list.add(node);
    }

    for (final node in _ctx.elementsUnder(0)) {
      if (arena.attribute(node, Atoms.idAttr) case final id?
          when id.isNotEmpty) {
        add(id, node);
      }
      final tag = arena.tagAtom[node];
      final namesItself =
          tag == Atoms.form ||
          tag == Atoms.img ||
          tag == Atoms.embed ||
          (objectTag >= 0 && tag == objectTag);
      if (!namesItself) continue;
      if (arena.attribute(node, Atoms.name) case final name?
          when name.isNotEmpty) {
        add(name, node);
      }
    }
    return _index = index;
  }
}
