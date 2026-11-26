import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/cascade/auto_direction.dart';
import 'package:fluffy_css/src/forms/forms.dart';
import 'package:fluffy_css/src/selectors/attribute_span.dart';
import 'package:fluffy_css/src/selectors/attribute_tokens.dart';
import 'package:fluffy_css/src/selectors/selector.dart';

/// Matches selectors against arena nodes, right to left.
final class SelectorMatcher {
  /// A matcher for an HTML document.
  factory SelectorMatcher(DocumentArena arena) =>
      SelectorMatcher.svg(arena).._controls = _FormPseudos(arena);

  /// A matcher for an SVG document shown on its own, whose elements are
  /// none of them form controls: the pseudo-classes of forms match
  /// nothing, and an app that matches only such documents leaves their
  /// code out.
  SelectorMatcher.svg(this.arena);

  /// The pseudo-classes of form controls; `null` for [SelectorMatcher.svg].
  _FormPseudos? _controls;

  final DocumentArena arena;

  /// The element `:scope` stands for; [DocumentArena.noNode] means the root
  /// element, as at the top of a document.
  int scope = DocumentArena.noNode;

  /// The shadow root a rule being matched comes from. `:host` is that
  /// root's host; it matches nothing for a rule outside any shadow tree.
  int hostRoot = DocumentArena.noNode;

  bool matches(ComplexSelector selector, int node) =>
      _matchFrom(selector, selector.compounds.length - 1, node) == _matched;

  /// How matching a compound and what is left of it ended, as Blink tells
  /// them apart: matched; failed for this element only; failed for every
  /// sibling of it too, because what failed was above them all; or failed
  /// for every element an outer step could try next.
  static const int _matched = 0;
  static const int _failsHere = 1;
  static const int _failsSiblings = 2;
  static const int _failsAll = 3;

  int _matchFrom(ComplexSelector selector, int index, int node) {
    if (!compoundMatches(selector.compounds[index], node)) return _failsHere;
    if (index == 0) return _matched;
    final combinator = selector.combinators[index - 1];
    switch (combinator) {
      case Combinator.child:
        final parent = arena.parentIdx[node];
        if (parent == DocumentArena.noNode) return _failsAll;
        // Every sibling of [node] has the same parent.
        return switch (_matchFrom(selector, index - 1, parent)) {
          _failsHere => _failsSiblings,
          final result => result,
        };
      case Combinator.descendant:
        var ancestor = arena.parentIdx[node];
        while (ancestor != DocumentArena.noNode) {
          final result = _matchFrom(selector, index - 1, ancestor);
          if (result == _matched || result == _failsAll) return result;
          ancestor = arena.parentIdx[ancestor];
        }
        // An outer step only moves to elements with fewer ancestors.
        return _failsAll;
      case Combinator.adjacent:
        final previous = _previousElement(node);
        if (previous == DocumentArena.noNode) return _failsSiblings;
        return _matchFrom(selector, index - 1, previous);
      case Combinator.sibling:
        var previous = _previousElement(node);
        while (previous != DocumentArena.noNode) {
          final result = _matchFrom(selector, index - 1, previous);
          if (result != _failsHere) return result;
          previous = _previousElement(previous);
        }
        return _failsSiblings;
    }
  }

  int _previousElement(int node) {
    var previous = arena.prevSiblingIdx[node];
    while (previous != DocumentArena.noNode && !arena.isElement(previous)) {
      previous = arena.prevSiblingIdx[previous];
    }
    return previous;
  }

  int _nextElement(int node) {
    var next = arena.nextSiblingIdx[node];
    while (next != DocumentArena.noNode && !arena.isElement(next)) {
      next = arena.nextSiblingIdx[next];
    }
    return next;
  }

  bool compoundMatches(CompoundSelector compound, int node) {
    if (!arena.isElement(node)) return false;
    if (compound.tag >= 0 && arena.tagAtom[node] != compound.tag) return false;
    if (compound.id != 0 && arena.idAtom[node] != compound.id) return false;
    if (compound.classes.isNotEmpty && !_hasClasses(compound.classes, node)) {
      return false;
    }
    for (final attribute in compound.attributes) {
      if (!_attributeMatches(attribute, node)) return false;
    }
    for (final pseudo in compound.pseudos) {
      if (!_pseudoMatches(pseudo, node)) return false;
    }
    return true;
  }

