/// How two compounds relate.
enum Combinator { descendant, child, adjacent, sibling }

/// Operators of an attribute selector.
enum AttributeOperator {
  exists,
  equals,
  includes,
  dashMatch,
  prefix,
  suffix,
  substring,
}

final class AttributeSelector {
  const AttributeSelector({
    required this.name,
    required this.operator,
    this.value = '',
    this.ignoreCase = false,
  });

  final int name;
  final AttributeOperator operator;
  final String value;
  final bool ignoreCase;
}

enum PseudoKind {
  hover,
  active,
  focus,
  firstChild,
  lastChild,
  onlyChild,
  nthChild,
  nthLastChild,
  firstOfType,
  lastOfType,
  onlyOfType,
  nthOfType,
  nthLastOfType,
  root,
  empty,
  not,
  isMatch,
  disabled,
  enabled,
  checked,
  link,

  /// `:scope`: the element a query started from.
  scope,

  /// `:has()`: arguments are relative selectors written `:scope <rest>`.
  has,
  readOnly,
  readWrite,
  required,
  optional,
  placeholderShown,

  /// `:host` and `:host(sel)`: the host of the shadow tree the rule is from.
  host,

  /// `:host-context(sel)`: a host with an ancestor matching the argument.
  hostContext,

  /// `:defined`: built-in elements, and custom elements script has defined.
  defined,

  /// Matches every element.
  always,

  /// Matches nothing, as `:visited` and `:target` do here.
  never,
}

final class PseudoSelector {
  const PseudoSelector(
    this.kind, {
    this.stepA = 0,
    this.offsetB = 0,
    this.arguments = const [],
  });

  final PseudoKind kind;

  /// `an+b` of the `nth-*` pseudo-classes.
  final int stepA;
  final int offsetB;

  /// The selector list of `:not()` and `:is()`.
  final List<ComplexSelector> arguments;
}

/// Simple selectors that must all match one element.
final class CompoundSelector {
  const CompoundSelector({
    this.tag = -1,
    this.id = 0,
    this.classes = const [],
    this.attributes = const [],
    this.pseudos = const [],
  });

  /// Tag atom, or `-1` for any.
  final int tag;

  /// Id atom, or `0` for none.
  final int id;
  final List<int> classes;
  final List<AttributeSelector> attributes;
  final List<PseudoSelector> pseudos;
}

/// Compounds joined by combinators, read left to right. `combinators[i]`
/// joins `compounds[i]` and `compounds[i + 1]`.
final class ComplexSelector {
  const ComplexSelector({
    required this.compounds,
    required this.combinators,
    required this.specificity,
    required this.ancestorMaskLow,
    required this.ancestorMaskHigh,
    this.pseudoElement = 0,
    this.slotted = const [],
    this.partNames = const [],
    this.partPseudos = const [],
  });

  /// `PseudoElement.before` or `PseudoElement.after` when the selector names
  /// a generated box of its subject; otherwise `0`.
  final int pseudoElement;

  /// The argument of `::slotted()`: what a slotted node must match.
  final List<ComplexSelector> slotted;

  /// The names inside `::part()`: an element in a shadow tree must list all
  /// of them in its `part` attribute.
  final List<String> partNames;

  /// Pseudo-classes written after `::part()`, tested on the part itself.
  final List<PseudoSelector> partPseudos;

  /// Whether the subject is `:host`, `:host()` or `:host-context()`.
  bool get subjectIsHost {
    for (final pseudo in subject.pseudos) {
      if (pseudo.kind == PseudoKind.host ||
          pseudo.kind == PseudoKind.hostContext) {
        return true;
      }
    }
    return false;
  }

  final List<CompoundSelector> compounds;
  final List<Combinator> combinators;

  /// `(ids << 20) | (classes << 10) | tags`, each clamped to 10 bits.
  final int specificity;

  /// Bloom bits every matching element's ancestors must carry.
  final int ancestorMaskLow;
  final int ancestorMaskHigh;

  CompoundSelector get subject => compounds.last;

  /// Bits of the interaction states this selector reads: 1 hover, 2 active,
  /// 4 focus.
  int get stateMask {
    var mask = 0;
    for (final compound in compounds) {
      for (final pseudo in compound.pseudos) {
        mask |= switch (pseudo.kind) {
          PseudoKind.hover => 1,
          PseudoKind.active => 2,
          PseudoKind.focus => 4,
          _ => 0,
        };
        for (final argument in pseudo.arguments) {
          mask |= argument.stateMask;
        }
      }
    }
    return mask;
  }

  bool get needsAncestors => ancestorMaskLow != 0 || ancestorMaskHigh != 0;

  /// Whether the selector, or one nested in it, uses `:has()`.
  bool get usesHas {
    for (final compound in compounds) {
      for (final pseudo in compound.pseudos) {
        if (pseudo.kind == PseudoKind.has) return true;
        if (pseudo.arguments.any((argument) => argument.usesHas)) return true;
      }
    }
    return false;
  }

  bool get usesSiblingCombinator => combinators.any(
    (combinator) =>
        combinator == Combinator.adjacent || combinator == Combinator.sibling,
  );
}

/// Which generated box a selector styles.
abstract final class PseudoElement {
  static const int none = 0;
  static const int before = 1;
  static const int after = 2;

  /// `::slotted()`: nodes assigned to the subject slot.
  static const int slotted = 3;

  /// `::part()`: elements of the subject host's shadow tree that name it.
  static const int part = 4;
}
