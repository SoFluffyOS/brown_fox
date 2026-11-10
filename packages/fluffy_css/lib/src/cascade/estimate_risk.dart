import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/parsing/parsing.dart';
import 'package:fluffy_css/src/selectors/selectors.dart';
import 'package:fluffy_css/src/values/values.dart';

/// Selectors filed by a name every element they match, or its parent or an
/// ancestor, carries.
final class _Filed {
  final Map<int, List<ComplexSelector>> classes = {};
  final Map<int, List<ComplexSelector>> ids = {};
  final Map<int, List<ComplexSelector>> tags = {};
  final Map<int, List<ComplexSelector>> attributes = {};

  bool get isEmpty =>
      classes.isEmpty && ids.isEmpty && tags.isEmpty && attributes.isEmpty;

  /// A copy whose lists can change without changing this one's.
  _Filed copy() {
    Map<int, List<ComplexSelector>> of(Map<int, List<ComplexSelector>> map) => {
      for (final entry in map.entries) entry.key: List.of(entry.value),
    };
    return _Filed()
      ..classes.addAll(of(classes))
      ..ids.addAll(of(ids))
      ..tags.addAll(of(tags))
      ..attributes.addAll(of(attributes));
  }

  void clear() {
    classes.clear();
    ids.clear();
    tags.clear();
    attributes.clear();
  }

  /// Files [selector] under a name every element matching [compound]
  /// carries; returns whether it had one.
  bool file(CompoundSelector compound, ComplexSelector selector) {
    if (_fileAlternatives(compound, selector)) return true;
    final names = compound.namesOnly;
    void under(Map<int, List<ComplexSelector>> map, int name) =>
        (map[name] ??= []).add(selector);
    if (names.classes.isNotEmpty) {
      under(classes, names.classes.first);
      return true;
    }
    if (names.id != 0) {
      under(ids, names.id);
      return true;
    }
    if (names.tag >= 0) {
      under(tags, names.tag);
      return true;
    }
    if (names.attributes.isEmpty) return false;
    under(attributes, names.attributes.first.name);
    return true;
  }

  /// A compound named only by an `:is()` or `:where()` of several
  /// selectors is filed under the name of each, provided each has one.
  bool _fileAlternatives(CompoundSelector compound, ComplexSelector selector) {
    final own =
        compound.tag >= 0 || compound.id != 0 || compound.classes.isNotEmpty;
    if (own) return false;
    for (final pseudo in compound.pseudos) {
      if (pseudo.kind != PseudoKind.isMatch || pseudo.arguments.length < 2) {
        continue;
      }
      final named = pseudo.arguments.every((argument) {
        final names = argument.subject.namesOnly;
        return names.carriedName >= 0 || names.attributes.isNotEmpty;
      });
      if (!named) continue;
      for (final argument in pseudo.arguments) {
        file(argument.subject, selector);
      }
      return true;
    }
    return false;
  }

  /// Calls [visit] with the selectors filed under a name [node] carries,
  /// until it returns `true`; returns whether one did.
  bool any(
    DocumentArena arena,
    int node,
    bool Function(ComplexSelector selector) visit,
  ) {
    bool each(List<ComplexSelector>? selectors) {
      if (selectors == null) return false;
      for (final selector in selectors) {
        if (visit(selector)) return true;
      }
      return false;
    }

    if (each(tags[arena.tagAtom[node]])) return true;
    final id = arena.idAtom[node];
    if (id != 0 && each(ids[id])) return true;
    final classEnd = arena.classStart[node] + arena.classCount[node];
    for (var at = arena.classStart[node]; at < classEnd; at++) {
      if (each(classes[arena.classPool[at]])) return true;
    }
    if (attributes.isEmpty) return false;
    var slot = arena.firstAttr[node];
    while (slot != DocumentArena.noNode) {
      if (each(attributes[arena.attrName[slot]])) return true;
      slot = arena.attrNext[slot];
    }
    return false;
  }
}