  /// Whether every pseudo-class of [pseudos] holds for [node].
  bool pseudosMatch(List<PseudoSelector> pseudos, int node) {
    for (final pseudo in pseudos) {
      if (!_pseudoMatches(pseudo, node)) return false;
    }
    return true;
  }

  /// Whether the pseudo-class [pseudo] holds for [node].
  bool pseudoHolds(PseudoSelector pseudo, int node) =>
      _pseudoMatches(pseudo, node);

  bool _hasClasses(List<int> required, int node) {
    if (arena.classCount[node] == 0) return false;
    for (final wanted in required) {
      if (!arena.hasClass(node, wanted)) return false;
    }
    return true;
  }

  bool _attributeMatches(AttributeSelector selector, int node) {
    if (selector.operator == AttributeOperator.exists) {
      return arena.hasAttribute(node, selector.name);
    }
    final slot = arena.findAttribute(node, selector.name);
    if (slot == DocumentArena.noNode) return false;
    if (AttributeSpan.matches(arena, slot, selector) case final answer?) {
      return answer;
    }
    return attributeValueMatches(selector, arena.attributeAt(slot));
  }

  /// Whether an attribute with value [raw] satisfies [selector], which is
  /// taken to name that attribute.
  bool attributeValueMatches(AttributeSelector selector, String raw) {
    if (selector.operator == AttributeOperator.exists) return true;
    final actual = switch (selector.ignoreCase) {
      true => raw.toLowerCase(),
      false => raw,
    };
    final expected = switch (selector.ignoreCase) {
      true => selector.value.toLowerCase(),
      false => selector.value,
    };
    return switch (selector.operator) {
      AttributeOperator.exists => true,
      AttributeOperator.equals => actual == expected,
      AttributeOperator.includes => AttributeTokens.contains(actual, expected),
      AttributeOperator.dashMatch =>
        actual == expected || actual.startsWith('$expected-'),
      AttributeOperator.prefix =>
        expected.isNotEmpty && actual.startsWith(expected),
      AttributeOperator.suffix =>
        expected.isNotEmpty && actual.endsWith(expected),
      AttributeOperator.substring =>
        expected.isNotEmpty && actual.contains(expected),
    };
  }

  bool _inTopLayerAs(int node, int kind) {
    if (arena.stateFlags[node] & StateFlags.topLayer == 0) return false;
    return arena.topLayer.kindOf(node) == kind;
  }

  late final int _openAtom = arena.atoms.intern('open');

  /// Whether [node] shows what it hides: a `details` or `dialog` that is
  /// open, or a `select` whose choices are showing.
  bool _isOpen(int node) => switch (arena.tagAtom[node]) {
    Atoms.details || Atoms.dialog => arena.hasAttribute(node, _openAtom),
    Atoms.select => arena.controls.openPicker == node,
    _ => false,
  };

