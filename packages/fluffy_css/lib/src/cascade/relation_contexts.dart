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

  /// Whether any prefix is tracked.
  bool get isEmpty => _selectors.isEmpty;

  /// Forgets what was recorded and tracks [selectors] from now on.
  void reset(List<ComplexSelector> selectors) {
    _selectors
      ..clear()
      ..addAll(selectors);
    _keyLow.clear();
    _keyHigh.clear();
    _answers.clear();
    for (final selector in selectors) {
      final compound = selector.subject;
      var low = 0;
      var high = 0;
      void add(int atom) {
        low |= Bloom.low(atom);
        high |= Bloom.high(atom);
      }

      if (compound.tag >= 0) add(compound.tag);
      if (compound.id != 0) add(compound.id);
      compound.classes.forEach(add);
      _keyLow.add(low);
      _keyHigh.add(high);
    }
  }

  /// A number standing for prefix [index] that adds up without clashing for
  /// any realistic set of answers.
  static int _fingerprint(int index) =>
      ((index + 1) * 0x9E3779B1) & 0xFFFFFFFF | 1;

  /// Records the answers for [node] and returns whether they differ from the
  /// last time it was styled.
  bool update(int node) {
    final bloom = CandidateFilter.elementBloom(_arena, node);
    final nodeLow = bloom.$1;
    final nodeHigh = bloom.$2;
    var answers = 0;
    for (var index = 0; index < _selectors.length; index++) {
      if (_keyLow[index] & ~nodeLow != 0) continue;
      if (_keyHigh[index] & ~nodeHigh != 0) continue;
      if (_matcher.matches(_selectors[index], node)) {
        answers += _fingerprint(index);
      }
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
