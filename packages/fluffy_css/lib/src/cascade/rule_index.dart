import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/cascade/cascade_key.dart';
import 'package:fluffy_css/src/parsing/parsing.dart';
import 'package:fluffy_css/src/selectors/selectors.dart';

/// A rule with its cascade sort key and whether its media conditions hold.
final class IndexedRule {
  IndexedRule(this.rule, this.origin, this.scope, [int base = 0])
    : key = CascadeKey.of(
        origin: origin,
        layerRank: _layerRank(rule.layer),
        specificity: rule.selector.specificity,
        order: base + rule.order,
      ),
      subjectLow = _subjectBloom(rule.selector.subject.namesOnly, Bloom.low),
      subjectHigh = _subjectBloom(
        rule.selector.subject.namesOnly,
        Bloom.high,
      ) {
    made++;
  }

  /// Entries made by filing a rule since the process started, copies left
  /// out; for tests and profiling.
  static int made = 0;

  /// A copy of [other] whose own state, [active], [multiBucket] and
  /// [lastGather], starts as [other]'s and then goes its own way.
  IndexedRule.copyOf(IndexedRule other)
    : rule = other.rule,
      origin = other.origin,
      scope = other.scope,
      key = other.key,
      subjectLow = other.subjectLow,
      subjectHigh = other.subjectHigh,
      active = other.active,
      multiBucket = other.multiBucket;

  /// Whether an engine changes this entry as it matches: one filed in more
  /// than one bucket marks the gather that met it, and one under media
  /// conditions switches with the environment. Others can be shared by
  /// every engine.
  bool get changesInUse => multiBucket || rule.media.isNotEmpty;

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

  /// The rule's place in the cascade (see [CascadeKey]).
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

/// Where a rule is filed: under a name or state the subject must carry.
typedef _Key = ({int kind, int atom});

void _copyBuckets(
  Map<int, List<IndexedRule>> from,
  Map<int, List<IndexedRule>> into,
  IndexedRule Function(IndexedRule) own,
) {
  for (final MapEntry(:key, :value) in from.entries) {
    into[key] = [for (final entry in value) own(entry)];
  }
}

const int _id = 0;
const int _class = 1;
const int _tag = 2;
const int _attribute = 3;
const int _state = 4;

void _append(
  Map<int, List<IndexedRule>> bucket,
  int atom,
  IndexedRule entry,
) {
  final rules = bucket.putIfAbsent(atom, () => []);
  // An `:is()` whose alternatives share a key files the rule once. Indexed
  // rather than `last`, which on a list of a kind the compiler cannot tell
  // keeps `last` of every typed list in an app.
  if (rules.isNotEmpty && identical(rules[rules.length - 1], entry)) return;
  rules.add(entry);
}

/// Rules filed under a name the subject's parent must carry.
final class ParentBuckets {
  final Map<int, List<IndexedRule>> byId = {};
  final Map<int, List<IndexedRule>> byClass = {};
  final Map<int, List<IndexedRule>> byTag = {};
  final Map<int, List<IndexedRule>> byAttribute = {};

  /// [RuleIndex.attributeBit]s of the names [byAttribute] holds.
  int attributeMask = 0;

  /// Whether any rule is filed here.
  bool isEmpty = true;

  /// Starts these buckets as copies of [other]'s, each entry as [own]
  /// gives it.
  void seedFrom(ParentBuckets other, IndexedRule Function(IndexedRule) own) {
    _copyBuckets(other.byId, byId, own);
    _copyBuckets(other.byClass, byClass, own);
    _copyBuckets(other.byTag, byTag, own);
    _copyBuckets(other.byAttribute, byAttribute, own);
    attributeMask = other.attributeMask;
    isEmpty = other.isEmpty;
  }

  void _file(_Key key, IndexedRule entry) {
    isEmpty = false;
    final bucket = switch (key.kind) {
      _id => byId,
      _class => byClass,
      _tag => byTag,
      _ => byAttribute,
    };
    if (key.kind == _attribute) {
      attributeMask |= RuleIndex.attributeBit(key.atom);
    }
    _append(bucket, key.atom, entry);
  }
}

/// Rules bucketed by what their subject must carry, so an element only tries
/// rules that could name it: its id, one of its classes, its tag, one of its
/// attributes, one of its states, or, when the subject requires none of
/// those, the universal bucket. A subject that names nothing itself is
/// keyed by what its pseudo-classes require (`:hover` a state, `:checked`
/// an `input` or `option`, `:link` an `a`) or by the keys of every
/// alternative of an `:is()` or `:where()`, as Blink and Stylo bucket rules
/// by attribute and pseudo-class.
final class RuleIndex {
  RuleIndex({this.optgroupTag = -1}) {
    made++;
  }