  bool _pseudoMatches(PseudoSelector pseudo, int node) {
    switch (pseudo.kind) {
      case PseudoKind.hover:
        return arena.stateFlags[node] & StateFlags.hover != 0;
      case PseudoKind.active:
        return arena.stateFlags[node] & StateFlags.active != 0;
      case PseudoKind.focus:
        return arena.stateFlags[node] & StateFlags.focus != 0;
      case PseudoKind.focusWithin:
        return arena.stateFlags[node] & StateFlags.focusWithin != 0;
      case PseudoKind.focusVisible:
        return arena.stateFlags[node] & StateFlags.focusVisible != 0;
      case PseudoKind.fullscreen:
        return arena.stateFlags[node] & StateFlags.fullscreen != 0;
      case PseudoKind.modal:
        return _inTopLayerAs(node, TopLayerKind.modal);
      case PseudoKind.activeViewTransition:
        return arena.viewTransitionRoots.contains(node);
      case PseudoKind.popoverOpen:
        return _inTopLayerAs(node, TopLayerKind.popover);
      case PseudoKind.open:
        return _isOpen(node);
      case PseudoKind.firstChild:
        return _previousElement(node) == DocumentArena.noNode;
      case PseudoKind.lastChild:
        return _nextElement(node) == DocumentArena.noNode;
      case PseudoKind.onlyChild:
        return _previousElement(node) == DocumentArena.noNode &&
            _nextElement(node) == DocumentArena.noNode;
      case PseudoKind.nthChild:
        return _nth(pseudo, _position(node, ofType: false, fromEnd: false));
      case PseudoKind.nthLastChild:
        return _nth(pseudo, _position(node, ofType: false, fromEnd: true));
      case PseudoKind.nthOfType:
        return _nth(pseudo, _position(node, ofType: true, fromEnd: false));
      case PseudoKind.nthLastOfType:
        return _nth(pseudo, _position(node, ofType: true, fromEnd: true));
      case PseudoKind.firstOfType:
        return _position(node, ofType: true, fromEnd: false) == 1;
      case PseudoKind.lastOfType:
        return _position(node, ofType: true, fromEnd: true) == 1;
      case PseudoKind.onlyOfType:
        return _position(node, ofType: true, fromEnd: false) == 1 &&
            _position(node, ofType: true, fromEnd: true) == 1;
      case PseudoKind.root:
        final parent = arena.parentIdx[node];
        return parent != DocumentArena.noNode &&
            arena.tagAtom[parent] == Atoms.document;
      case PseudoKind.empty:
        return _isEmpty(node);
      case PseudoKind.not:
        return !_anyMatches(pseudo.arguments, node);
      case PseudoKind.isMatch:
        return _anyMatches(pseudo.arguments, node);
      case PseudoKind.disabled ||
          PseudoKind.enabled ||
          PseudoKind.checked ||
          PseudoKind.required ||
          PseudoKind.optional ||
          PseudoKind.placeholderShown ||
          PseudoKind.valid ||
          PseudoKind.invalid ||
          PseudoKind.inRange ||
          PseudoKind.outOfRange ||
          PseudoKind.defaultState ||
          PseudoKind.indeterminate ||
          PseudoKind.userValid ||
          PseudoKind.userInvalid:
        return _controls?.matches(pseudo.kind, node) ?? false;
      case PseudoKind.link:
        return arena.tagAtom[node] == Atoms.a &&
            arena.hasAttribute(node, Atoms.hrefAttr);
      case PseudoKind.scope:
        if (scope != DocumentArena.noNode) return node == scope;
        final parent = arena.parentIdx[node];
        return parent != DocumentArena.noNode &&
            arena.tagAtom[parent] == Atoms.document;
      case PseudoKind.has:
        for (final relative in pseudo.arguments) {
          if (_hasMatch(relative, node)) return true;
        }
        return false;
      case PseudoKind.host:
        final host = _hostOf(node);
        if (host == DocumentArena.noNode) return false;
        if (pseudo.arguments.isEmpty) return true;
        return _anyMatches(pseudo.arguments, host);
      case PseudoKind.hostContext:
        var cursor = _hostOf(node);
        while (cursor != DocumentArena.noNode) {
          if (_anyMatches(pseudo.arguments, cursor)) return true;
          cursor = arena.flatParent(cursor);
        }
        return false;
      case PseudoKind.lang:
        return _languageMatches(pseudo.languages, node);
      case PseudoKind.dir:
        return _directionOf(node) == pseudo.languages.first;
      case PseudoKind.defined:
        return _isDefined(node);
      case PseudoKind.state:
        return arena.internals.hasState(node, pseudo.name);
      case PseudoKind.always:
        return true;
      case PseudoKind.never:
        return false;
      case PseudoKind.readOnly:
        return !_isEditable(node);
      case PseudoKind.readWrite:
        return _isEditable(node);
    }
  }

  late final int _langAtom = arena.atoms.intern('lang');
  late final int _dirAtom = arena.atoms.intern('dir');
  late final int _bdiAtom = arena.atoms.intern('bdi');

  /// `ltr` or `rtl`: the directionality of [node], as its `dir` says, as its
  /// first strong character says for `auto` and `<bdi>`, or as its parent's.
  String _directionOf(int node) {
    final named = arena.attribute(node, _dirAtom)?.trim().toLowerCase();
    if (named == 'ltr' || named == 'rtl') return named ?? 'ltr';
    final isolated = named == 'auto' || arena.tagAtom[node] == _bdiAtom;
    if (isolated) {
      return switch (AutoDirection.ofText(arena, node, _dirAtom, _bdiAtom)) {
        AutoDirection.rtl => 'rtl',
        _ => 'ltr',
      };
    }
    final parent = arena.flatParent(node);
    if (parent == DocumentArena.noNode || !arena.isElement(parent)) {
      return 'ltr';
    }
    return _directionOf(parent);
  }

