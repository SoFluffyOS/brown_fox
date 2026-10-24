import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/selectors/selectors.dart';

/// Answers whether an element could be named by any of a set of compound
/// bases, using the same two-word Bloom keys as the ancestor filter so most
/// elements are turned away with a couple of integer operations.
final class CandidateFilter {
  CandidateFilter(this._arena, this._matcher);

  final DocumentArena _arena;
  final SelectorMatcher _matcher;
  final List<CompoundSelector> _bases = [];
  final List<int> _keyLow = [];
  final List<int> _keyHigh = [];
  var _matchesAll = false;

  /// Replaces the bases.
  void reset(List<CompoundSelector> bases) {
    _bases.clear();
    _keyLow.clear();
    _keyHigh.clear();
    _matchesAll = false;
    for (final base in bases) {
      var low = 0;
      var high = 0;
      void add(int atom) {
        low |= Bloom.low(atom);
        high |= Bloom.high(atom);
      }

      if (base.tag >= 0) add(base.tag);
      if (base.id != 0) add(base.id);
      base.classes.forEach(add);
      final names = base.attributes.isNotEmpty;
      if (low == 0 && high == 0 && !names) _matchesAll = true;
      _bases.add(base);
      _keyLow.add(low);
      _keyHigh.add(high);
    }
  }

  /// Whether [node] could match some base.
  bool mightMatch(int node) {
    if (_bases.isEmpty) return false;
    if (_matchesAll) return true;
    final bloom = elementBloom(_arena, node);
    final nodeLow = bloom.$1;
    final nodeHigh = bloom.$2;
    for (var index = 0; index < _bases.length; index++) {
      if (_keyLow[index] & ~nodeLow != 0) continue;
      if (_keyHigh[index] & ~nodeHigh != 0) continue;
      if (_matcher.compoundMatches(_bases[index], node)) return true;
    }
    return false;
  }

  /// The Bloom words of [node]'s own tag, id and classes.
  static (int, int) elementBloom(DocumentArena arena, int node) {
    var low = Bloom.low(arena.tagAtom[node]);
    var high = Bloom.high(arena.tagAtom[node]);
    final id = arena.idAtom[node];
    if (id != 0) {
      low |= Bloom.low(id);
      high |= Bloom.high(id);
    }
    final classEnd = arena.classStart[node] + arena.classCount[node];
    for (var index = arena.classStart[node]; index < classEnd; index++) {
      final atom = arena.classPool[index];
      low |= Bloom.low(atom);
      high |= Bloom.high(atom);
    }
    return (low, high);
  }
}
