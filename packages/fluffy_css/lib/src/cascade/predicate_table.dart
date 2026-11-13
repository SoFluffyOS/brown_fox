import 'dart:typed_data';

import 'package:fluffy_css/src/selectors/selectors.dart';

/// The questions stable rules ask of an element beyond its names: an
/// attribute selector, or a pseudo-class such as `:first-child`. An element's
/// answers are worked out once per pass and make part of its chain, so rules
/// reading them can still be matched once per chain.
///
/// A question is asked of an element only when it could change what some
/// rule does: the element carries a name the rule's compound requires, and
/// the ancestors the rule needs are there.
final class PredicateTable {
  final List<AttributeSelector?> _attributes = [];
  final List<PseudoSelector?> _pseudos = [];

  /// Whether some rule asks it without needing anything of the element's
  /// ancestors, so no filter may skip it.
  final List<bool> _alwaysAsked = [];
  final List<List<List<int>>> _ruleSlots = [];
  final List<Set<int>> _ancestorTriggers = [];
  final List<bool> _askedOfAncestor = [];
  final Map<Object, int> _ids = {};
  final Map<int, Set<int>> _ownByAtom = {};
  final Map<int, Set<int>> _byAttribute = {};
  final Set<int> _pseudosAnywhere = {};
  final Set<int> _attributesAnywhere = {};

  var _frozenOwn = <Int32List?>[];
  var _frozenAttributes = <AttributePredicates?>[];
  var _frozenPseudosAnywhere = Int32List(0);
  var _frozenAttributesAnywhere = Uint8List(0);

  /// How many predicates are known.
  int get length => _attributes.length;

  /// Registers an attribute selector read of elements carrying [trigger], or
  /// of every element when it is `-1`, by a rule that needs [ancestorSlots]
  /// of the ancestor filter above the element it asks about.
  void addAttribute(
    AttributeSelector selector, {
    required int trigger,
    required bool onAncestor,
    required List<int> ancestorSlots,
  }) {
    final key = (
      selector.name,
      selector.operator.index,
      selector.value,
      selector.ignoreCase,
    );
    final id = _register(key, trigger, onAncestor, ancestorSlots, () {
      _attributes.add(selector);
      _pseudos.add(null);
    });
    (_byAttribute[selector.name] ??= {}).add(id);
    switch (trigger) {
      case < 0:
        _attributesAnywhere.add(id);
      default:
        (_ownByAtom[trigger] ??= {}).add(id);
    }
  }

  /// Registers a pseudo-class, read in the same way.
  void addPseudo(
    PseudoSelector pseudo, {
    required int trigger,
    required bool onAncestor,
    required List<int> ancestorSlots,
  }) {
    final Object key = switch (pseudo.kind) {
      PseudoKind.has || PseudoKind.lang || PseudoKind.dir => pseudo,
      _ => (pseudo.kind.index, pseudo.stepA, pseudo.offsetB),
    };
    final id = _register(key, trigger, onAncestor, ancestorSlots, () {
      _attributes.add(null);
      _pseudos.add(pseudo);
    });
    switch (trigger) {
      case < 0:
        _pseudosAnywhere.add(id);
      default:
        (_ownByAtom[trigger] ??= {}).add(id);
    }
  }

  int _register(
    Object key,
    int trigger,
    bool onAncestor,
    List<int> ancestorSlots,
    void Function() create,
  ) {
    var id = _ids[key];
    if (id == null) {
      id = _attributes.length;
      create();
      _alwaysAsked.add(false);
      _ruleSlots.add([]);
      _ancestorTriggers.add({});
      _askedOfAncestor.add(false);
      _ids[key] = id;
    }
    if (onAncestor) {
      _askedOfAncestor[id] = true;
      _ancestorTriggers[id].add(trigger);
    }
    switch (ancestorSlots.isEmpty) {
      case true:
        _alwaysAsked[id] = true;
      case false:
        _ruleSlots[id].add(ancestorSlots);
    }
    return id;
  }