  /// Whether the language [node] inherits from the closest `lang` attribute
  /// is one of [ranges] or a subtag of one: `en` matches `en-US`.
  bool _languageMatches(List<String> ranges, int node) {
    final language = _languageOf(node);
    if (language == null) return false;
    for (final range in ranges) {
      if (language == range) return true;
      final subtag =
          language.length > range.length &&
          language.codeUnitAt(range.length) == 0x2D &&
          language.startsWith(range);
      if (subtag) return true;
    }
    return false;
  }

  /// The language [node] is in: the `lang` of it or its nearest ancestor
  /// that has one, lowercased, or `null`. Kept for every element on the way
  /// while a pass runs, so a page of `:lang()` rules walks each chain once.
  String? _languageOf(int node) {
    final kept = _inPass && node < _languageStamp.length;
    if (kept && _languageStamp[node] == _passSerial) return _languages[node];
    final declared = arena.attribute(node, _langAtom);
    final parent = arena.flatParent(node);
    final language = switch (declared) {
      final value? => value.trim().toLowerCase(),
      null when parent == DocumentArena.noNode => null,
      null => _languageOf(parent),
    };
    if (kept) {
      _languageStamp[node] = _passSerial;
      _languages[node] = language;
    }
    return language;
  }

  var _languageStamp = Int32List(0);
  var _languages = <String?>[];

  bool _anyMatches(List<ComplexSelector> selectors, int node) {
    for (final selector in selectors) {
      if (matches(selector, node)) return true;
    }
    return false;
  }

  /// Answers of `:has()` per relative selector and anchor, kept while a
  /// style pass runs so several rules asking the same question share one
  /// subtree walk. `null` outside a pass, when the tree may change.
  Map<ComplexSelector, Map<int, bool>>? _hasMemo;

  /// Marks the start of a pass over a tree that stays as it is until
  /// [endPass]. Answers that cost a walk over siblings or descendants are
  /// kept meanwhile, so each is worked out once.
  void beginPass() {
    _hasMemo = {};
    _passSerial++;
    final needed = arena.length;
    if (_stamp.length < needed) {
      _stamp = Int32List(needed);
      _elementIndex = Int32List(needed);
      _typeIndex = Int32List(needed);
      _elementFromEnd = Int32List(needed);
      _typeFromEnd = Int32List(needed);
    }
    if (_languageStamp.length < needed) {
      _languageStamp = Int32List(needed);
      _languages = List<String?>.filled(needed, null);
    }
    _inPass = true;
  }

  void endPass() {
    _hasMemo = null;
    _inPass = false;
  }

  /// Answers of `:has()` worked out outside a pass, for elements styled
  /// one at a time as layout reaches them, kept while the tree, its
  /// attributes and the states of its elements stay as they are: github.com
  /// styled thousands of elements so in one layout, each walking the
  /// subtrees its `:has()` rules ask about again, 20 ms in a read.
  Map<ComplexSelector, Map<int, bool>> _idleMemo = {};
  var _idleStructure = -1;
  var _idleAttributes = -1;
  var _idleFlags = -1;
  var _idleAnswers = 0;

  Map<ComplexSelector, Map<int, bool>> _answersBetweenPasses() {
    final held =
        _idleStructure == arena.structureVersion &&
        _idleAttributes == arena.attributeVersion &&
        _idleFlags == arena.styleFlagVersion &&
        _idleAnswers < _maxIdleAnswers;
    if (held) {
      _idleAnswers++;
      return _idleMemo;
    }
    _idleMemo = {};
    _idleStructure = arena.structureVersion;
    _idleAttributes = arena.attributeVersion;
    _idleFlags = arena.styleFlagVersion;
    _idleAnswers = 0;
    return _idleMemo;
  }

  /// Answers kept between passes at most before they are worked out again.
  static const _maxIdleAnswers = 1 << 18;

