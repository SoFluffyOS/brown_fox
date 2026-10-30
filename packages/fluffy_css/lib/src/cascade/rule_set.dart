import 'package:fluffy_css/src/cascade/rule_index.dart';
import 'package:fluffy_css/src/cascade/stable_rules.dart';
import 'package:fluffy_css/src/parsing/parsing.dart';

/// The rules that matched an element chain, in cascade order.
final class ChainMatches {
  ChainMatches(this.keys, this.blocks);

  final List<int> keys;
  final List<DeclarationBlock> blocks;
}

/// Rules split by whether they read more than an element's chain of tags,
/// ids and classes. The stable half is matched once per chain and remembered
/// by chain id; the volatile half is matched for every element.
final class RuleSet {
  RuleSet({int optgroupTag = -1})
    : stable = RuleIndex(optgroupTag: optgroupTag),
      volatile = RuleIndex(optgroupTag: optgroupTag),
      everything = RuleIndex(optgroupTag: optgroupTag);

  final RuleIndex stable;
  final RuleIndex volatile;

  /// Every rule, for elements matched on their own. It shares its entries with
  /// the two halves, so one set of lookups serves where two would.
  final RuleIndex everything;
  final List<ChainMatches?> _byChain = [];

  /// Rules in the set.
  int get length => stable.length + volatile.length;

  /// Starts this set, still empty, as a copy of [other], each entry as
  /// [own] gives it; see [RuleIndex.seedFrom].
  void seedFrom(RuleSet other, IndexedRule Function(IndexedRule) own) {
    stable.seedFrom(other.stable, own);
    volatile.seedFrom(other.volatile, own);
    everything.seedFrom(other.everything, own);
  }

  /// Files [rule] of [origin] and tree [scope], its sheet's rules starting
  /// at [base] in source order.
  void add(StyleRule rule, int origin, [int scope = 0, int base = 0]) {
    final isStable = scope == 0 && isPathStable(rule);
    final target = switch (isStable) {
      true => stable,
      false => volatile,
    };
    final entry = IndexedRule(rule, origin, scope, base);
    target.addEntry(entry);
    everything.addEntry(entry);
  }

  /// Files [rule] as [add] does, but as one matched for every element even
  /// when it reads only an element's chain, so the chains remembered stay
  /// as they are.
  void addVolatile(
    StyleRule rule,
    int origin, [
    int scope = 0,
    int base = 0,
    MediaEnvironment? environment,
  ]) {
    final entry = IndexedRule(rule, origin, scope, base);
    if (environment != null) {
      entry.active = rule.media.every(
        (condition) => condition.matches(environment),
      );
    }
    volatile.addEntry(entry);
    everything.addEntry(entry);
  }

  /// Re-evaluates media conditions; returns whether any rule switched.
  bool applyEnvironment(MediaEnvironment environment) {
    final stableChanged = stable.applyEnvironment(environment);
    final volatileChanged = volatile.applyEnvironment(environment);
    if (!stableChanged && !volatileChanged) return false;
    forgetChains();
    return true;
  }

  /// What the stable rules matched for [chain], if worked out already.
  ChainMatches? matchesOf(int chain) {
    if (chain < 0 || chain >= _byChain.length) return null;
    return _byChain[chain];
  }

  /// Whether no rule of the set can match an element of [chain]: the stable
  /// ones are known to match nothing and there are no others.
  bool knownEmpty(int chain) {
    if (volatile.length != 0) return false;
    final known = matchesOf(chain);
    return known != null && known.keys.isEmpty;
  }

  void remember(int chain, ChainMatches matches) {
    while (_byChain.length <= chain) {
      _byChain.add(null);
    }
    _byChain[chain] = matches;
  }

  void forgetChains() => _byChain.clear();
}
