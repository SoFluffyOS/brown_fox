import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/cascade/predicate_table.dart';
import 'package:fluffy_css/src/parsing/parsing.dart';
import 'package:fluffy_css/src/selectors/selectors.dart';

/// Whether [rule] answers the same for any two elements that share a tag, id,
/// classes and answers to the questions the rules ask, and the same such
/// chain of ancestors. Siblings, shadow trees, scopes and container queries
/// break that.
bool isPathStable(StyleRule rule) {
  if (rule.scope != null || rule.container.isNotEmpty) return false;
  final selector = rule.selector;
  if (selector.slotted.isNotEmpty ||
      selector.partNames.isNotEmpty ||
      selector.partPseudos.isNotEmpty) {
    return false;
  }
  return _complexIsStable(selector) &&
      _predicatesAreAnchored(selector, onAncestor: false, host: -1);
}

bool _complexIsStable(ComplexSelector selector) {
  for (final combinator in selector.combinators) {
    final looksUp =
        combinator == Combinator.descendant || combinator == Combinator.child;
    if (!looksUp) return false;
  }
  return selector.compounds.every(_compoundIsStable);
}

bool _compoundIsStable(CompoundSelector compound) {
  for (final pseudo in compound.pseudos) {
    final stable = switch (pseudo.kind) {
      PseudoKind.not ||
      PseudoKind.isMatch => pseudo.arguments.every(_complexIsStable),
      PseudoKind.scope || PseudoKind.host || PseudoKind.hostContext => false,
      _ => true,
    };
    if (!stable) return false;
  }
  return true;
}

/// Whether [kind] is answered by looking at the element, as a predicate,
/// rather than being a combination of other selectors.
bool _isPredicate(PseudoKind kind) => switch (kind) {
  PseudoKind.not ||
  PseudoKind.isMatch ||
  PseudoKind.root ||
  PseudoKind.always ||
  PseudoKind.never => false,
  _ => true,
};

/// A name every element matching [compound] carries, else [host].
int _carriedBy(CompoundSelector compound, int host) {
  if (compound.classes.isNotEmpty) return compound.classes.first;
  if (compound.id != 0) return compound.id;
  if (compound.tag >= 0) return compound.tag;
  return host;
}

/// Whether every pseudo-class asked of an ancestor sits in a compound that
/// names something. `:first-child` alone as an ancestor would make that
/// answer matter for every element in a chain, and chains would stop being
/// shared.
bool _predicatesAreAnchored(
  ComplexSelector selector, {
  required bool onAncestor,
  required int host,
}) {
  final last = selector.compounds.length - 1;
  for (var index = 0; index <= last; index++) {
    final compound = selector.compounds[index];
    final askedOfAncestor = onAncestor || index < last;
    final carried = _carriedBy(
      compound,
      switch (index == last) {
        true => host,
        false => -1,
      },
    );
    final asksPseudo = compound.pseudos.any(
      (pseudo) => _isPredicate(pseudo.kind) && pseudo.kind != PseudoKind.link,
    );
    if (askedOfAncestor && asksPseudo && carried < 0) return false;
    for (final pseudo in compound.pseudos) {
      if (pseudo.kind == PseudoKind.has) continue;
      for (final argument in pseudo.arguments) {
        final anchored = _predicatesAreAnchored(
          argument,
          onAncestor: askedOfAncestor,
          host: carried,
        );
        if (!anchored) return false;
      }
    }
  }
  return true;
}

/// What the stable rules read of an element: names, and answers to
/// predicates, apart for the element a rule selects and for the ancestors it
/// looks through.
final class ChainFootprint {
  /// Tags, ids and classes asked of the selected element or anything else.
  final Set<int> ownAtoms = {};

  /// Tags, ids and classes asked of an ancestor.
  final Set<int> ancestorAtoms = {};

  final PredicateTable predicates = PredicateTable();

  /// Records what [selector] reads. With [onAncestor] the whole selector is
  /// tested on an ancestor, else only its compounds before the last are.
  /// [host] is a name carried by the element a nested selector is tested on,
  /// or `-1`; [above] the ancestor filter bits that element's ancestors must
  /// carry for the selector to be worth testing.
  void add(
    ComplexSelector selector, {
    bool onAncestor = false,
    int host = -1,
    List<int> above = const [],
  }) {
    final last = selector.compounds.length - 1;
    final required = [...above];
    for (var index = 0; index <= last; index++) {
      final compound = selector.compounds[index];
      final askedOfAncestor = onAncestor || index < last;
      final needed = [...required];
      final carried = _addCompound(
        compound,
        askedOfAncestor,
        switch (index == last) {
          true => host,
          false => -1,
        },
        needed,
      );
      for (final pseudo in compound.pseudos) {
        // `:has()` is answered whole, as a predicate.
        if (pseudo.kind == PseudoKind.has) continue;
        for (final argument in pseudo.arguments) {
          add(
            argument,
            onAncestor: askedOfAncestor,
            host: carried,
            above: needed,
          );
        }
      }
      for (final name in [
        if (compound.tag >= 0) compound.tag,
        if (compound.id != 0) compound.id,
        ...compound.classes,
      ]) {
        required.add(AncestorBloom.slot(name));
      }
    }
  }

  /// Returns a name every element matching [compound] carries, or [host].
  int _addCompound(
    CompoundSelector compound,
    bool askedOfAncestor,
    int host,
    List<int> ancestorSlots,
  ) {
    void atom(int value) {
      ownAtoms.add(value);
      if (askedOfAncestor) ancestorAtoms.add(value);
    }

    if (compound.tag >= 0) atom(compound.tag);
    if (compound.id != 0) atom(compound.id);
    compound.classes.forEach(atom);
    final carried = _carriedBy(compound, host);
    for (final attribute in compound.attributes) {
      predicates.addAttribute(
        attribute,
        trigger: carried,
        onAncestor: askedOfAncestor,
        ancestorSlots: ancestorSlots,
      );
    }
    for (final pseudo in compound.pseudos) {
      if (!_isPredicate(pseudo.kind)) continue;
      // `:link` is an anchor with an `href`.
      final trigger = switch (pseudo.kind) {
        PseudoKind.link => Atoms.a,
        _ => carried,
      };
      if (pseudo.kind == PseudoKind.link) atom(Atoms.a);
      predicates.addPseudo(
        pseudo,
        trigger: trigger,
        onAncestor: askedOfAncestor,
        ancestorSlots: ancestorSlots,
      );
    }
    return carried;
  }
}