  /// Indexes made since the process started; for tests and profiling.
  static int made = 0;

  /// The atom of `optgroup`, which has no fixed atom, for `:disabled`.
  final int optgroupTag;

  final Map<int, List<IndexedRule>> byId = {};
  final Map<int, List<IndexedRule>> byClass = {};
  final Map<int, List<IndexedRule>> byTag = {};

  /// Rules whose subject requires an attribute, by attribute name.
  final Map<int, List<IndexedRule>> byAttribute = {};

  /// A Bloom bit per attribute name [byAttribute] holds, so an element's
  /// attributes are looked up only when one may be there.
  int attributeMask = 0;

  /// Rules whose subject requires a state of [StateFlags] (`:hover`,
  /// `:active`, `:focus`, `:focus-within`, `:focus-visible`), by its bit.
  final Map<int, List<IndexedRule>> byState = {};

  /// The [StateFlags] bits [byState] holds rules for.
  int stateMask = 0;

  /// Rules whose subject requires nothing of itself but whose parent must
  /// carry a name, as Tailwind's `.space-y-4 > :not([hidden]) ~
  /// :not([hidden])` does, by what the parent carries.
  final ParentBuckets byParent = ParentBuckets();
  final List<IndexedRule> universal = [];
  final List<IndexedRule> _all = [];

  /// The entries of [_all] under media conditions, the only ones the
  /// environment switches.
  final List<IndexedRule> _withMedia = [];

  /// Rules whose subject is `:host`, by the shadow root they come from.
  final Map<int, List<IndexedRule>> hostRules = {};

  /// Rules ending in `::slotted()`.
  final List<IndexedRule> slottedRules = [];

  /// Rules ending in `::part()`.
  final List<IndexedRule> partRules = [];

  int get length => _all.length;

  /// Indexes started as a copy of another since the process started; for
  /// tests and profiling.
  static int copies = 0;

  /// Every rule added, in order.
  Iterable<IndexedRule> get entries => _all;

  /// The Bloom bit of attribute name [name] in [attributeMask].
  /// One of 32, as many as a browser's bitwise operators keep.
  static int attributeBit(int name) => 1 << (name & 31);

  void add(StyleRule rule, int origin, [int scope = 0, int base = 0]) =>
      addEntry(IndexedRule(rule, origin, scope, base));

  /// Starts this index, still empty, as a copy of [other], each entry as
  /// [own] gives it: the user-agent rules every document files first come
  /// from one index built once instead of being filed again for each.
  void seedFrom(RuleIndex other, IndexedRule Function(IndexedRule) own) {
    copies++;
    _copyBuckets(other.byId, byId, own);
    _copyBuckets(other.byClass, byClass, own);
    _copyBuckets(other.byTag, byTag, own);
    _copyBuckets(other.byAttribute, byAttribute, own);
    attributeMask = other.attributeMask;
    _copyBuckets(other.byState, byState, own);
    stateMask = other.stateMask;
    byParent.seedFrom(other.byParent, own);
    universal.addAll(other.universal.map(own));
    _all.addAll(other._all.map(own));
    _withMedia.addAll(other._withMedia.map(own));
    _copyBuckets(other.hostRules, hostRules, own);
    slottedRules.addAll(other.slottedRules.map(own));
    partRules.addAll(other.partRules.map(own));
  }

  /// Files [entry], which another index may hold too.
  void addEntry(IndexedRule entry) {
    final rule = entry.rule;
    final scope = entry.scope;
    _all.add(entry);
    if (rule.media.isNotEmpty) _withMedia.add(entry);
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
    final keys = keysOf(rule.selector.subject);
    if (keys != null) {
      entry.multiBucket = keys.length > 1;
      for (final key in keys) {
        _file(key, entry);
      }
      return;
    }
    final parentKeys = _parentKeysOf(rule.selector);
    if (parentKeys == null) {
      universal.add(entry);
      return;
    }
    entry.multiBucket = parentKeys.length > 1;
    for (final key in parentKeys) {
      byParent._file(key, entry);
    }
  }

