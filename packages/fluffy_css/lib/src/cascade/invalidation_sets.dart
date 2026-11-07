import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/parsing/parsing.dart';
import 'package:fluffy_css/src/selectors/selectors.dart';

/// Names an element must carry to be the subject of some rule: a class, an
/// id, a tag or an attribute, or [any] when a rule names none.
final class InvalidationSubjects {
  final Set<int> classes = {};
  final Set<int> ids = {};
  final Set<int> tags = {};
  final Set<int> attributes = {};
  var any = false;

  bool get isEmpty =>
      !any &&
      classes.isEmpty &&
      ids.isEmpty &&
      tags.isEmpty &&
      attributes.isEmpty;

  void clear() {
    classes.clear();
    ids.clear();
    tags.clear();
    attributes.clear();
    any = false;
  }

  void addAll(InvalidationSubjects other) {
    classes.addAll(other.classes);
    ids.addAll(other.ids);
    tags.addAll(other.tags);
    attributes.addAll(other.attributes);
    if (other.any) any = true;
  }

  /// Whether [node] carries one of the names.
  bool names(DocumentArena arena, int node) {
    if (any) return true;
    if (tags.contains(arena.tagAtom[node])) return true;
    final id = arena.idAtom[node];
    if (id != 0 && ids.contains(id)) return true;
    if (classes.isNotEmpty) {
      final end = arena.classStart[node] + arena.classCount[node];
      for (var at = arena.classStart[node]; at < end; at++) {
        if (classes.contains(arena.classPool[at])) return true;
      }
    }
    if (attributes.isNotEmpty) {
      var slot = arena.firstAttr[node];
      while (slot != DocumentArena.noNode) {
        if (attributes.contains(arena.attrName[slot])) return true;
        slot = arena.attrNext[slot];
      }
    }
    return false;
  }
}

/// What the rules read of each class, id and attribute name and each
/// interaction state, so a change to one restyles only the elements whose matching it can change: the element
/// itself, the elements below it that a rule's subject could name, the
/// siblings after it, or the elements a `:has()` looks from.
final class InvalidationSets {
  /// The element that carries the name.
  static const int self = 1;

  /// Elements below it, named by the subjects kept for the name.
  static const int descendants = 2;

  /// Its later siblings.
  static const int siblings = 4;

  /// Its ancestors and earlier siblings, through `:has()`.
  static const int relational = 8;

  /// Anything: the name sits where its reach is not tracked, such as a
  /// shadow tree's sheet or `@scope`.
  static const int everything = 16;

  final Map<int, int> _classes = {};
  final Map<int, int> _ids = {};
  final Map<int, int> _attributes = {};
  final Map<int, InvalidationSubjects> _classSubjects = {};
  final Map<int, InvalidationSubjects> _idSubjects = {};
  final Map<int, InvalidationSubjects> _attributeSubjects = {};
  final Map<int, int> _states = {};
  final Map<int, InvalidationSubjects> _stateSubjects = {};

  /// A copy that can change without changing this one.
  InvalidationSets copy() {
    Map<int, InvalidationSubjects> subjects(
      Map<int, InvalidationSubjects> map,
    ) => {
      for (final entry in map.entries)
        entry.key: InvalidationSubjects()..addAll(entry.value),
    };
    return InvalidationSets()
      .._classes.addAll(_classes)
      .._ids.addAll(_ids)
      .._attributes.addAll(_attributes)
      .._states.addAll(_states)
      .._classSubjects.addAll(subjects(_classSubjects))
      .._idSubjects.addAll(subjects(_idSubjects))
      .._attributeSubjects.addAll(subjects(_attributeSubjects))
      .._stateSubjects.addAll(subjects(_stateSubjects));
  }

  void clear() {
    _classes.clear();
    _ids.clear();
    _attributes.clear();
    _classSubjects.clear();
    _idSubjects.clear();
    _attributeSubjects.clear();
    _states.clear();
    _stateSubjects.clear();
  }

  /// How a change to the class [atom] reaches, as a mask of the uses above;
  /// adds the subjects below it to [into].
  int ofClass(int atom, InvalidationSubjects into) =>
      _use(_classes, _classSubjects, atom, into);

  int ofId(int atom, InvalidationSubjects into) =>
      _use(_ids, _idSubjects, atom, into);

