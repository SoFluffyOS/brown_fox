import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/selectors/selector.dart';

/// Matches selectors against arena nodes, right to left.
final class SelectorMatcher {
  SelectorMatcher(this.arena);

  final DocumentArena arena;

  /// The element `:scope` stands for; [DocumentArena.noNode] means the root
  /// element, as at the top of a document.
  int scope = DocumentArena.noNode;

  /// The shadow root a rule being matched comes from. `:host` is that
  /// root's host; it matches nothing for a rule outside any shadow tree.
  int hostRoot = DocumentArena.noNode;

  bool matches(ComplexSelector selector, int node) =>
      _matchFrom(selector, selector.compounds.length - 1, node);

  bool _matchFrom(ComplexSelector selector, int index, int node) {
    if (!compoundMatches(selector.compounds[index], node)) return false;
    if (index == 0) return true;
    final combinator = selector.combinators[index - 1];
    switch (combinator) {
      case Combinator.child:
        final parent = arena.parentIdx[node];
        if (parent == DocumentArena.noNode) return false;
        return _matchFrom(selector, index - 1, parent);
      case Combinator.descendant:
        var ancestor = arena.parentIdx[node];
        while (ancestor != DocumentArena.noNode) {
          if (_matchFrom(selector, index - 1, ancestor)) return true;
          ancestor = arena.parentIdx[ancestor];
        }
        return false;
      case Combinator.adjacent:
        final previous = _previousElement(node);
        if (previous == DocumentArena.noNode) return false;
        return _matchFrom(selector, index - 1, previous);
      case Combinator.sibling:
        var previous = _previousElement(node);
        while (previous != DocumentArena.noNode) {
          if (_matchFrom(selector, index - 1, previous)) return true;
          previous = _previousElement(previous);
        }
        return false;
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

  bool _hasClasses(List<int> required, int node) {
    if (arena.classCount[node] == 0) return false;
    for (final wanted in required) {
      if (!arena.hasClass(node, wanted)) return false;
    }
    return true;
  }

  bool _attributeMatches(AttributeSelector selector, int node) {
    final raw = arena.attribute(node, selector.name);
    if (raw == null) return false;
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
      AttributeOperator.includes =>
        actual.split(RegExp(r'\s+')).contains(expected),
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

  bool _pseudoMatches(PseudoSelector pseudo, int node) {
    switch (pseudo.kind) {
      case PseudoKind.hover:
        return arena.stateFlags[node] & StateFlags.hover != 0;
      case PseudoKind.active:
        return arena.stateFlags[node] & StateFlags.active != 0;
      case PseudoKind.focus:
        return arena.stateFlags[node] & StateFlags.focus != 0;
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
      case PseudoKind.disabled:
        return arena.hasAttribute(node, Atoms.disabled);
      case PseudoKind.enabled:
        return _isFormControl(node) &&
            !arena.hasAttribute(node, Atoms.disabled);
      case PseudoKind.checked:
        return arena.hasAttribute(node, Atoms.checked);
      case PseudoKind.link:
        return arena.tagAtom[node] == Atoms.a &&
            arena.hasAttribute(node, Atoms.hrefAttr);
      case PseudoKind.scope:
        if (scope != DocumentArena.noNode) return node == scope;
        final parent = arena.parentIdx[node];
        return parent != DocumentArena.noNode &&
            arena.tagAtom[parent] == Atoms.document;
      case PseudoKind.has:
        return pseudo.arguments.any((relative) => _hasMatch(relative, node));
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
      case PseudoKind.defined:
        return _isDefined(node);
      case PseudoKind.always:
        return true;
      case PseudoKind.never:
        return false;
      case PseudoKind.readOnly:
        return !_isEditable(node);
      case PseudoKind.readWrite:
        return _isEditable(node);
      case PseudoKind.required:
        return _isFormControl(node) &&
            arena.hasAttribute(node, arena.atoms.intern('required'));
      case PseudoKind.optional:
        return _isFormControl(node) &&
            !arena.hasAttribute(node, arena.atoms.intern('required'));
      case PseudoKind.placeholderShown:
        final tag = arena.tagAtom[node];
        if (tag != Atoms.input && tag != Atoms.textarea) return false;
        if (!arena.hasAttribute(node, Atoms.placeholder)) return false;
        final value = arena.attribute(node, Atoms.valueAttr) ?? '';
        return value.isEmpty;
    }
  }

  bool _anyMatches(List<ComplexSelector> selectors, int node) {
    for (final selector in selectors) {
      if (matches(selector, node)) return true;
    }
    return false;
  }

  /// Whether some element related to [anchor] by the leading combinator of
  /// [relative] (a selector written `:scope <combinator> ...`) matches it.
  bool _hasMatch(ComplexSelector relative, int anchor) {
    final saved = scope;
    scope = anchor;
    try {
      final reachesDescendants = switch (relative.combinators.isEmpty) {
        true => true,
        false =>
          relative.combinators.first == Combinator.child ||
              relative.combinators.first == Combinator.descendant,
      };
      if (reachesDescendants) return _anyDescendant(relative, anchor);
      var sibling = _nextElement(anchor);
      while (sibling != DocumentArena.noNode) {
        if (matches(relative, sibling) || _anyDescendant(relative, sibling)) {
          return true;
        }
        sibling = _nextElement(sibling);
      }
      return false;
    } finally {
      scope = saved;
    }
  }

  bool _anyDescendant(ComplexSelector relative, int node) {
    var child = arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child)) {
        if (matches(relative, child) || _anyDescendant(relative, child)) {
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
      return !arena.hasAttribute(node, arena.atoms.intern('readonly')) &&
          !arena.hasAttribute(node, Atoms.disabled);
    }
    var cursor = node;
    final editable = arena.atoms.intern('contenteditable');
    while (cursor != DocumentArena.noNode) {
      final value = arena.attribute(cursor, editable);
      if (value != null) return value.isEmpty || value == 'true';
      cursor = arena.parentIdx[cursor];
    }
    return false;
  }

  bool _isFormControl(int node) => switch (arena.tagAtom[node]) {
    Atoms.button || Atoms.input || Atoms.select || Atoms.textarea => true,
    _ => false,
  };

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
