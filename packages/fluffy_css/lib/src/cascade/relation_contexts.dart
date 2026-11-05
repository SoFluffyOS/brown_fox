import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/cascade/candidate_filter.dart';
import 'package:fluffy_css/src/selectors/selectors.dart';

/// Remembers, for the few elements that matter, which `:has()` and sibling
/// prefixes of the author rules they matched. When such an answer flips the
/// elements below must be restyled too, because rules like `.card:has(.on) a`
/// read it from there.
final class RelationContexts {
  RelationContexts(this._arena, this._matcher);

  final DocumentArena _arena;
  final SelectorMatcher _matcher;
  final List<ComplexSelector> _selectors = [];
  final List<int> _keyLow = [];
  final List<int> _keyHigh = [];
  final Map<int, int> _answers = {};

  /// Prefixes by one name their subject requires, and those that require no
  /// name, so an element only tries the prefixes that could name it.
  final Map<int, List<int>> _byName = {};
  final List<int> _unkeyed = [];

  /// Whether any prefix is tracked.
  bool get isEmpty => _selectors.isEmpty;

  /// Forgets the answers of the elements from [first] on, which the
  /// document dropped ([DocumentArena.truncate]).
  void forgetFrom(int first) =>
      _answers.removeWhere((node, _) => node >= first);

  /// Forgets what was recorded and tracks [selectors] from now on.
  void reset(List<ComplexSelector> selectors) {
    _selectors
      ..clear()
      ..addAll(selectors);
    _keyLow.clear();
    _keyHigh.clear();
    _answers.clear();
    _byName.clear();
    _unkeyed.clear();
    for (final selector in selectors) {
      final compound = selector.subject.namesOnly;
      var low = 0;
      var high = 0;
      void add(int atom) {
        low |= Bloom.low(atom);
        high |= Bloom.high(atom);
      }

      if (compound.tag >= 0) add(compound.tag);
      if (compound.id != 0) add(compound.id);
      compound.classes.forEach(add);
      final index = _keyLow.length;
      _keyLow.add(low);
      _keyHigh.add(high);
      final name = compound.carriedName;
      switch (name >= 0) {
        case true:
          (_byName[name] ??= []).add(index);
        case false:
          _unkeyed.add(index);
      }
    }
  }

  /// A number standing for prefix [index] that adds up without clashing for
  /// any realistic set of answers.
  static int _fingerprint(int index) =>
      ((index + 1) * 0x9E3779B1) & 0xFFFFFFFF | 1;

  int _tryAll(
    List<int>? indexes,
    int node,
    int nodeLow,
    int nodeHigh,
    Int32List words,
    int bloom,
  ) {
    if (indexes == null) return 0;
    var answers = 0;
    for (final index in indexes) {
      if (_keyLow[index] & ~nodeLow != 0) continue;
      if (_keyHigh[index] & ~nodeHigh != 0) continue;
      if (!_ancestorsMayMatch(_selectors[index].ancestorSlots, words, bloom)) {
        continue;
      }
      if (_matcher.matches(_selectors[index], node)) {
        answers += _fingerprint(index);
      }
    }
    return answers;
  }

  static bool _ancestorsMayMatch(List<int> slots, Int32List words, int bloom) {
    for (final slot in slots) {
      if (words[bloom + (slot >> 5)] & (1 << (slot & 31)) == 0) return false;
    }
    return true;
  }

  /// Records the answers for [node] and returns whether they differ from the
  /// last time it was styled.
  bool update(int node, Int32List words, int bloom) {
    final own = CandidateFilter.elementBloom(_arena, node);
    final nodeLow = own.$1;
    final nodeHigh = own.$2;
    var answers = _tryAll(_unkeyed, node, nodeLow, nodeHigh, words, bloom);
    answers += _tryAll(
      _byName[_arena.tagAtom[node]],
      node,
      nodeLow,
      nodeHigh,
      words,
      bloom,
    );
    final idAtom = _arena.idAtom[node];
    if (idAtom != 0) {
      answers += _tryAll(
        _byName[idAtom],
        node,
        nodeLow,
        nodeHigh,
        words,
        bloom,
      );
    }
    final classEnd = _arena.classStart[node] + _arena.classCount[node];
    final classStart = _arena.classStart[node];
    for (var at = classStart; at < classEnd; at++) {
      final name = _arena.classPool[at];
      // A class written twice must not count its prefixes twice.
      var repeated = false;
      for (var before = classStart; before < at && !repeated; before++) {
        repeated = _arena.classPool[before] == name;
      }
      if (repeated) continue;
      answers += _tryAll(_byName[name], node, nodeLow, nodeHigh, words, bloom);
    }
    final before = _answers[node] ?? 0;
    if (before == answers) return false;
    switch (answers == 0) {
      case true:
        _answers.remove(node);
      case false:
        _answers[node] = answers;
    }
    return true;
  }
}
