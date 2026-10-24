import 'dart:typed_data';

/// Interns sets of small integers, each kept as a sorted list, and hands out
/// one id per distinct set. Id `0` is the empty set.
final class SignalSets {
  SignalSets() {
    clear();
  }

  final List<Int32List> _members = [];
  final Map<int, List<int>> _byHash = {};

  void clear() {
    _members
      ..clear()
      ..add(Int32List(0));
    _byHash.clear();
  }

  /// The members of set [id], ascending.
  Int32List membersOf(int id) => _members[id];

  /// The id of the set [sorted] holds in its first [count] entries.
  int intern(List<int> sorted, int count) {
    if (count == 0) return 0;
    var hash = count;
    for (var at = 0; at < count; at++) {
      hash = ((hash * 0x01000193) ^ sorted[at]) & 0x3FFFFFFFFFFF;
    }
    final bucket = _byHash[hash];
    if (bucket != null) {
      for (final candidate in bucket) {
        if (_same(_members[candidate], sorted, count)) return candidate;
      }
    }
    final id = _members.length;
    _members.add(Int32List.fromList(sorted.sublist(0, count)));
    (_byHash[hash] ??= []).add(id);
    return id;
  }

  static bool _same(Int32List members, List<int> sorted, int count) {
    if (members.length != count) return false;
    for (var at = 0; at < count; at++) {
      if (members[at] != sorted[at]) return false;
    }
    return true;
  }
}