/// Selectors filed by a name every element they match carries, or that
/// element's parent or an ancestor, so whether any of them matches an
/// element is asked of the few filed under its names.
final class RuleReach {
  RuleReach(SelectorMatcher this._matcher);

  /// A reach that reads what [other] filed, as it is, with [_matcher]: the
  /// engines of the pages loaded over the same rules file them once. What
  /// either then adds is filed into a copy of its own.
  RuleReach.borrowing(RuleReach other, SelectorMatcher this._matcher)
    : _subjects = other._subjects,
      _parents = other._parents,
      _ancestors = other._ancestors,
      _everything = other._everything,
      _hosts = other._hosts,
      _borrowed = true {
    other._borrowed = true;
  }

  /// What [other] filed, held for engines to come, without a document to
  /// match against: [matchesAny] answers that anything may match.
  RuleReach.lent(RuleReach other)
    : _matcher = null,
      _subjects = other._subjects,
      _parents = other._parents,
      _ancestors = other._ancestors,
      _everything = other._everything,
      _hosts = other._hosts,
      _borrowed = true {
    other._borrowed = true;
  }

  final SelectorMatcher? _matcher;
  _Filed _subjects = _Filed();
  _Filed _parents = _Filed();
  _Filed _ancestors = _Filed();
  var _everything = false;

  /// Whether the tables are shared with another reach, so a change copies
  /// them first.
  var _borrowed = false;

  /// Whether a selector whose subject is `:host` was added: it matches
  /// only elements that host a shadow tree, so it puts those at risk and
  /// not every element. aljazeera.com, allbirds.com and lit.dev each have
  /// one, and every element of their pages was styled before the first
  /// frame for it.
  var _hosts = false;

  void clear() {
    _everything = false;
    _hosts = false;
    if (_borrowed) {
      _borrowed = false;
      _subjects = _Filed();
      _parents = _Filed();
      _ancestors = _Filed();
      return;
    }
    _subjects.clear();
    _parents.clear();
    _ancestors.clear();
  }

  void _own() {
    if (!_borrowed) return;
    _borrowed = false;
    _subjects = _subjects.copy();
    _parents = _parents.copy();
    _ancestors = _ancestors.copy();
  }

  /// Whether a selector names nothing to file it by, so it may match any
  /// element.
  bool get everything => _everything;

  void add(ComplexSelector selector) {
    // The element a page shows fullscreen is styled before it is marked, so
    // a rule that needs `:fullscreen` cannot reach an element that waits.
    final needsFullscreen = selector.subject.pseudos.any(
      (pseudo) => switch (pseudo.kind) {
        PseudoKind.fullscreen ||
        PseudoKind.modal ||
        PseudoKind.popoverOpen => true,
        _ => false,
      },
    );
    if (needsFullscreen) return;
    _own();
    if (_add(selector, selector)) return;
    if (selector.subjectIsHost) {
      _hosts = true;
      return;
    }
    _everything = true;
  }

  /// Files [selector] by what an element [part] matches carries, or its
  /// parent or an ancestor, as in `details > :not(summary)` and `.cube *`;
  /// returns whether something was found.
  bool _add(ComplexSelector part, ComplexSelector selector) {
    final subject = part.subject;
    if (_subjects.file(subject, selector)) return true;
    for (final pseudo in subject.pseudos) {
      final single =
          pseudo.kind == PseudoKind.isMatch && pseudo.arguments.length == 1;
      if (single && _add(pseudo.arguments.first, selector)) return true;
    }
    // Siblings share the parent, so look past them to what holds them.
    var index = part.compounds.length - 1;
    while (index > 0 && _isSibling(part.combinators[index - 1])) {
      index--;
    }
    if (index == 0) return false;
    final holder = part.compounds[index - 1];
    return switch (part.combinators[index - 1]) {
      Combinator.child => _parents.file(holder, selector),
      Combinator.descendant => _ancestors.file(holder, selector),
      Combinator.adjacent || Combinator.sibling => false,
    };
  }