  var _inPass = false;
  var _passSerial = 0;
  var _stamp = Int32List(0);
  var _elementIndex = Int32List(0);
  var _typeIndex = Int32List(0);
  var _elementFromEnd = Int32List(0);
  var _typeFromEnd = Int32List(0);
  final Map<int, int> _typeCounts = {};

  /// Whether some element related to [anchor] by the leading combinator of
  /// [relative] (a selector written `:scope <combinator> ...`) matches it.
  bool _hasMatch(ComplexSelector relative, int anchor) {
    if (hostRoot != DocumentArena.noNode) return _hasUncached(relative, anchor);
    final memo = _hasMemo ?? _answersBetweenPasses();
    final answers = memo.putIfAbsent(relative, () => {});
    final known = answers[anchor];
    if (known != null) return known;
    return answers[anchor] = _hasUncached(relative, anchor);
  }

  bool _hasUncached(ComplexSelector relative, int anchor) {
    final saved = scope;
    scope = anchor;
    try {
      final combinators = relative.combinators;
      final reachesDescendants = switch (combinators.isEmpty) {
        true => true,
        false =>
          combinators.first == Combinator.child ||
              combinators.first == Combinator.descendant,
      };
      final depth = _depthOf(relative);
      if (reachesDescendants) return _anyDescendant(relative, anchor, depth);
      // A chain of `+` and `~` only names following siblings; no element
      // inside one of them can link back to the anchor.
      final staysOnSiblings = combinators.every(
        (combinator) =>
            combinator == Combinator.adjacent ||
            combinator == Combinator.sibling,
      );
      var sibling = _nextElement(anchor);
      while (sibling != DocumentArena.noNode) {
        if (matches(relative, sibling)) return true;
        if (!staysOnSiblings && _anyDescendant(relative, sibling, depth)) {
          return true;
        }
        sibling = _nextElement(sibling);
      }
      return false;
    } finally {
      scope = saved;
    }
  }

  /// How many levels below the anchor, or below the sibling a leading `+`
  /// or `~` steps to, the subject of [relative] sits when only `>`, `+`
  /// and `~` join it: `:has(> li > a)` looks at grandchildren alone. `-1`
  /// when a descendant combinator lets it sit at any depth.
  static int _depthOf(ComplexSelector relative) {
    var depth = 0;
    for (final combinator in relative.combinators) {
      switch (combinator) {
        case Combinator.descendant:
          return -1;
        case Combinator.child:
          depth++;
        case Combinator.adjacent || Combinator.sibling:
          break;
      }
    }
    return depth;
  }

