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

  /// Ids of the predicates found to hold, and of those worth reading, for the
  /// element being read; [_held] and [_worth] say how many are filled.
  var _holding = Int32List(0);
  var _worthReading = Int32List(0);
  var _held = 0;
  var _worth = 0;

  /// Whether predicates may matter below a parent chain, by parent chain id:
  /// `1` yes, `2` no, `0` not known yet. `null` where none is kept.
  final List<Uint8List?> _liveUnder = [];
  Uint8List? _liveHere;

  /// Liveness is kept a byte per predicate per parent chain, for as many
  /// chains as fit in this many bytes; those past it work it out each time.
  /// A page with 274 predicates, past the 256 a chain kept at most before,
  /// worked out each one for every element.
  static const int _livenessBudget = 1 << 22;
  var _livenessBytes = 0;
  var _words = Int32List(0);
  var _bloom = 0;
  final List<int> _names = [];
  var _stamps = Int32List(0);
  var _serial = 0;
  var _table = PredicateTable();

  /// Starts over with the predicates of [table], which must be frozen.
  void reset(PredicateTable table) {
    _table = table;
    _stamps = Int32List(table.length);
    _holding = Int32List(table.length);
    _worthReading = Int32List(table.length);
    _serial = 0;
    _liveUnder.clear();
    _livenessBytes = 0;
    sets.clear();
  }

  /// Drops the interned sets; the ids handed out so far are void.
  void forgetSets() {
    _liveUnder.clear();
    _livenessBytes = 0;
    sets.clear();
  }

  /// The set of predicates that hold for [node], whose ancestors the filter
  /// at [bloom] in [words] describes. A predicate is read only when [node]
  /// carries a name its rule needs and the ancestors it needs may be there.
  /// [parent] is the chain above [node].
  int read(int node, Int32List words, int bloom, int parent) {
    final table = _table;
    if (table.length == 0) return 0;
    _serial++;
    _held = 0;
    _worth = 0;
    while (_liveUnder.length <= parent) {
      _liveUnder.add(null);
    }
    var here = _liveUnder[parent];
    if (here == null && _livenessBytes + table.length <= _livenessBudget) {
      here = _liveUnder[parent] = Uint8List(table.length);
      _livenessBytes += table.length;
    }
    _liveHere = here;
    _words = words;
    _bloom = bloom;
    _activate(table.triggeredBy(_arena.tagAtom[node]));
    final idAtom = _arena.idAtom[node];
    if (idAtom != 0) _activate(table.triggeredBy(idAtom));
    final classEnd = _arena.classStart[node] + _arena.classCount[node];
    for (var at = _arena.classStart[node]; at < classEnd; at++) {
      _activate(table.triggeredBy(_arena.classPool[at]));
    }
    _activate(table.pseudosAnywhere);
    for (var index = 0; index < _worth; index++) {
      final id = _worthReading[index];
      final pseudo = table.pseudoOf(id);
      if (pseudo == null) continue;
      if (!_isLive(id)) continue;
      if (_holds(pseudo, node)) _hold(id);
    }
    var slot = _arena.firstAttr[node];
    while (slot != DocumentArena.noNode) {
      final named = table.attributesNamed(_arena.attrName[slot]);
      if (named != null) _readAttribute(named, slot);
      slot = _arena.attrNext[slot];
    }
    return _intern();
  }

  void _hold(int id) {
    if (_held < _holding.length) _holding[_held++] = id;
  }

  /// Whether predicate [id] may matter below the parent chain being read.
  /// The answer holds for every element of that chain, so it is kept.
  bool _isLive(int id) {
    final here = _liveHere;
    if (here == null) return _table.isLive(id, _words, _bloom);
    final known = here[id];
    if (known != 0) return known == 1;
    final live = _table.isLive(id, _words, _bloom);
    here[id] = switch (live) {
      true => 1,
      false => 2,
    };
    return live;
  }

  void _activate(Int32List? ids) {
    if (ids == null) return;
    for (final id in ids) {
      if (_stamps[id] == _serial) continue;
      _stamps[id] = _serial;
      _worthReading[_worth++] = id;
    }
  }

  void _readAttribute(AttributePredicates named, int slot) {
    final table = _table;
    String? raw;
    for (final id in named.rest) {
      final selector = table.attributeOf(id);
      if (selector == null || !_isAsked(id)) continue;
      if (selector.operator == AttributeOperator.exists) {
        _hold(id);
        continue;
      }
      final value = raw ??= _arena.attributeAt(slot);
      if (_matcher.attributeValueMatches(selector, value)) _hold(id);
    }
    // `=` predicates hold only for the value they name: one lookup each.
    if (named.exact.isNotEmpty) {
      final value = raw ??= _arena.attributeAt(slot);
      _holdAsked(named.exact[value]);
    }
    if (named.folded.isNotEmpty) {
      final value = raw ??= _arena.attributeAt(slot);
      _holdAsked(named.folded[value.toLowerCase()]);
    }
  }

  /// Whether attribute predicate [id] is asked of the element being read and
  /// may matter below its parent chain.
  bool _isAsked(int id) {
    final asked = _stamps[id] == _serial || _table.attributeIsAnywhere(id);
    return asked && _isLive(id);
  }

  void _holdAsked(Int32List? ids) {
    if (ids == null) return;
    for (final id in ids) {
      if (_isAsked(id)) _hold(id);
    }
  }

  bool _holds(PseudoSelector pseudo, int node) => switch (pseudo.kind) {
    PseudoKind.hover => _arena.stateFlags[node] & StateFlags.hover != 0,
    PseudoKind.active => _arena.stateFlags[node] & StateFlags.active != 0,
    PseudoKind.focus => _arena.stateFlags[node] & StateFlags.focus != 0,
    _ => _matcher.pseudoHolds(pseudo, node),
  };

  int _intern() {
    if (_held == 0) return 0;
    // A handful of ids: insertion sort.
    for (var index = 1; index < _held; index++) {
      final id = _holding[index];
      var cursor = index - 1;
      while (cursor >= 0 && _holding[cursor] > id) {
        _holding[cursor + 1] = _holding[cursor];
        cursor--;
      }
      _holding[cursor + 1] = id;
    }
    return sets.intern(_holding, _held);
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
    _held = 0;
    for (final id in sets.membersOf(set)) {
      if (_table.askedOfAncestor(id, _names)) _hold(id);
    }
    return sets.intern(_holding, _held);
  }
}
