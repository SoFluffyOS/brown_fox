import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/cascade/rule_index.dart';

/// The names the subjects of rules that switched on or off with the media
/// environment carry: an element that has none of them matches none of
/// those rules, so its style cannot have changed with them.
final class SwitchedSubjects {
  SwitchedSubjects._();

  final Set<int> _tags = {};
  final Set<int> _ids = {};
  final Set<int> _classes = {};

  bool get isEmpty => _tags.isEmpty && _ids.isEmpty && _classes.isEmpty;

  /// One name of each subject of [rules], or `null` when a rule's subject
  /// names no tag, id or class, or the rule reaches elements through a
  /// shadow tree or a scope, which only restyling everything covers.
  static SwitchedSubjects? of(List<IndexedRule> rules) {
    final subjects = SwitchedSubjects._();
    for (final entry in rules) {
      final rule = entry.rule;
      if (entry.scope != 0 || rule.scope != null) return null;
      final selector = rule.selector;
      final throughShadow =
          selector.slotted.isNotEmpty ||
          selector.partNames.isNotEmpty ||
          selector.partPseudos.isNotEmpty;
      if (throughShadow) return null;
      final names = selector.subject.namesOnly;
      if (names.id != 0) {
        subjects._ids.add(names.id);
        continue;
      }
      if (names.classes.isNotEmpty) {
        subjects._classes.add(names.classes.first);
        continue;
      }
      if (names.tag < 0) return null;
      subjects._tags.add(names.tag);
    }
    return subjects;
  }

  /// Whether [node] carries one of the names, and so may match a rule that
  /// switched.
  bool mayMatch(DocumentArena arena, int node) {
    if (_tags.contains(arena.tagAtom[node])) return true;
    if (_ids.isNotEmpty && _ids.contains(arena.idAtom[node])) return true;
    if (_classes.isEmpty) return false;
    final start = arena.classStart[node];
    final end = start + arena.classCount[node];
    for (var index = start; index < end; index++) {
      if (_classes.contains(arena.classPool[index])) return true;
    }
    return false;
  }
}