  /// Whether an element below [node] matches [relative]: at [depth] levels
  /// down only, or at any depth when it is negative.
  bool _anyDescendant(ComplexSelector relative, int node, int depth) {
    if (depth == 0) return false;
    var child = arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child)) {
        final atDepth = depth < 0 || depth == 1;
        if (atDepth && matches(relative, child)) return true;
        if (depth != 1 && _anyDescendant(relative, child, depth - 1)) {
          return true;
        }
      }
      child = arena.nextSiblingIdx[child];
    }
    return false;
  }

  bool _isEditable(int node) {
    final tag = arena.tagAtom[node];
    if (tag == Atoms.input || tag == Atoms.textarea) {
      if (_controls?.isEditable(node) case final editable?) return editable;
    }
    var cursor = node;
    while (cursor != DocumentArena.noNode) {
      final value = arena.attribute(cursor, _editableAtom);
      if (value != null) {
        return switch (value.toLowerCase()) {
          '' || 'true' || 'plaintext-only' => true,
          _ => false,
        };
      }
      cursor = arena.parentIdx[cursor];
    }
    return false;
  }

  late final int _editableAtom = arena.atoms.intern('contenteditable');

  bool _isEmpty(int node) {
    var child = arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child)) return false;
      if (arena.tagAtom[child] == Atoms.text &&
          arena.textOf(child).isNotEmpty) {
        return false;
      }
      child = arena.nextSiblingIdx[child];
    }
    return true;
  }

  int _position(int node, {required bool ofType, required bool fromEnd}) {
    if (_inPass) {
      final known = _knownPosition(node, ofType: ofType, fromEnd: fromEnd);
      if (known != 0) return known;
    }
    final tag = arena.tagAtom[node];
    var count = 1;
    var cursor = switch (fromEnd) {
      true => _nextElement(node),
      false => _previousElement(node),
    };
    while (cursor != DocumentArena.noNode) {
      if (!ofType || arena.tagAtom[cursor] == tag) count++;
      cursor = switch (fromEnd) {
        true => _nextElement(cursor),
        false => _previousElement(cursor),
      };
    }
    return count;
  }

  /// The position of [node] among its siblings, from the numbers worked out
  /// for all of a parent's children at once, or `0` when they cannot be.
  int _knownPosition(
    int node, {
    required bool ofType,
    required bool fromEnd,
  }) {
    final parent = arena.parentIdx[node];
    if (parent == DocumentArena.noNode ||
        parent >= _stamp.length ||
        node >= _stamp.length) {
      return 0;
    }
    if (_stamp[parent] != _passSerial && !_indexChildren(parent)) return 0;
    return switch ((ofType, fromEnd)) {
      (false, false) => _elementIndex[node],
      (false, true) => _elementFromEnd[node],
      (true, false) => _typeIndex[node],
      (true, true) => _typeFromEnd[node],
    };
  }

  /// Numbers every element child of [parent] from both ends, overall and
  /// among those of its own tag. Returns whether that was possible.
  bool _indexChildren(int parent) {
    var count = 0;
    _typeCounts.clear();
    var child = arena.firstChildIdx[parent];
    while (child != DocumentArena.noNode) {
      if (child >= _stamp.length) return false;
      if (arena.isElement(child)) {
        count++;
        _elementIndex[child] = count;
        final seen = (_typeCounts[arena.tagAtom[child]] ?? 0) + 1;
        _typeCounts[arena.tagAtom[child]] = seen;
        _typeIndex[child] = seen;
      }
      child = arena.nextSiblingIdx[child];
    }
    child = arena.firstChildIdx[parent];
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child)) {
        _elementFromEnd[child] = count - _elementIndex[child] + 1;
        final total = _typeCounts[arena.tagAtom[child]] ?? 0;
        _typeFromEnd[child] = total - _typeIndex[child] + 1;
      }
      child = arena.nextSiblingIdx[child];
    }
    _stamp[parent] = _passSerial;
    return true;
  }

  bool _nth(PseudoSelector pseudo, int position) {
    final step = pseudo.stepA;
    final offset = pseudo.offsetB;
    if (step == 0) return position == offset;
    final distance = position - offset;
    if (distance % step != 0) return false;
    return distance ~/ step >= 0;
  }

  /// A name with a dash is a custom element: defined once script ran its
  /// constructor. Every other element counts as defined.
  bool _isDefined(int node) {
    final name = arena.atoms.resolve(arena.tagAtom[node]);
    if (!name.contains('-')) return true;
    return arena.definedElements.contains(node);
  }

  /// The host `:host` means when tested on [node]: the host itself as a
  /// subject, or the shadow root that stands for it in an ancestor link.
  int _hostOf(int node) {
    if (hostRoot == DocumentArena.noNode) return DocumentArena.noNode;
    final host = arena.shadow.hostOf(hostRoot);
    if (node == host || node == hostRoot) return host;
    return DocumentArena.noNode;
  }
}

/// The pseudo-classes of form controls, which only a matcher for an HTML
/// document answers.
final class _FormPseudos {
  _FormPseudos(this.arena);

  final DocumentArena arena;
  late final FormControls _forms = FormControls(arena);
  late final FormValidity _validity = FormValidity(_forms);
  late final int _requiredAtom = _forms.requiredAtom;
  late final int _placeholderAtom = arena.atoms.intern('placeholder');