  /// The [AncestorBloom] bits of the tags, ids and classes of [node]'s
  /// ancestors, the elements a selector's matching walks up through.
  static Int32List _ancestorNames(DocumentArena arena, int node) {
    final words = Int32List(AncestorBloom.words);
    void set(int atom) {
      final slot = AncestorBloom.slot(atom);
      words[slot >> 5] |= 1 << (slot & 31);
    }

    var cursor = arena.parentIdx[node];
    while (cursor != DocumentArena.noNode) {
      if (arena.isElement(cursor)) {
        set(arena.tagAtom[cursor]);
        final id = arena.idAtom[cursor];
        if (id != 0) set(id);
        final end = arena.classStart[cursor] + arena.classCount[cursor];
        for (var at = arena.classStart[cursor]; at < end; at++) {
          set(arena.classPool[at]);
        }
      }
      cursor = arena.parentIdx[cursor];
    }
    return words;
  }

  static bool _isSibling(Combinator combinator) =>
      combinator == Combinator.adjacent || combinator == Combinator.sibling;

  /// Whether a selector filed here matches [node].
  bool matchesAny(DocumentArena arena, int node) {
    final matcher = _matcher;
    if (matcher == null) return true;
    Int32List? above;
    bool matches(ComplexSelector selector) {
      final slots = selector.ancestorSlots;
      if (slots.isNotEmpty) {
        // Names the selector needs above the element that none of its
        // ancestors carries rule it out without walking up for each.
        final names = above ??= _ancestorNames(arena, node);
        for (final slot in slots) {
          if (names[slot >> 5] & (1 << (slot & 31)) == 0) return false;
        }
      }
      return matcher.matches(selector, node);
    }

    if (_hosts && arena.shadow.rootOf(node) != DocumentArena.noNode) {
      return true;
    }
    if (_subjects.any(arena, node, matches)) return true;
    final parent = arena.parentIdx[node];
    final hasParent = parent != DocumentArena.noNode && arena.isElement(parent);
    if (hasParent && _parents.any(arena, parent, matches)) return true;
    if (_ancestors.isEmpty) return false;
    var cursor = parent;
    while (cursor != DocumentArena.noNode) {
      if (arena.isElement(cursor) && _ancestors.any(arena, cursor, matches)) {
        return true;
      }
      cursor = arena.parentIdx[cursor];
    }
    return false;
  }
}

/// Which elements a layout estimate cannot guess from the document alone:
/// those some rule may hide, take out of the flow, move up or animate.
/// Layout estimates a box below the view from its text and its block
/// elements; an element none of these rules matches changes neither what
/// shows nor where, so it can wait unstyled until it scrolls near.
final class EstimateRisk {
  EstimateRisk(SelectorMatcher matcher)
    : _rules = RuleReach(matcher),
      _atoms = matcher.arena.atoms;

  /// A risk that reads what [other] filed, as [RuleReach.borrowing] does.
  EstimateRisk.borrowing(EstimateRisk other, SelectorMatcher matcher)
    : _rules = RuleReach.borrowing(other._rules, matcher),
      _atoms = matcher.arena.atoms;

  /// What [other] filed, held for engines to come, as [RuleReach.lent].
  EstimateRisk.lent(EstimateRisk other)
    : _rules = RuleReach.lent(other._rules),
      _atoms = other._atoms;

  final RuleReach _rules;

  /// The names the sheets' list values were written with.
  final AtomTable _atoms;

  void clear() => _rules.clear();

  /// Records [rule] if its declarations set what an estimate reads.
  void addRule(StyleRule rule) {
    if (_matters(rule.block, _atoms)) _rules.add(rule.selector);
  }

  /// Whether every element is at risk, so nothing can wait.
  bool get everything => _rules.everything;

  /// Whether a rule, or [node]'s own `style` attribute, may set on it what
  /// an estimate reads.
  bool reaches(DocumentArena arena, int node) {
    if (_rules.matchesAny(arena, node)) return true;
    final inline = arena.attribute(node, Atoms.style);
    if (inline == null || inline.isEmpty) return false;
    final text = inline.toLowerCase();
    return _inlineWords.any(text.contains);
  }