  int ofAttribute(int atom, InvalidationSubjects into) =>
      _use(_attributes, _attributeSubjects, atom, into);

  /// How a change to the interaction state [bit], a [StateFlags] bit such
  /// as `:hover` reads, reaches; `0` when no rule reads it.
  int ofState(int bit, InvalidationSubjects into) =>
      _use(_states, _stateSubjects, bit, into);

  static int _use(
    Map<int, int> uses,
    Map<int, InvalidationSubjects> subjects,
    int atom,
    InvalidationSubjects into,
  ) {
    final use = uses[atom] ?? 0;
    if (use & descendants != 0) {
      if (subjects[atom] case final known?) into.addAll(known);
    }
    return use;
  }

  /// Records what [rule] reads. A rule of a shadow tree's sheet, [scoped],
  /// reaches across trees in ways not tracked, so its names reach anything.
  void addRule(StyleRule rule, {required bool scoped}) {
    final selector = rule.selector;
    final untracked =
        scoped ||
        rule.scope != null ||
        selector.slotted.isNotEmpty ||
        selector.partNames.isNotEmpty;
    final subject = _subjectOf(selector);
    if (rule.scope case final scope?) {
      for (final bound in [...scope.roots, ...scope.limits]) {
        _addComplex(bound, everything, subject, everything);
      }
    }
    _addComplex(
      selector,
      self,
      subject,
      switch (untracked) {
        true => everything,
        false => 0,
      },
    );
  }

  /// What an element must carry to be [selector]'s subject: a class, the
  /// id, the tag or an attribute, as one of the kinds below and an atom.
  static (int, int) _subjectOf(ComplexSelector selector) {
    final names = selector.subject.namesOnly;
    if (names.classes.isNotEmpty) return (_class, names.classes.first);
    if (names.id != 0) return (_id, names.id);
    if (names.tag >= 0) return (_tag, names.tag);
    if (names.attributes.isNotEmpty) {
      return (_attribute, names.attributes.first.name);
    }
    return (_anything, 0);
  }

  static const int _class = 0;
  static const int _id = 1;
  static const int _tag = 2;
  static const int _attribute = 3;
  static const int _anything = 4;

  /// Records [selector], whose subject sits at [position] of the rule, with
  /// every name taking [forced] when that is not `0`.
  void _addComplex(
    ComplexSelector selector,
    int position,
    (int, int) subject,
    int forced,
  ) {
    final last = selector.compounds.length - 1;
    for (var index = 0; index <= last; index++) {
      final use = switch ((forced != 0, index == last)) {
        (true, _) => forced,
        (false, true) => position,
        (false, false) => switch (selector.combinators[index]) {
          Combinator.descendant || Combinator.child => descendants,
          Combinator.adjacent || Combinator.sibling => siblings,
        },
      };
      _addCompound(selector.compounds[index], use, subject, forced);
    }
  }

  void _addCompound(
    CompoundSelector compound,
    int use,
    (int, int) subject,
    int forced,
  ) {
    for (final name in compound.classes) {
      _record(_classes, _classSubjects, name, use, subject);
    }
    if (compound.id != 0) {
      _record(_ids, _idSubjects, compound.id, use, subject);
    }
    for (final attribute in compound.attributes) {
      _record(_attributes, _attributeSubjects, attribute.name, use, subject);
    }
    for (final pseudo in compound.pseudos) {
      if (pseudo.kind.stateBit case final bit?) {
        _record(_states, _stateSubjects, bit, use, subject);
      }
      final inner = switch (pseudo.kind) {
        PseudoKind.has => relational,
        PseudoKind.not || PseudoKind.isMatch => forced,
        _ => everything,
      };
      for (final argument in pseudo.arguments) {
        _addComplex(argument, use, subject, inner);
      }
    }
  }

  static void _record(
    Map<int, int> uses,
    Map<int, InvalidationSubjects> known,
    int atom,
    int use,
    (int, int) subject,
  ) {
    uses[atom] = (uses[atom] ?? 0) | use;
    if (use & descendants == 0) return;
    final (kind, name) = subject;
    final subjects = known[atom] ??= InvalidationSubjects();
    switch (kind) {
      case _class:
        subjects.classes.add(name);
      case _id:
        subjects.ids.add(name);
      case _tag:
        subjects.tags.add(name);
      case _attribute:
        subjects.attributes.add(name);
      default:
        subjects.any = true;
    }
  }
}