  bool matches(PseudoKind kind, int node) {
    switch (kind) {
      case PseudoKind.disabled:
        return _canBeDisabled(node) && _isDisabled(node);
      case PseudoKind.enabled:
        return _canBeDisabled(node) && !_isDisabled(node);
      case PseudoKind.checked:
        return switch (arena.tagAtom[node]) {
          Atoms.input => _isCheckable(node) && arena.controls.isChecked(node),
          Atoms.option => _forms.isOptionChecked(node),
          _ => false,
        };
      case PseudoKind.required:
        return _takesRequired(node) && arena.hasAttribute(node, _requiredAtom);
      case PseudoKind.optional:
        return (_takesRequired(node) || arena.tagAtom[node] == Atoms.button) &&
            !arena.hasAttribute(node, _requiredAtom);
      case PseudoKind.placeholderShown:
        return _placeholderShown(node);
      case PseudoKind.valid:
        if (_isGroup(node)) return !_validity.groupIsInvalid(node);
        return _validity.isValid(node);
      case PseudoKind.invalid:
        if (_isGroup(node)) return _validity.groupIsInvalid(node);
        return _validity.isInvalid(node);
      case PseudoKind.inRange || PseudoKind.outOfRange:
        if (!_validity.hasRange(node) || !_validity.willValidate(node)) {
          return false;
        }
        final failures = _validity.check(node);
        final outside = failures.rangeUnderflow || failures.rangeOverflow;
        return outside == (kind == PseudoKind.outOfRange);
      case PseudoKind.defaultState:
        return _isDefault(node);
      case PseudoKind.indeterminate:
        return _isIndeterminate(node);
      case PseudoKind.userValid:
        return arena.controls.isInteracted(node) && _validity.isValid(node);
      case PseudoKind.userInvalid:
        return arena.controls.isInteracted(node) && _validity.isInvalid(node);
      default:
        return false;
    }
  }

  /// Whether the `input` or `textarea` [node] can be typed in.
  bool isEditable(int node) {
    final typed =
        arena.tagAtom[node] == Atoms.textarea ||
        FormControls.editableTypes.contains(_forms.inputType(node));
    return typed &&
        !arena.hasAttribute(node, _forms.readonlyAtom) &&
        !_forms.isDisabled(node);
  }

  bool _canBeDisabled(int node) => switch (arena.tagAtom[node]) {
    Atoms.button ||
    Atoms.input ||
    Atoms.select ||
    Atoms.textarea ||
    Atoms.option ||
    Atoms.fieldset => true,
    _ =>
      arena.tagAtom[node] == _forms.optgroupAtom ||
          arena.internals.isFormAssociated(node),
  };

  bool _isDisabled(int node) {
    if (arena.tagAtom[node] == _forms.optgroupAtom) {
      return arena.hasAttribute(node, Atoms.disabled);
    }
    return _forms.isDisabled(node);
  }

  bool _isCheckable(int node) => switch (_forms.inputType(node)) {
    'checkbox' || 'radio' => true,
    _ => false,
  };

  bool _takesRequired(int node) => switch (arena.tagAtom[node]) {
    Atoms.input || Atoms.select || Atoms.textarea => true,
    _ => false,
  };

  bool _isGroup(int node) => switch (arena.tagAtom[node]) {
    Atoms.form || Atoms.fieldset => true,
    _ => false,
  };

  bool _placeholderShown(int node) {
    final tag = arena.tagAtom[node];
    if (tag != Atoms.input && tag != Atoms.textarea) return false;
    if (!arena.hasAttribute(node, _placeholderAtom)) return false;
    if (tag == Atoms.textarea) return arena.controls.value(node).isEmpty;
    final showsText = switch (_forms.inputType(node)) {
      'text' ||
      'search' ||
      'url' ||
      'tel' ||
      'email' ||
      'password' ||
      'number' => true,
      _ => false,
    };
    return showsText && _forms.inputValue(node).isEmpty;
  }

  bool _isDefault(int node) {
    switch (arena.tagAtom[node]) {
      case Atoms.option:
        return arena.hasAttribute(node, _forms.selectedAtom);
      case Atoms.button:
        if (_forms.buttonType(node) != 'submit') return false;
      case Atoms.input:
        final type = _forms.inputType(node);
        if (type == 'checkbox' || type == 'radio') {
          return arena.hasAttribute(node, Atoms.checked);
        }
        if (type != 'submit' && type != 'image') return false;
      default:
        return false;
    }
    final form = _forms.formOwner(node);
    return form != DocumentArena.noNode && _forms.defaultButton(form) == node;
  }

  bool _isIndeterminate(int node) {
    final tag = arena.tagAtom[node];
    if (tag == _forms.progressAtom) {
      return !arena.hasAttribute(node, Atoms.valueAttr);
    }
    if (tag != Atoms.input) return false;
    return switch (_forms.inputType(node)) {
      'checkbox' => arena.controls.isIndeterminate(node),
      'radio' => !_forms.radioGroup(node).any(arena.controls.isChecked),
      _ => false,
    };
  }
}
