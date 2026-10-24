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

/// What the rules read of each class, id and attribute name, so a change to
/// one restyles only the elements whose matching it can change: the element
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

  void clear() {
    _classes.clear();
    _ids.clear();
    _attributes.clear();
    _classSubjects.clear();
    _idSubjects.clear();
    _attributeSubjects.clear();
  }

  /// How a change to the class [atom] reaches, as a mask of the uses above;
  /// adds the subjects below it to [into].
  int ofClass(int atom, InvalidationSubjects into) =>
      _use(_classes, _classSubjects, atom, into);

  int ofId(int atom, InvalidationSubjects into) =>
      _use(_ids, _idSubjects, atom, into);

  int ofAttribute(int atom, InvalidationSubjects into) =>
      _use(_attributes, _attributeSubjects, atom, into);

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
    final subjects = _subjectsOf(selector);
    if (rule.scope case final scope?) {
      for (final bound in [...scope.roots, ...scope.limits]) {
        _addComplex(bound, everything, subjects, everything);
      }
    }
    _addComplex(
      selector,
      self,
      subjects,
      switch (untracked) {
        true => everything,
        false => 0,
      },
    );
  }

  static InvalidationSubjects _subjectsOf(ComplexSelector selector) {
    final names = selector.subject.namesOnly;
    final subjects = InvalidationSubjects();
    if (names.classes.isNotEmpty) {
      subjects.classes.add(names.classes.first);
      return subjects;
    }
    if (names.id != 0) {
      subjects.ids.add(names.id);
      return subjects;
    }
    if (names.tag >= 0) {
      subjects.tags.add(names.tag);
      return subjects;
    }
    if (names.attributes.isNotEmpty) {
      subjects.attributes.add(names.attributes.first.name);
      return subjects;
    }
    subjects.any = true;
    return subjects;
  }

  /// Records [selector], whose subject sits at [position] of the rule, with
  /// every name taking [forced] when that is not `0`.
  void _addComplex(
    ComplexSelector selector,
    int position,
    InvalidationSubjects subjects,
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
      _addCompound(selector.compounds[index], use, subjects, forced);
    }
  }

  void _addCompound(
    CompoundSelector compound,
    int use,
    InvalidationSubjects subjects,
    int forced,
  ) {
    for (final name in compound.classes) {
      _record(_classes, _classSubjects, name, use, subjects);
    }
    if (compound.id != 0) {
      _record(_ids, _idSubjects, compound.id, use, subjects);
    }
    for (final attribute in compound.attributes) {
      _record(_attributes, _attributeSubjects, attribute.name, use, subjects);
    }
    for (final pseudo in compound.pseudos) {
      final inner = switch (pseudo.kind) {
        PseudoKind.has => relational,
        PseudoKind.not || PseudoKind.isMatch => forced,
        _ => everything,
      };
      for (final argument in pseudo.arguments) {
        _addComplex(argument, use, subjects, inner);
      }
    }
  }

  static void _record(
    Map<int, int> uses,
    Map<int, InvalidationSubjects> known,
    int atom,
    int use,
    InvalidationSubjects subjects,
  ) {
    uses[atom] = (uses[atom] ?? 0) | use;
    if (use & descendants == 0) return;
    (known[atom] ??= InvalidationSubjects()).addAll(subjects);
  }
}
