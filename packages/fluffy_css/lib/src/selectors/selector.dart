import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/selectors/bloom.dart';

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

/// An attribute selector such as `[type="text" i]`.
final class AttributeSelector {
  const AttributeSelector({
    required this.name,
    required this.operator,
    this.value = '',
    this.ignoreCase = false,
  });

  /// The attribute name atom.
  final int name;

  /// How the attribute's value is compared.
  final AttributeOperator operator;

  /// The value compared with.
  final String value;

  /// Whether the comparison ignores case.
  final bool ignoreCase;
}

/// The pseudo-classes the cascade understands.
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

  /// `:valid` and `:invalid`: constraint validation of a control, or of the
  /// controls inside a form or fieldset.
  valid,
  invalid,

  /// `:in-range` and `:out-of-range`: inputs with a minimum or maximum.
  inRange,
  outOfRange,

  /// `:default`: initially checked or selected, or a form's default button.
  defaultState,
  indeterminate,

  /// `:user-valid` and `:user-invalid`: validity once the user changed the
  /// control.
  userValid,
  userInvalid,
  focusWithin,
  focusVisible,

  /// `:fullscreen`: the element the page asked to show fullscreen.
  fullscreen,

  /// `:active-view-transition`: the root of a view transition that runs.
  activeViewTransition,

  /// `:modal`: a dialog opened with `showModal()`.
  modal,

  /// `:popover-open`: a popover that is showing.
  popoverOpen,

  /// `:open`: a `details` or `dialog` with its `open` attribute, or a
  /// `select` whose choices are showing.
  open,

  /// `:host` and `:host(sel)`: the host of the shadow tree the rule is from.
  host,

  /// `:host-context(sel)`: a host with an ancestor matching the argument.
  hostContext,

  /// `:lang(en, fr)`: the language of the element or its closest ancestor
  /// that names one.
  lang,

  /// `:dir(ltr)` and `:dir(rtl)`: the directionality of the element, from its
  /// `dir` attribute or its closest ancestor that has one.
  dir,

  /// `:defined`: built-in elements, and custom elements script has defined.
  defined,

  /// `:state(name)`: a custom state a custom element set through its
  /// `ElementInternals`.
  state,

  /// Matches every element.
  always,

  /// Matches nothing, as `:visited` and `:target` do here.
  never,
}

/// The interaction state a pseudo-class reads.
extension PseudoKindState on PseudoKind {
  /// The [StateFlags] bit this pseudo-class reads, or `null` when it reads
  /// no interaction state.
  int? get stateBit => switch (this) {
    PseudoKind.hover => StateFlags.hover,
    PseudoKind.active => StateFlags.active,
    PseudoKind.focus => StateFlags.focus,
    PseudoKind.focusWithin => StateFlags.focusWithin,
    PseudoKind.focusVisible => StateFlags.focusVisible,
    PseudoKind.fullscreen => StateFlags.fullscreen,
    PseudoKind.modal || PseudoKind.popoverOpen => StateFlags.topLayer,
    _ => null,
  };
}

/// A pseudo-class selector such as `:nth-child(2n+1)` or `:not(.a)`.
final class PseudoSelector {
  const PseudoSelector(
    this.kind, {
    this.stepA = 0,
    this.offsetB = 0,
    this.arguments = const [],
    this.languages = const [],
    this.name = '',
  });

  /// Which pseudo-class this is.
  final PseudoKind kind;

  /// The lowercase language ranges of `:lang()`.
  final List<String> languages;

  /// The custom state `:state()` names.
  final String name;

  /// `an+b` of the `nth-*` pseudo-classes.
  final int stepA;

  /// The `b` of `an+b`.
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

  /// The class atoms the element must have.
  final List<int> classes;

  /// The attribute tests the element must pass.
  final List<AttributeSelector> attributes;

  /// The pseudo-classes the element must match.
  final List<PseudoSelector> pseudos;

  /// The names and attributes every element matching this compound has:
  /// its own, and those of the subject of an `:is()` or `:where()` with a
  /// single selector, which the element must match too. Pseudo-classes are
  /// left out, so an element keeps the answer whatever happens around it.
  CompoundSelector get namesOnly {
    CompoundSelector? inner;
    for (final pseudo in pseudos) {
      if (pseudo.kind != PseudoKind.isMatch) continue;
      if (pseudo.arguments.length != 1) continue;
      final names = pseudo.arguments.first.subject.namesOnly;
      inner = switch (inner) {
        null => names,
        final known => known._with(names),
      };
    }
    final own = CompoundSelector(
      tag: tag,
      id: id,
      classes: classes,
      attributes: attributes,
    );
    return switch (inner) {
      null => own,
      final names => own._with(names),
    };
  }

  /// A name every element matching this compound carries: its first class,
  /// else its id, else its tag, else one carried by the subject of an
  /// `:is()` or `:where()` with a single selector; `-1` when none.
  int get carriedName {
    if (classes.isNotEmpty) return classes.first;
    if (id != 0) return id;
    if (tag >= 0) return tag;
    for (final pseudo in pseudos) {
      if (pseudo.kind != PseudoKind.isMatch) continue;
      if (pseudo.arguments.length != 1) continue;
      final carried = pseudo.arguments.first.subject.carriedName;
      if (carried >= 0) return carried;
    }
    return -1;
  }

