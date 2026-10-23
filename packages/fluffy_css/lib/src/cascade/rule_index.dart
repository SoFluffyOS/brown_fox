import 'package:fluffy_css/src/parsing/parsing.dart';

/// A rule with its cascade sort key and whether its media conditions hold.
final class IndexedRule {
  IndexedRule(this.rule, this.origin)
    : key =
          (origin << 52) |
          (rule.selector.specificity << 22) |
          (rule.order & 0x3FFFFF);

  final StyleRule rule;
  final int origin;

  /// `origin`, then specificity, then source order, packed so a plain
  /// integer sort is the cascade order.
  final int key;

  bool active = true;
}

/// Rules bucketed by the most selective part of their subject, so an element
/// only tries rules that could name it: its id, one of its classes, its tag,
/// or a rule with none of those.
final class RuleIndex {
  final Map<int, List<IndexedRule>> byId = {};
  final Map<int, List<IndexedRule>> byClass = {};
  final Map<int, List<IndexedRule>> byTag = {};
  final List<IndexedRule> universal = [];
  final List<IndexedRule> _all = [];

  int get length => _all.length;

  void add(StyleRule rule, int origin) {
    final entry = IndexedRule(rule, origin);
    _all.add(entry);
    final subject = rule.selector.subject;
    if (subject.id != 0) {
      byId.putIfAbsent(subject.id, () => []).add(entry);
      return;
    }
    if (subject.classes.isNotEmpty) {
      byClass.putIfAbsent(subject.classes.first, () => []).add(entry);
      return;
    }
    if (subject.tag >= 0) {
      byTag.putIfAbsent(subject.tag, () => []).add(entry);
      return;
    }
    universal.add(entry);
  }

  /// Re-evaluates every rule's media conditions and returns whether any rule
  /// switched on or off.
  bool applyEnvironment(MediaEnvironment environment) {
    var changed = false;
    for (final entry in _all) {
      final active = entry.rule.media.every(
        (condition) => condition.matches(environment),
      );
      if (active == entry.active) continue;
      entry.active = active;
      changed = true;
    }
    return changed;
  }
}
