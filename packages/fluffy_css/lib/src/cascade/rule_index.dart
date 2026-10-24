import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/parsing/parsing.dart';
import 'package:fluffy_css/src/selectors/selectors.dart';

/// A rule with its cascade sort key and whether its media conditions hold.
final class IndexedRule {
  IndexedRule(this.rule, this.origin, this.scope)
    : key =
          (origin << 60) |
          (_layerRank(rule.layer) << 52) |
          (rule.selector.specificity << 22) |
          (rule.order & 0x3FFFFF),
      subjectLow = _subjectBloom(rule.selector.subject.namesOnly, Bloom.low),
      subjectHigh = _subjectBloom(
        rule.selector.subject.namesOnly,
        Bloom.high,
      );

  /// The Bloom bits an element must carry to be the subject: its tag, id and
  /// classes are all required, so a missing bit rules the rule out.
  static int _subjectBloom(CompoundSelector subject, int Function(int) bits) {
    var mask = 0;
    if (subject.tag >= 0) mask |= bits(subject.tag);
    if (subject.id != 0) mask |= bits(subject.id);
    for (final name in subject.classes) {
      mask |= bits(name);
    }
    return mask;
  }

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

  /// The element Bloom words (see [Bloom]) the subject's own tag, id and
  /// classes require.
  final int subjectLow;
  final int subjectHigh;

  bool active = true;

  /// Whether the rule sits in several buckets, so one element can reach it
  /// more than once.
  bool multiBucket = false;

  /// The gather pass that last tried the rule, to skip a second visit.
  int lastGather = 0;
}

/// Rules bucketed by the most selective part of their subject, so an element
/// only tries rules that could name it: its id, one of its classes, its tag,
/// or a rule with none of those.
final class RuleIndex {
  final Map<int, List<IndexedRule>> byId = {};
  final Map<int, List<IndexedRule>> byClass = {};
  final Map<int, List<IndexedRule>> byTag = {};

  /// Rules whose subject is only an attribute selector, by attribute name.
  final Map<int, List<IndexedRule>> byAttribute = {};
  final List<IndexedRule> universal = [];
  final List<IndexedRule> _all = [];

  /// Rules whose subject is `:host`, by the shadow root they come from.
  final Map<int, List<IndexedRule>> hostRules = {};

  /// Rules ending in `::slotted()`.
  final List<IndexedRule> slottedRules = [];

  /// Rules ending in `::part()`.
  final List<IndexedRule> partRules = [];

  int get length => _all.length;

  /// Every rule added, in order.
  Iterable<IndexedRule> get entries => _all;

  void add(StyleRule rule, int origin, [int scope = 0]) =>
      addEntry(IndexedRule(rule, origin, scope));

  /// Files [entry], which another index may hold too.
  void addEntry(IndexedRule entry) {
    final rule = entry.rule;
    final scope = entry.scope;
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
    if (_addByKey(subject, entry)) return;
    if (subject.attributes.isNotEmpty) {
      byAttribute
          .putIfAbsent(subject.attributes.first.name, () => [])
          .add(entry);
      return;
    }
    if (_addByAlternatives(subject, entry)) return;
    // `:root` can only be the `html` element of an HTML page.
    final isRoot = subject.pseudos.any(
      (pseudo) => pseudo.kind == PseudoKind.root,
    );
    if (isRoot) {
      byTag.putIfAbsent(Atoms.html, () => []).add(entry);
      return;
    }
    universal.add(entry);
  }

  /// Files [entry] under the id, class or tag of [subject], if it has one.
  bool _addByKey(CompoundSelector subject, IndexedRule entry) {
    if (subject.id != 0) {
      byId.putIfAbsent(subject.id, () => []).add(entry);
      return true;
    }
    if (subject.classes.isNotEmpty) {
      byClass.putIfAbsent(subject.classes.first, () => []).add(entry);
      return true;
    }
    if (subject.tag >= 0) {
      byTag.putIfAbsent(subject.tag, () => []).add(entry);
      return true;
    }
    return false;
  }

  /// A subject made only of `:is()` or `:where()` is filed under each
  /// alternative's own key, provided every alternative has one.
  bool _addByAlternatives(CompoundSelector subject, IndexedRule entry) {
    PseudoSelector? choice;
    for (final pseudo in subject.pseudos) {
      if (pseudo.kind == PseudoKind.isMatch) choice = pseudo;
    }
    if (choice == null) return false;
    final alternatives = [
      for (final argument in choice.arguments) argument.subject,
    ];
    final keyed = alternatives.every(
      (alternative) =>
          alternative.id != 0 ||
          alternative.classes.isNotEmpty ||
          alternative.tag >= 0,
    );
    if (!keyed || alternatives.isEmpty) return false;
    entry.multiBucket = alternatives.length > 1;
    for (final alternative in alternatives) {
      _addByKey(alternative, entry);
    }
    return true;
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