  CompoundSelector _with(CompoundSelector other) => CompoundSelector(
    tag: switch (tag >= 0) {
      true => tag,
      false => other.tag,
    },
    id: switch (id != 0) {
      true => id,
      false => other.id,
    },
    classes: [
      ...classes,
      for (final name in other.classes)
        if (!classes.contains(name)) name,
    ],
    attributes: [...attributes, ...other.attributes],
  );
}

/// Compounds joined by combinators, read left to right. `combinators[i]`
/// joins `compounds[i]` and `compounds[i + 1]`.
final class ComplexSelector {
  const ComplexSelector({
    required this.compounds,
    required this.combinators,
    required this.specificity,
    required this.ancestorSlots,
    this.pseudoElement = 0,
    this.slotted = const [],
    this.partNames = const [],
    this.partPseudos = const [],
  }) : _needsAncestors = ancestorSlots.length != 0;

  final bool _needsAncestors;

  /// The [AncestorBloom] bits of names the subject's ancestors must carry:
  /// those of every compound joined to the next one by a descendant or child
  /// link, which is the subject's ancestor or the ancestor of an element
  /// sharing its parent, and those every alternative of an `:is()` or
  /// `:where()` requires above the element it is tested on, which has no
  /// ancestor the subject lacks. A compound joined by a sibling link to the
  /// next is skipped, not a stop, as Blink does: in `.a > * ~ *` the parent
  /// of the subject must still carry `.a`.
  static List<int> ancestorSlotsOf(
    List<CompoundSelector> compounds,
    List<Combinator> combinators,
  ) {
    final slots = <int>{};
    for (var index = 0; index < compounds.length; index++) {
      final compound = compounds[index];
      final isAncestorLink =
          index < combinators.length &&
          switch (combinators[index]) {
            Combinator.descendant || Combinator.child => true,
            Combinator.adjacent || Combinator.sibling => false,
          };
      if (isAncestorLink) {
        final names = compound.namesOnly;
        if (names.tag >= 0) slots.add(AncestorBloom.slot(names.tag));
        if (names.id != 0) slots.add(AncestorBloom.slot(names.id));
        for (final name in names.classes) {
          slots.add(AncestorBloom.slot(name));
        }
      }
      for (final pseudo in compound.pseudos) {
        if (pseudo.kind != PseudoKind.isMatch) continue;
        slots.addAll(_sharedSlots(pseudo.arguments));
      }
    }
    return slots.toList(growable: false);
  }

  /// The ancestor bits every one of [alternatives] requires.
  static Iterable<int> _sharedSlots(List<ComplexSelector> alternatives) {
    if (alternatives.isEmpty) return const [];
    var shared = alternatives.first.ancestorSlots.toSet();
    for (final alternative in alternatives.skip(1)) {
      if (shared.isEmpty) break;
      shared = shared.intersection(alternative.ancestorSlots.toSet());
    }
    return shared;
  }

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

  /// The compounds, from the leftmost to the subject.
  final List<CompoundSelector> compounds;

  /// The combinator before each compound after the first.
  final List<Combinator> combinators;

  /// `(ids << 20) | (classes << 10) | tags`, each clamped to 10 bits.
  final int specificity;

  /// The [AncestorBloom] bits every matching element's ancestors must carry.
  final List<int> ancestorSlots;

  /// The rightmost compound, which the element itself must match.
  CompoundSelector get subject => compounds.last;

  /// Bits of the states this selector reads: 1 hover, 2 active, 4 focus, 8
  /// form validity, 16 fullscreen, 32 top layer.
  int get stateMask {
    var mask = 0;
    for (final compound in compounds) {
      for (final pseudo in compound.pseudos) {
        mask |= switch (pseudo.kind) {
          PseudoKind.hover => 1,
          PseudoKind.active => 2,
          PseudoKind.focus ||
          PseudoKind.focusWithin ||
          PseudoKind.focusVisible => 4,
          PseudoKind.valid ||
          PseudoKind.invalid ||
          PseudoKind.userValid ||
          PseudoKind.userInvalid => 8,
          PseudoKind.fullscreen => 16,
          PseudoKind.modal || PseudoKind.popoverOpen => 32,
          _ => 0,
        };
        for (final argument in pseudo.arguments) {
          mask |= argument.stateMask;
        }
      }
    }
    return mask;
  }

  bool get needsAncestors => _needsAncestors;

  /// Whether the selector, or one nested in it, uses `:has()`.
  bool get usesHas {
    for (final compound in compounds) {
      for (final pseudo in compound.pseudos) {
        if (pseudo.kind == PseudoKind.has) return true;
        for (final argument in pseudo.arguments) {
          if (argument.usesHas) return true;
        }
      }
    }
    return false;
  }

