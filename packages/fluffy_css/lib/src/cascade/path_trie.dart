import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/cascade/element_signals.dart';

/// Gives every distinct chain of ancestors, written as tag, id and classes
/// from the document down, one small integer. Two elements whose chains are
/// equal answer every selector that reads only tags, ids, classes and the
/// predicates of [ElementSignals] alike, so such answers are worked out once
/// per chain instead of once per element.
///
/// An element is recorded only by the names and predicates some selector can
/// ask of it, and an ancestor only by those a selector can ask of an
/// ancestor, so a class or id no rule mentions does not split a chain in two.
final class PathTrie {
  PathTrie(this._arena, this._signals) {
    _reset();
  }

  /// The id of the chain with nothing in it: the document.
  static const int root = 0;

  /// The id given below nodes whose chain cannot be trusted to describe them.
  static const int none = -1;

  final DocumentArena _arena;
  final ElementSignals _signals;
  final List<int> _parent = [];
  final List<int> _tag = [];
  final List<int> _id = [];
  final List<int> _signal = [];
  final List<int> _classStart = [];
  final List<int> _classCount = [];
  final List<int> _next = [];
  final List<int> _inner = [];
  final List<int> _classes = [];
  final Map<int, int> _heads = {};
  var _classBuffer = Int32List(16);
  var _own = Uint8List(0);
  var _relevant = Uint8List(0);

  /// How many distinct chains are known.
  int get length => _parent.length;

  /// Forgets every chain and sets which names selectors can ask of an
  /// element at all, [own], and of an ancestor, [relevant]: each holds a
  /// nonzero byte at every such atom.
  void reset(Uint8List own, Uint8List relevant) {
    _own = own;
    _relevant = relevant;
    _reset();
  }

  void _reset() {
    _parent
      ..clear()
      ..add(none);
    _tag
      ..clear()
      ..add(0);
    _id
      ..clear()
      ..add(0);
    _signal
      ..clear()
      ..add(0);
    _classStart
      ..clear()
      ..add(0);
    _classCount
      ..clear()
      ..add(0);
    _next
      ..clear()
      ..add(none);
    _inner
      ..clear()
      ..add(root);
    _classes.clear();
    _heads.clear();
  }

  bool _isRelevant(int atom) => atom < _relevant.length && _relevant[atom] != 0;

  bool _isOwn(int atom) => atom < _own.length && _own[atom] != 0;

  /// The chain [parent] followed by element [node]. [parent] is what
  /// [descent] gave for the element above, and [bloom] in [words] the
  /// ancestor filter at [node].
  int child(int parent, int node, Int32List words, int bloom) {
    if (parent == none) return none;
    final classStart = _arena.classStart[node];
    final classCount = _arena.classCount[node];
    final classPool = _arena.classPool;
    final tag = switch (_isOwn(_arena.tagAtom[node])) {
      true => _arena.tagAtom[node],
      false => 0,
    };
    final id = switch (_isOwn(_arena.idAtom[node])) {
      true => _arena.idAtom[node],
      false => 0,
    };
    if (_classBuffer.length < classCount) {
      _classBuffer = Int32List(classCount * 2);
    }
    final classes = _classBuffer;
    var count = 0;
    for (var at = 0; at < classCount; at++) {
      final name = classPool[classStart + at];
      if (_isOwn(name)) classes[count++] = name;
    }
    final signal = _signals.read(node, words, bloom, parent);
    final known = _find(parent, tag, id, signal, classes, count);
    if (known != none) return known;
    final created = _create(parent, tag, id, signal, classes, count);
    _setInner(created, node);
    return created;
  }

  /// The chain to hand to the children of the element [entry] ends in.
  int descent(int entry) {
    if (entry == none) return none;
    return _inner[entry];
  }

  int _hash(
    int parent,
    int tag,
    int id,
    int signal,
    List<int> classes,
    int count,
  ) {
    var hash = parent * 0x9E3779B1 + tag;
    hash = (((hash * 0x01000193) ^ id) * 0x01000193) ^ signal;
    for (var at = 0; at < count; at++) {
      hash = ((hash * 0x01000193) ^ classes[at]) & 0x3FFFFFFFFFFF;
    }
    return hash;
  }

  int _find(
    int parent,
    int tag,
    int id,
    int signal,
    List<int> classes,
    int count,
  ) {
    var found = _heads[_hash(parent, tag, id, signal, classes, count)] ?? none;
    while (found != none) {
      if (_matches(found, parent, tag, id, signal, classes, count)) {
        return found;
      }
      found = _next[found];
    }
    return none;
  }

  int _create(
    int parent,
    int tag,
    int id,
    int signal,
    List<int> classes,
    int count,
  ) {
    final hash = _hash(parent, tag, id, signal, classes, count);
    final created = _parent.length;
    _parent.add(parent);
    _tag.add(tag);
    _id.add(id);
    _signal.add(signal);
    _classStart.add(_classes.length);
    _classCount.add(count);
    for (var at = 0; at < count; at++) {
      _classes.add(classes[at]);
    }
    _next.add(_heads[hash] ?? none);
    _heads[hash] = created;
    _inner.add(created);
    return created;
  }

  /// Works out the entry that stands for [entry] when it is an ancestor:
  /// itself when everything in it is asked of ancestors somewhere, else the
  /// entry of only what is. [node] is an element with [entry]'s names.
  void _setInner(int entry, int node) {
    final parent = _parent[entry];
    final tag = _tag[entry];
    final id = _id[entry];
    final start = _classStart[entry];
    final count = _classCount[entry];
    final signal = _signal[entry];
    final keptSignal = _signals.forAncestor(signal, node);
    var keepsAll =
        (tag == 0 || _isRelevant(tag)) &&
        (id == 0 || _isRelevant(id)) &&
        keptSignal == signal;
    for (var at = 0; at < count && keepsAll; at++) {
      keepsAll = _isRelevant(_classes[start + at]);
    }
    if (keepsAll) return;
    final kept = <int>[
      for (var at = 0; at < count; at++)
        if (_isRelevant(_classes[start + at])) _classes[start + at],
    ];
    final keptTag = switch (_isRelevant(tag)) {
      true => tag,
      false => 0,
    };
    final keptId = switch (_isRelevant(id)) {
      true => id,
      false => 0,
    };
    final existing = _find(
      parent,
      keptTag,
      keptId,
      keptSignal,
      kept,
      kept.length,
    );
    if (existing != none) {
      _inner[entry] = existing;
      return;
    }
    _inner[entry] = _create(
      parent,
      keptTag,
      keptId,
      keptSignal,
      kept,
      kept.length,
    );
  }

  bool _matches(
    int entry,
    int parent,
    int tag,
    int id,
    int signal,
    List<int> classes,
    int count,
  ) {
    if (_parent[entry] != parent ||
        _tag[entry] != tag ||
        _id[entry] != id ||
        _signal[entry] != signal ||
        _classCount[entry] != count) {
      return false;
    }
    final own = _classStart[entry];
    for (var at = 0; at < count; at++) {
      if (_classes[own + at] != classes[at]) return false;
    }
    return true;
  }
}