  /// Builds the lookup lists, once every rule has been registered. [atoms] is
  /// the number of atoms in the document's table.
  void freeze(int atoms) {
    Int32List list(Set<int> ids) => Int32List.fromList(ids.toList()..sort());
    List<Int32List?> byAtom(Map<int, Set<int>> source) {
      final table = List<Int32List?>.filled(atoms, null);
      source.forEach((atom, ids) {
        if (atom < atoms) table[atom] = list(ids);
      });
      return table;
    }

    _frozenOwn = byAtom(_ownByAtom);
    _frozenAttributes = List<AttributePredicates?>.filled(atoms, null);
    _byAttribute.forEach((atom, ids) {
      if (atom < atoms) _frozenAttributes[atom] = _group(list(ids));
    });
    _frozenPseudosAnywhere = list(_pseudosAnywhere);
    _frozenAttributesAnywhere = Uint8List(length);
    for (final id in _attributesAnywhere) {
      _frozenAttributesAnywhere[id] = 1;
    }
  }

  /// [ids], attribute predicates of one name, split by how a value is tested.
  AttributePredicates _group(Int32List ids) {
    final exact = <String, List<int>>{};
    final folded = <String, List<int>>{};
    final rest = <int>[];
    for (final id in ids) {
      final selector = _attributes[id];
      if (selector == null) continue;
      switch ((selector.operator, selector.ignoreCase)) {
        case (AttributeOperator.equals, false):
          (exact[selector.value] ??= []).add(id);
        case (AttributeOperator.equals, true):
          (folded[selector.value.toLowerCase()] ??= []).add(id);
        default:
          rest.add(id);
      }
    }
    Map<String, Int32List> frozen(Map<String, List<int>> source) => {
      for (final MapEntry(:key, :value) in source.entries)
        key: Int32List.fromList(value),
    };
    return AttributePredicates(
      exact: frozen(exact),
      folded: frozen(folded),
      rest: Int32List.fromList(rest),
    );
  }

  /// The attribute predicates for attribute name [name], or `null`.
  AttributePredicates? attributesNamed(int name) {
    if (name >= _frozenAttributes.length) return null;
    return _frozenAttributes[name];
  }

  /// The pseudo-class and attribute predicates read of an element carrying
  /// [atom].
  Int32List? triggeredBy(int atom) {
    if (atom >= _frozenOwn.length) return null;
    return _frozenOwn[atom];
  }

  /// The pseudo-class predicates read of every element.
  Int32List get pseudosAnywhere => _frozenPseudosAnywhere;

  /// Whether attribute predicate [id] is read of every element that has the
  /// attribute, whatever its names.
  bool attributeIsAnywhere(int id) => _frozenAttributesAnywhere[id] != 0;

  /// Whether predicate [id] may matter for an element whose ancestors are
  /// summarized by the filter at [bloom] in [words], given that rules need
  /// ancestors with certain bits.
  bool isLive(int id, Int32List words, int bloom) {
    if (_alwaysAsked[id]) return true;
    for (final slots in _ruleSlots[id]) {
      var present = true;
      for (final slot in slots) {
        if (words[bloom + (slot >> 5)] & (1 << (slot & 31)) == 0) {
          present = false;
          break;
        }
      }
      if (present) return true;
    }
    return false;
  }

  /// Whether predicate [id] is asked of an ancestor carrying the given names.
  bool askedOfAncestor(int id, Iterable<int> names) {
    if (!_askedOfAncestor[id]) return false;
    final triggers = _ancestorTriggers[id];
    if (triggers.contains(-1)) return true;
    for (final name in names) {
      if (triggers.contains(name)) return true;
    }
    return false;
  }

  AttributeSelector? attributeOf(int id) => _attributes[id];

  PseudoSelector? pseudoOf(int id) => _pseudos[id];
}

/// The attribute predicates of one attribute name. An element's value is
/// looked up once in [exact] and [folded] instead of being compared with
/// each `=` predicate: the `type` of an input is asked by some twenty rules.
final class AttributePredicates {
  AttributePredicates({
    required this.exact,
    required this.folded,
    required this.rest,
  });

  /// `[name=value]` predicates, by their value.
  final Map<String, Int32List> exact;

  /// `[name=value i]` predicates, by their value in lower case.
  final Map<String, Int32List> folded;

  /// The others, whose value is tested one by one (or not read: `[name]`).
  final Int32List rest;
}
