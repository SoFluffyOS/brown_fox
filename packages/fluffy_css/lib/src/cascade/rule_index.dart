import 'package:fluffy_css/src/parsing/parsing.dart';
import 'package:fluffy_css/src/selectors/selectors.dart';

/// A rule with its cascade sort key and whether its media conditions hold.
final class IndexedRule {
  IndexedRule(this.rule, this.origin, this.scope)
    : key =
          (origin << 60) |
          (_layerRank(rule.layer) << 52) |
          (rule.selector.specificity << 22) |
          (rule.order & 0x3FFFFF);

  /// Unlayered rules rank above every layer, later layers above earlier.
  static int _layerRank(int layer) => switch (layer) {
    0 => 255,
    _ => layer.clamp(1, 254),
  };

  final StyleRule rule;
  final int origin;

  /// The tree the rule's sheet belongs to: `0` for the document, or the
  /// shadow root whose `<style>` it came from.
  final int scope;

  /// `origin`, then layer, then specificity, then source order, packed so a
  /// plain integer sort is the cascade order.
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

  /// Rules whose subject is `:host`, by the shadow root they come from.
  final Map<int, List<IndexedRule>> hostRules = {};

  /// Rules ending in `::slotted()`.
  final List<IndexedRule> slottedRules = [];

  /// Rules ending in `::part()`.
  final List<IndexedRule> partRules = [];

  int get length => _all.length;

  void add(StyleRule rule, int origin, [int scope = 0]) {
    final entry = IndexedRule(rule, origin, scope);
    _all.add(entry);
    if (rule.selector.pseudoElement == PseudoElement.slotted) {
      slottedRules.add(entry);
      return;
    }
    if (rule.selector.pseudoElement == PseudoElement.part) {
      partRules.add(entry);
      return;
    }
    if (rule.selector.subjectIsHost) {
      hostRules.putIfAbsent(scope, () => []).add(entry);
      return;
    }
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