  /// Keys one of which the parent of every element matching [selector]
  /// carries: those of the compound a child link joins to the subject or to
  /// the siblings before it, which share its parent. States are left out: a
  /// parent's hover restyles the parent, not its children.
  List<_Key>? _parentKeysOf(ComplexSelector selector) {
    for (var index = selector.combinators.length - 1; index >= 0; index--) {
      switch (selector.combinators[index]) {
        case Combinator.adjacent || Combinator.sibling:
          continue;
        case Combinator.descendant:
          return null;
        case Combinator.child:
          final keys = keysOf(selector.compounds[index]);
          if (keys == null || keys.any((key) => key.kind == _state)) {
            return null;
          }
          return keys;
      }
    }
    return null;
  }

  void _file(_Key key, IndexedRule entry) {
    final bucket = switch (key.kind) {
      _id => byId,
      _class => byClass,
      _tag => byTag,
      _attribute => byAttribute,
      _ => byState,
    };
    if (key.kind == _attribute) attributeMask |= attributeBit(key.atom);
    if (key.kind == _state) stateMask |= key.atom;
    _append(bucket, key.atom, entry);
  }

  /// Keys one of which every element matching [compound] carries, or `null`
  /// when nothing is required of it, so it must be tried on every element.
  List<_Key>? keysOf(CompoundSelector compound) {
    if (compound.id != 0) return [(kind: _id, atom: compound.id)];
    if (compound.classes.isNotEmpty) {
      return [(kind: _class, atom: compound.classes.first)];
    }
    if (compound.tag >= 0) return [(kind: _tag, atom: compound.tag)];
    for (final pseudo in compound.pseudos) {
      if (pseudo.kind.stateBit case final bit?) {
        return [(kind: _state, atom: bit)];
      }
    }
    if (compound.attributes.isNotEmpty) {
      return [(kind: _attribute, atom: compound.attributes.first.name)];
    }
    for (final pseudo in compound.pseudos) {
      if (_tagsOf(pseudo.kind) case final tags?) {
        return [for (final tag in tags) (kind: _tag, atom: tag)];
      }
    }
    for (final pseudo in compound.pseudos) {
      if (pseudo.kind != PseudoKind.isMatch) continue;
      if (_alternativeKeys(pseudo.arguments) case final keys?) return keys;
    }
    return null;
  }

  /// The keys of every alternative together, or `null` when one has none.
  List<_Key>? _alternativeKeys(List<ComplexSelector> alternatives) {
    if (alternatives.isEmpty) return null;
    final keys = <_Key>[];
    for (final alternative in alternatives) {
      final own = keysOf(alternative.subject);
      if (own == null) return null;
      for (final key in own) {
        if (!keys.contains(key)) keys.add(key);
      }
    }
    return keys;
  }

  /// The only tags a pseudo-class of [kind] can hold for, as the matcher
  /// answers it, or `null` when any element may.
  List<int>? _tagsOf(PseudoKind kind) => switch (kind) {
    // `:root` can only be the `html` element of an HTML page.
    PseudoKind.root => const [Atoms.html],
    PseudoKind.link => const [Atoms.a],
    PseudoKind.checked => const [Atoms.input, Atoms.option],
    PseudoKind.open => const [Atoms.details, Atoms.dialog, Atoms.select],
    PseudoKind.placeholderShown => const [Atoms.input, Atoms.textarea],
    PseudoKind.required => const [Atoms.input, Atoms.select, Atoms.textarea],
    PseudoKind.optional => const [
      Atoms.input,
      Atoms.select,
      Atoms.textarea,
      Atoms.button,
    ],
    PseudoKind.defaultState => const [Atoms.option, Atoms.button, Atoms.input],
    PseudoKind.disabled || PseudoKind.enabled when optgroupTag >= 0 => [
      Atoms.button,
      Atoms.input,
      Atoms.select,
      Atoms.textarea,
      Atoms.option,
      Atoms.fieldset,
      optgroupTag,
    ],
    _ => null,
  };

  /// Whether [applyEnvironment] would switch a rule on or off.
  bool wouldSwitch(MediaEnvironment environment) {
    for (final entry in _withMedia) {
      final active = entry.rule.media.every(
        (condition) => condition.matches(environment),
      );
      if (active != entry.active) return true;
    }
    return false;
  }

  /// Re-evaluates every rule's media conditions and returns whether any rule
  /// switched on or off; those that did are added to [switched].
  bool applyEnvironment(
    MediaEnvironment environment, {
    List<IndexedRule>? switched,
  }) {
    var changed = false;
    for (final entry in _withMedia) {
      final active = entry.rule.media.every(
        (condition) => condition.matches(environment),
      );
      if (active == entry.active) continue;
      entry.active = active;
      changed = true;
      switched?.add(entry);
    }
    return changed;
  }
}