  bool get usesSiblingCombinator {
    for (final combinator in combinators) {
      if (_isSibling(combinator)) return true;
    }
    for (final compound in compounds) {
      for (final pseudo in compound.pseudos) {
        if (pseudo.kind == PseudoKind.has) continue;
        for (final argument in pseudo.arguments) {
          if (argument.usesSiblingCombinator) return true;
        }
      }
    }
    return false;
  }

  static bool _isSibling(Combinator combinator) =>
      combinator == Combinator.adjacent || combinator == Combinator.sibling;

  /// Whether `:has()` arguments look at following siblings, in which case a
  /// change can alter the style of earlier siblings.
  bool get hasLooksAtSiblings {
    for (final compound in compounds) {
      for (final pseudo in compound.pseudos) {
        for (final argument in pseudo.arguments) {
          final reaches = switch (pseudo.kind == PseudoKind.has) {
            true => argument.usesSiblingCombinator,
            false => argument.hasLooksAtSiblings,
          };
          if (reaches) return true;
        }
      }
    }
    return false;
  }

  /// Adds to [into] the prefixes of this selector whose answer for an
  /// element decides the style of elements below it: a compound that is not
  /// the subject and reads relatives (`:has()`, or a sibling combinator
  /// inside `:not()` or `:is()`), or one joined to its left by a sibling
  /// combinator while steps below it follow.
  void collectContexts(List<ComplexSelector> into) {
    final last = compounds.length - 1;
    for (var index = 0; index <= last; index++) {
      var relational = false;
      for (final pseudo in compounds[index].pseudos) {
        if (pseudo.kind == PseudoKind.has) {
          relational = true;
          continue;
        }
        for (final argument in pseudo.arguments) {
          switch (index == last) {
            case true:
              argument.collectContexts(into);
            case false:
              if (argument.usesHas || argument.usesSiblingCombinator) {
                relational = true;
              }
          }
        }
      }
      final siblingStep =
          index > 0 &&
          _isSibling(combinators[index - 1]) &&
          _followedByDownwardStep(index - 1);
      if ((index < last && relational) || siblingStep) {
        into.add(_prefix(index));
      }
    }
  }

  /// Adds to [has] the base of every compound that reads `:has()` (itself or
  /// inside `:not()` and `:is()`), and to [sibling] the base of every
  /// compound whose answer depends on a sibling: tag, id, classes and
  /// attributes only, which an element keeps whatever happens around it. An
  /// element none of these bases match cannot answer differently.
  void collectRelationalBases(
    List<CompoundSelector> has,
    List<CompoundSelector> sibling,
  ) {
    for (var index = 0; index < compounds.length; index++) {
      final compound = compounds[index];
      var readsHas = false;
      var readsSibling = index > 0 && _isSibling(combinators[index - 1]);
      for (final pseudo in compound.pseudos) {
        if (pseudo.kind == PseudoKind.has) {
          readsHas = true;
          continue;
        }
        for (final argument in pseudo.arguments) {
          if (argument.usesHas) readsHas = true;
          if (argument.usesSiblingCombinator) readsSibling = true;
          argument.collectRelationalBases(has, sibling);
        }
      }
      if (!readsHas && !readsSibling) continue;
      final base = compound.namesOnly;
      if (readsHas) has.add(base);
      if (readsSibling) sibling.add(base);
    }
  }

  bool _followedByDownwardStep(int combinator) {
    for (var later = combinator + 1; later < combinators.length; later++) {
      if (!_isSibling(combinators[later])) return true;
    }
    return false;
  }

  ComplexSelector _prefix(int lastCompound) {
    final slots = <int>{};
    for (var index = lastCompound - 1; index >= 0; index--) {
      final combinator = combinators[index];
      final isAncestorLink =
          combinator == Combinator.descendant || combinator == Combinator.child;
      if (!isAncestorLink) break;
      final names = compounds[index].namesOnly;
      if (names.tag >= 0) slots.add(AncestorBloom.slot(names.tag));
      if (names.id != 0) slots.add(AncestorBloom.slot(names.id));
      for (final name in names.classes) {
        slots.add(AncestorBloom.slot(name));
      }
    }
    return ComplexSelector(
      compounds: compounds.sublist(0, lastCompound + 1),
      combinators: combinators.sublist(0, lastCompound),
      specificity: 0,
      ancestorSlots: slots.toList(growable: false),
    );
  }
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

  /// `::marker`: the marker box of a list item.
  static const int marker = 5;

  /// `::backdrop`: the box drawn under an element of the top layer.
  static const int backdrop = 6;

  /// `::placeholder`: the hint a text field shows while it is empty.
  static const int placeholder = 7;

  /// `::selection`: the text of an element the user or script selected.
  static const int selection = 8;

  /// `::first-letter`: the first letter of a block and the punctuation
  /// around it.
  static const int firstLetter = 9;

  /// `::first-line`: the first formatted line of a block container.
  static const int firstLine = 10;

  /// `::-webkit-slider-runnable-track`: the track of a range input.
  static const int sliderTrack = 11;

  /// `::-webkit-slider-thumb`: the thumb of a range input.
  static const int sliderThumb = 12;
}
