import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/selectors/selector.dart';

/// Matches selectors against arena nodes, right to left.
final class SelectorMatcher {
  const SelectorMatcher(this.arena);

  final DocumentArena arena;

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
        return !pseudo.arguments.any((argument) => matches(argument, node));
      case PseudoKind.isMatch:
        return pseudo.arguments.any((argument) => matches(argument, node));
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
    }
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
}