  static const _inlineWords = [
    'position',
    'top',
    'bottom',
    'inset',
    'transform',
    'translate',
    'rotate',
    'scale',
    'margin',
    'display',
    'animation',
    'all',
  ];

  static const _deferredNames = {
    'position',
    'top',
    'bottom',
    'inset',
    'inset-block',
    'inset-block-start',
    'inset-block-end',
    'transform',
    'translate',
    'rotate',
    'scale',
    'margin',
    'margin-top',
    'margin-bottom',
    'margin-block',
    'margin-block-start',
    'margin-block-end',
    'display',
    'animation',
    'animation-name',
    'all',
  };

  static bool _matters(DeclarationBlock block, AtomTable atoms) =>
      _known[block] ??= _blockMatters(block, atoms);

  /// What [_matters] found per block: a sheet parsed once is read again for
  /// every page that uses it.
  static final Expando<bool> _known = Expando('estimate risk');

  static bool _blockMatters(DeclarationBlock block, AtomTable atoms) {
    for (final declaration in block.declarations) {
      switch (declaration.kind) {
        case DeclarationKind.custom:
          continue;
        case DeclarationKind.deferred:
          if (!_deferredNames.contains(declaration.name)) continue;
          final isMargin = declaration.name.startsWith('margin');
          if (!isMargin || _mayBeNegative(declaration.raw)) return true;
        case DeclarationKind.longhand:
          final value = declaration.value;
          if (_stopsAnimations(declaration.prop, value, atoms)) continue;
          if (_longhandMatters(declaration.prop, value)) {
            return true;
          }
      }
    }
    return false;
  }

  /// Whether a margin written with `var()` may come out negative: a minus
  /// sign outside the custom property names, or a variable that may hold
  /// one, which only the cascade can tell.
  static bool _mayBeNegative(String raw) {
    final bare = raw.replaceAll(_customName, '');
    if (bare.contains('-')) return true;
    return raw.contains('var(') && !raw.contains('calc(');
  }

  static final RegExp _customName = RegExp(r'--[\w-]*');

  /// Whether [value] of [prop] is an `animation-name` of `none` alone, as
  /// a sheet writes to stop every animation for readers who ask for less
  /// motion: `* { animation: none !important }` on github.com/pricing kept
  /// every element of the page from waiting unstyled.
  static bool _stopsAnimations(int prop, CssValue? value, AtomTable atoms) {
    if (prop != Prop.animationName || value == null) return false;
    if (value.kind != ValueKind.atom) return false;
    final names = atoms.resolve(value.number.toInt()).split(',');
    return names.every((name) => name.trim().toLowerCase() == 'none');
  }

  static bool _longhandMatters(int prop, CssValue? value) {
    if (value == null) return false;
    switch (prop) {
      case Prop.position || Prop.top || Prop.bottom || Prop.animationName:
        return value.kind != ValueKind.initial &&
            !(prop == Prop.position &&
                value.kind == ValueKind.keyword &&
                value.number.toInt() == Kw.staticPosition) &&
            !(prop == Prop.animationName && value.kind == ValueKind.none);
      case Prop.transform || Prop.translate || Prop.rotate || Prop.scale:
        return value.kind != ValueKind.none && value.kind != ValueKind.initial;
      case Prop.display:
        return value.kind == ValueKind.none ||
            value.kind == ValueKind.inherit ||
            value.kind == ValueKind.unsetKeyword ||
            (value.kind == ValueKind.keyword &&
                value.number.toInt() == Kw.none);
      case Prop.marginTop || Prop.marginBottom:
        return value.math != null ||
            value.kind == ValueKind.inherit ||
            value.px < 0 ||
            value.percent < 0 ||
            value.em < 0 ||
            value.rem < 0 ||
            value.vw < 0 ||
            value.vh < 0 ||
            value.cqw < 0 ||
            value.cqh < 0 ||
            value.ch < 0 ||
            value.ex < 0;
      default:
        return false;
    }
  }
}
