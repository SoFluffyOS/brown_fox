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
    : _optgroupTag = optgroupTag,
      _stable = RuleIndex(optgroupTag: optgroupTag),
      _volatile = RuleIndex(optgroupTag: optgroupTag),
      _everything = RuleIndex(optgroupTag: optgroupTag);

  /// A set that reads [other]'s indexes as they are, the user-agent rules
  /// every document starts from, until something is filed into it or a rule
  /// switches with the environment: then it copies them first, each entry
  /// as [own] gives it (see [seedFrom]). A document with no sheets of its
  /// own, as most standalone pictures, never copies them.
  RuleSet.borrowing(RuleSet other, IndexedRule Function(IndexedRule) own)
    : _optgroupTag = other._optgroupTag,
      _stable = other._stable,
      _volatile = other._volatile,
      _everything = other._everything,
      _own = own;

  final int _optgroupTag;
  RuleIndex _stable;
  RuleIndex _volatile;
  RuleIndex _everything;

  /// How entries are copied when the borrowed indexes are, while they are
  /// borrowed; `null` once the indexes are this set's own.
  IndexedRule Function(IndexedRule)? _own;

  RuleIndex get stable => _stable;
  RuleIndex get volatile => _volatile;

  /// Every rule, for elements matched on their own. It shares its entries with
  /// the two halves, so one set of lookups serves where two would.
  RuleIndex get everything => _everything;
  final List<ChainMatches?> _byChain = [];

  /// Rules in the set.
  int get length => _stable.length + _volatile.length;

  /// Lets go of how borrowed indexes would be copied, for a set nothing
  /// changes any more and others borrow from: the copier is the engine's
  /// that made the set, which it would keep alive.
  void forgetCopier() => _own = null;

  /// Makes the indexes this set's own, copies of the borrowed ones.
  void _ownIndexes() {
    final own = _own;
    if (own == null) return;
    _own = null;
    final borrowed = (_stable, _volatile, _everything);
    _stable = RuleIndex(optgroupTag: _optgroupTag)..seedFrom(borrowed.$1, own);
    _volatile = RuleIndex(optgroupTag: _optgroupTag)
      ..seedFrom(borrowed.$2, own);
    _everything = RuleIndex(optgroupTag: _optgroupTag)
      ..seedFrom(borrowed.$3, own);
  }

  /// Files [rule] of [origin] and tree [scope], its sheet's rules starting
  /// at [base] in source order.
  void add(StyleRule rule, int origin, [int scope = 0, int base = 0]) {
    _ownIndexes();
    final isStable = scope == 0 && isPathStable(rule);
    final target = switch (isStable) {
      true => _stable,
      false => _volatile,
    };
    final entry = IndexedRule(rule, origin, scope, base);
    target.addEntry(entry);
    _everything.addEntry(entry);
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
    _ownIndexes();
    final entry = IndexedRule(rule, origin, scope, base);
    if (environment != null) {
      entry.active = rule.media.every(
        (condition) => condition.matches(environment),
      );
    }
    _volatile.addEntry(entry);
    _everything.addEntry(entry);
  }

  /// Re-evaluates media conditions; returns whether any rule switched, and
  /// adds those that did to [switched].
  bool applyEnvironment(
    MediaEnvironment environment, {
    List<IndexedRule>? switched,
  }) {
    final borrowed = _own != null;
    final switches =
        _stable.wouldSwitch(environment) || _volatile.wouldSwitch(environment);
    if (borrowed && !switches) return false;
    _ownIndexes();
    final stableChanged = _stable.applyEnvironment(
      environment,
      switched: switched,
    );
    final volatileChanged = _volatile.applyEnvironment(
      environment,
      switched: switched,
    );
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
    if (_volatile.length != 0) return false;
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
