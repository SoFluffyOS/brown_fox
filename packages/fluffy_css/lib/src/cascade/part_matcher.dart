import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/cascade/rule_index.dart';
import 'package:fluffy_css/src/selectors/selectors.dart';

/// Finds the `::part()` rules that reach an element of a shadow tree: the
/// rules of the tree that holds its host, and of every tree further out that
/// the host forwards the part to with `exportparts`.
final class PartMatcher {
  PartMatcher(this._arena, this._matcher);

  final DocumentArena _arena;
  final SelectorMatcher _matcher;
  late final int _partAtom = _arena.atoms.intern('part');
  late final int _exportAtom = _arena.atoms.intern('exportparts');

  /// Calls [onMatch] for each rule of [rules] that styles [node].
  void collect(
    List<IndexedRule> rules,
    int node,
    void Function(IndexedRule entry) onMatch,
  ) {
    if (rules.isEmpty) return;
    final own = _arena.attribute(node, _partAtom);
    if (own == null) return;
    var names = _words(own);
    var cursor = node;
    while (names.isNotEmpty) {
      final host = _arena.shadow.hostOf(_arena.shadow.scopeOf(cursor));
      if (host == DocumentArena.noNode) return;
      final hostTree = _arena.shadow.scopeOf(host);
      for (final entry in rules) {
        if (!entry.active || entry.scope != hostTree) continue;
        final selector = entry.rule.selector;
        if (!selector.partNames.every(names.contains)) continue;
        _matcher.hostRoot = switch (hostTree) {
          0 => DocumentArena.noNode,
          _ => hostTree,
        };
        if (!_matcher.matches(selector, host)) continue;
        final pseudos = selector.partPseudos;
        if (pseudos.isNotEmpty && !_matcher.pseudosMatch(pseudos, node)) {
          continue;
        }
        onMatch(entry);
      }
      names = _exported(host, names);
      cursor = host;
    }
  }

  /// The names the host passes outward: each `inner` or `inner:outer` of its
  /// `exportparts` whose inner name is one of [names].
  List<String> _exported(int host, List<String> names) {
    final list = _arena.attribute(host, _exportAtom);
    if (list == null) return const [];
    final result = <String>[];
    for (final item in list.split(',')) {
      final pair = item.split(':');
      final inner = pair.first.trim();
      if (!names.contains(inner)) continue;
      final outer = switch (pair.length > 1) {
        true => pair[1].trim(),
        false => inner,
      };
      if (outer.isNotEmpty) result.add(outer);
    }
    return result;
  }

  static List<String> _words(String text) =>
      text.split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();
}
