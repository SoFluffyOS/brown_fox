import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/cascade/predicate_table.dart';
import 'package:fluffy_css/src/cascade/signal_sets.dart';
import 'package:fluffy_css/src/selectors/selectors.dart';

/// Reads an element's answers to the [PredicateTable]: which attribute
/// selectors and pseudo-classes that some stable rule asks it hold. The set
/// of those that do is interned, so two elements with the same answers carry
/// the same small integer.
final class ElementSignals {
  ElementSignals(this._arena, this._matcher);

  final DocumentArena _arena;
  final SelectorMatcher _matcher;
  final SignalSets sets = SignalSets();
  final List<int> _scratch = [];
  final List<int> _active = [];
  final List<int> _names = [];
  var _stamps = <int>[];
  var _serial = 0;
  var _table = PredicateTable();

  /// Starts over with the predicates of [table], which must be frozen.
  void reset(PredicateTable table) {
    _table = table;
    _stamps = List<int>.filled(table.length, 0);
    _serial = 0;
    sets.clear();
  }

  /// Drops the interned sets; the ids handed out so far are void.
  void forgetSets() => sets.clear();

  /// The set of predicates that hold for [node], whose ancestors the filter
  /// at [bloom] in [words] describes. A predicate is read only when [node]
  /// carries a name its rule needs and the ancestors it needs may be there.
  int read(int node, Int32List words, int bloom) {
    final table = _table;
    if (table.length == 0) return 0;
    _serial++;
    _scratch.clear();
    _active.clear();
    _activate(table.triggeredBy(_arena.tagAtom[node]));
    final idAtom = _arena.idAtom[node];
    if (idAtom != 0) _activate(table.triggeredBy(idAtom));
    final classEnd = _arena.classStart[node] + _arena.classCount[node];
    for (var at = _arena.classStart[node]; at < classEnd; at++) {
      _activate(table.triggeredBy(_arena.classPool[at]));
    }
    _activate(table.pseudosAnywhere);
    for (final id in _active) {
      final pseudo = table.pseudoOf(id);
      if (pseudo == null) continue;
      if (!table.isLive(id, words, bloom)) continue;
      if (_holds(pseudo, node)) _scratch.add(id);
    }
    var slot = _arena.firstAttr[node];
    while (slot != DocumentArena.noNode) {
      final named = table.attributesNamed(_arena.attrName[slot]);
      if (named != null) _readAttribute(named, slot, words, bloom);
      slot = _arena.attrNext[slot];
    }
    return _intern();
  }

  void _activate(Int32List? ids) {
    if (ids == null) return;
    for (final id in ids) {
      if (_stamps[id] == _serial) continue;
      _stamps[id] = _serial;
      _active.add(id);
    }
  }

  void _readAttribute(Int32List named, int slot, Int32List words, int bloom) {
    final table = _table;
    String? raw;
    for (final id in named) {
      final selector = table.attributeOf(id);
      if (selector == null) continue;
      final asked = _stamps[id] == _serial || table.attributeIsAnywhere(id);
      if (!asked || !table.isLive(id, words, bloom)) continue;
      if (selector.operator == AttributeOperator.exists) {
        _scratch.add(id);
        continue;
      }
      final value = raw ??= _arena.attributeAt(slot);
      if (_matcher.attributeValueMatches(selector, value)) _scratch.add(id);
    }
  }

  bool _holds(PseudoSelector pseudo, int node) => switch (pseudo.kind) {
    PseudoKind.hover => _arena.stateFlags[node] & StateFlags.hover != 0,
    PseudoKind.active => _arena.stateFlags[node] & StateFlags.active != 0,
    PseudoKind.focus => _arena.stateFlags[node] & StateFlags.focus != 0,
    _ => _matcher.pseudoHolds(pseudo, node),
  };

  int _intern() {
    final count = _scratch.length;
    if (count == 0) return 0;
    _scratch.sort();
    return sets.intern(_scratch, count);
  }

  /// The members of [set] that an ancestor carrying the names of [node]
  /// can be asked, as a set of their own.
  int forAncestor(int set, int node) {
    if (set == 0) return 0;
    _names
      ..clear()
      ..add(_arena.tagAtom[node])
      ..add(_arena.idAtom[node]);
    final classEnd = _arena.classStart[node] + _arena.classCount[node];
    for (var at = _arena.classStart[node]; at < classEnd; at++) {
      _names.add(_arena.classPool[at]);
    }
    _scratch.clear();
    for (final id in sets.membersOf(set)) {
      if (_table.askedOfAncestor(id, _names)) _scratch.add(id);
    }
    return sets.intern(_scratch, _scratch.length);
  }
}
