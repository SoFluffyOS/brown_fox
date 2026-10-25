import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A `TreeWalker` or `NodeIterator`.
base class JsTraversal extends JsObject {
  JsTraversal(super.proto, this.root, this.whatToShow, this.filter);

  final int root;
  final int whatToShow;
  final Object? filter;

  @override
  String get className => 'TreeWalker';
}

final class JsTreeWalker extends JsTraversal {
  JsTreeWalker(super.proto, super.root, super.whatToShow, super.filter) {
    current = root;
  }

  int current = DocumentArena.noNode;
}

final class JsNodeIterator extends JsTraversal {
  JsNodeIterator(super.proto, super.root, super.whatToShow, super.filter) {
    reference = root;
  }

  int reference = DocumentArena.noNode;
  var pointerBefore = true;

  @override
  String get className => 'NodeIterator';
}

/// `NodeFilter`, `TreeWalker` and `NodeIterator`.
final class TraversalApi {
  TraversalApi(this.ctx);

  final DomContext ctx;

  late final JsObject walkerProto;
  late final JsObject iteratorProto;

  Interpreter get vm => ctx.vm;
  DocumentArena get arena => ctx.arena;

  static const _accept = 1;
  static const _reject = 2;

  int _typeOf(int node) {
    final tag = arena.tagAtom[node];
    return switch (tag) {
      Atoms.text => 3,
      Atoms.comment => 8,
      Atoms.document => 9,
      Atoms.doctype => 10,
      _ => switch (arena.atoms.resolve(tag) == '#fragment') {
        true => 11,
        false => 1,
      },
    };
  }

  /// The filter verdict for [node]: 1 accept, 2 reject, 3 skip.
  int _filter(JsTraversal traversal, int node) {
    final bit = 1 << (_typeOf(node) - 1);
    if (traversal.whatToShow & bit == 0) return 3;
    final filter = traversal.filter;
    if (filter == null) return _accept;
    final target = ctx.wrap(node);
    final Object? result;
    switch (filter) {
      case final JsFunction function:
        result = vm.call1(function, undefined, target);
      case final JsObject object:
        final accept = vm.getProp(object, 'acceptNode');
        if (accept is! JsFunction) return _accept;
        result = vm.call1(accept, object, target);
      default:
        return _accept;
    }
    final code = vm.toNumber(result).toInt();
    return switch (code) {
      1 || 2 || 3 => code,
      _ => 3,
    };
  }

  int _firstChild(int node) => arena.firstChildIdx[node];
  int _lastChild(int node) => arena.lastChildIdx[node];
  int _next(int node) => arena.nextSiblingIdx[node];
  int _previous(int node) => arena.prevSiblingIdx[node];
  int _parent(int node) => arena.parentIdx[node];

  void install() {
    walkerProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    iteratorProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    final filter = vm.newObject();
    const constants = {
      'FILTER_ACCEPT': 1,
      'FILTER_REJECT': 2,
      'FILTER_SKIP': 3,
      'SHOW_ALL': 0xFFFFFFFF,
      'SHOW_ELEMENT': 1,
      'SHOW_ATTRIBUTE': 2,
      'SHOW_TEXT': 4,
      'SHOW_CDATA_SECTION': 8,
      'SHOW_ENTITY_REFERENCE': 16,
      'SHOW_ENTITY': 32,
      'SHOW_PROCESSING_INSTRUCTION': 64,
      'SHOW_COMMENT': 128,
      'SHOW_DOCUMENT': 256,
      'SHOW_DOCUMENT_TYPE': 512,
      'SHOW_DOCUMENT_FRAGMENT': 1024,
      'SHOW_NOTATION': 2048,
    };
    constants.forEach(filter.put);
    vm.globalObject.put('NodeFilter', filter);
    vm.globalObject.nonEnumerable = {
      ...?vm.globalObject.nonEnumerable,
      'NodeFilter',
    };
    vm.defineConstructor(
      'TreeWalker',
      walkerProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    vm.defineConstructor(
      'NodeIterator',
      iteratorProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );

    int showOf(Object? value) => switch (value) {
      final v when identical(v, undefined) => 0xFFFFFFFF,
      final v => vm.toNumber(v).toInt() & 0xFFFFFFFF,
    };
    Object? filterOf(Object? value) => switch (value) {
      final JsObject object => object,
      _ => null,
    };
    vm.method(ctx.documentProto, 'createTreeWalker', (_, args) {
      final root = ctx.requireNode(argAt(args, 0));
      return JsTreeWalker(
        walkerProto,
        root,
        showOf(argAt(args, 1)),
        filterOf(argAt(args, 2)),
      );
    }, arity: 1);
    vm.method(ctx.documentProto, 'createNodeIterator', (_, args) {
      final root = ctx.requireNode(argAt(args, 0));
      final iterator = JsNodeIterator(
        iteratorProto,
        root,
        showOf(argAt(args, 1)),
        filterOf(argAt(args, 2)),
      );
      _live.add(WeakReference(iterator));
      ctx.beforeRemove = _adjustIterators;
      return iterator;
    }, arity: 1);
    vm
      ..fillOnFirstUse([walkerProto], _installWalker)
      ..fillOnFirstUse([iteratorProto], _installIterator);
  }

  /// The iterators scripts made, which a removal may move.
  final List<WeakReference<JsNodeIterator>> _live = [];

  /// The pre-removing steps: an iterator whose reference node is about to
  /// leave with [removed] moves to a node that stays.
  void _adjustIterators(int removed) {
    _live.removeWhere((entry) => entry.target == null);
    for (final entry in _live) {
      final iterator = entry.target;
      if (iterator == null) continue;
      final reference = iterator.reference;
      final affected =
          removed != iterator.root &&
          (reference == removed || arena.isInside(reference, removed)) &&
          arena.isInside(removed, iterator.root);
      if (!affected) continue;
      if (iterator.pointerBefore) {
        final next = _followingOutside(removed, iterator.root);
        if (next != DocumentArena.noNode) {
          iterator.reference = next;
          continue;
        }
        iterator.pointerBefore = false;
      }
      iterator.reference = _preceding(removed, iterator.root);
    }
  }

  /// The first node after [node] and its descendants inside [root].
  int _followingOutside(int node, int root) {
    var cursor = node;
    while (cursor != DocumentArena.noNode && cursor != root) {
      final sibling = _next(cursor);
      if (sibling != DocumentArena.noNode) return sibling;
      cursor = _parent(cursor);
    }
    return DocumentArena.noNode;
  }

  JsTreeWalker _walker(Object? value) {
    if (value is JsTreeWalker) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  JsNodeIterator _iterator(Object? value) {
    if (value is JsNodeIterator) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  void _installWalker() {
    vm.accessor(
      walkerProto,
      'root',
      (thisValue, _) => ctx.wrap(_walker(thisValue).root),
    );
    vm.accessor(
      walkerProto,
      'whatToShow',
      (thisValue, _) => _walker(thisValue).whatToShow,
    );
    vm.accessor(
      walkerProto,
      'filter',
      (thisValue, _) => _walker(thisValue).filter,
    );
    vm.accessor(
      walkerProto,
      'currentNode',
      (thisValue, _) => ctx.wrap(_walker(thisValue).current),
      (thisValue, args) {
        _walker(thisValue).current = ctx.requireNode(argAt(args, 0));
        return undefined;
      },
    );

    Object? move(JsTreeWalker walker, int node) {
      walker.current = node;
      return ctx.wrap(node);
    }

    vm.method(walkerProto, 'parentNode', (thisValue, _) {
      final walker = _walker(thisValue);
      var node = walker.current;
      while (node != DocumentArena.noNode && node != walker.root) {
        node = _parent(node);
        if (node != DocumentArena.noNode && _filter(walker, node) == _accept) {
          return move(walker, node);
        }
      }
      return null;
    });

    Object? traverseChildren(JsTreeWalker walker, {required bool first}) {
      var node = switch (first) {
        true => _firstChild(walker.current),
        false => _lastChild(walker.current),
      };
      while (node != DocumentArena.noNode) {
        final verdict = _filter(walker, node);
        if (verdict == _accept) return move(walker, node);
        if (verdict == 3) {
          final child = switch (first) {
            true => _firstChild(node),
            false => _lastChild(node),
          };
          if (child != DocumentArena.noNode) {
            node = child;
            continue;
          }
        }
        while (node != DocumentArena.noNode) {
          final sibling = switch (first) {
            true => _next(node),
            false => _previous(node),
          };
          if (sibling != DocumentArena.noNode) {
            node = sibling;
            break;
          }
          final parent = _parent(node);
          if (parent == DocumentArena.noNode ||
              parent == walker.root ||
              parent == walker.current) {
            return null;
          }
          node = parent;
        }
      }
      return null;
    }

    vm.method(
      walkerProto,
      'firstChild',
      (thisValue, _) => traverseChildren(_walker(thisValue), first: true),
    );
    vm.method(
      walkerProto,
      'lastChild',
      (thisValue, _) => traverseChildren(_walker(thisValue), first: false),
    );

    Object? traverseSiblings(JsTreeWalker walker, {required bool next}) {
      var node = walker.current;
      if (node == walker.root) return null;
      while (true) {
        var sibling = switch (next) {
          true => _next(node),
          false => _previous(node),
        };
        while (sibling != DocumentArena.noNode) {
          node = sibling;
          final verdict = _filter(walker, node);
          if (verdict == _accept) return move(walker, node);
          sibling = switch (next) {
            true => _firstChild(node),
            false => _lastChild(node),
          };
          if (verdict == _reject || sibling == DocumentArena.noNode) {
            sibling = switch (next) {
              true => _next(node),
              false => _previous(node),
            };
          }
        }
        node = _parent(node);
        if (node == DocumentArena.noNode || node == walker.root) return null;
        if (_filter(walker, node) == _accept) return null;
      }
    }

    vm.method(
      walkerProto,
      'nextSibling',
      (thisValue, _) => traverseSiblings(_walker(thisValue), next: true),
    );
    vm.method(
      walkerProto,
      'previousSibling',
      (thisValue, _) => traverseSiblings(_walker(thisValue), next: false),
    );

    vm.method(walkerProto, 'nextNode', (thisValue, _) {
      final walker = _walker(thisValue);
      var node = walker.current;
      var verdict = _accept;
      while (true) {
        while (verdict != _reject &&
            _firstChild(node) != DocumentArena.noNode) {
          node = _firstChild(node);
          verdict = _filter(walker, node);
          if (verdict == _accept) return move(walker, node);
        }
        var temporary = node;
        var sibling = DocumentArena.noNode;
        while (temporary != DocumentArena.noNode) {
          if (temporary == walker.root) return null;
          sibling = _next(temporary);
          if (sibling != DocumentArena.noNode) {
            node = sibling;
            break;
          }
          temporary = _parent(temporary);
        }
        if (sibling == DocumentArena.noNode) return null;
        verdict = _filter(walker, node);
        if (verdict == _accept) return move(walker, node);
      }
    });
    vm.method(walkerProto, 'previousNode', (thisValue, _) {
      final walker = _walker(thisValue);
      var node = walker.current;
      while (node != walker.root) {
        var sibling = _previous(node);
        while (sibling != DocumentArena.noNode) {
          node = sibling;
          var verdict = _filter(walker, node);
          while (verdict != _reject &&
              _lastChild(node) != DocumentArena.noNode) {
            node = _lastChild(node);
            verdict = _filter(walker, node);
          }
          if (verdict == _accept) return move(walker, node);
          sibling = _previous(node);
        }
        if (node == walker.root || _parent(node) == DocumentArena.noNode) {
          return null;
        }
        node = _parent(node);
        if (_filter(walker, node) == _accept) return move(walker, node);
      }
      return null;
    });
  }

  /// The node after [node] in document order inside [root], or `noNode`.
  int _following(int node, int root) {
    final child = _firstChild(node);
    if (child != DocumentArena.noNode) return child;
    var cursor = node;
    while (cursor != DocumentArena.noNode && cursor != root) {
      final sibling = _next(cursor);
      if (sibling != DocumentArena.noNode) return sibling;
      cursor = _parent(cursor);
    }
    return DocumentArena.noNode;
  }

  /// The node before [node] in document order inside [root], or `noNode`.
  int _preceding(int node, int root) {
    if (node == root) return DocumentArena.noNode;
    final sibling = _previous(node);
    if (sibling == DocumentArena.noNode) return _parent(node);
    var cursor = sibling;
    while (_lastChild(cursor) != DocumentArena.noNode) {
      cursor = _lastChild(cursor);
    }
    return cursor;
  }

  void _installIterator() {
    vm.accessor(
      iteratorProto,
      'root',
      (thisValue, _) => ctx.wrap(_iterator(thisValue).root),
    );
    vm.accessor(
      iteratorProto,
      'whatToShow',
      (thisValue, _) => _iterator(thisValue).whatToShow,
    );
    vm.accessor(
      iteratorProto,
      'filter',
      (thisValue, _) => _iterator(thisValue).filter,
    );
    vm.accessor(
      iteratorProto,
      'referenceNode',
      (thisValue, _) => ctx.wrap(_iterator(thisValue).reference),
    );
    vm.accessor(
      iteratorProto,
      'pointerBeforeReferenceNode',
      (thisValue, _) => _iterator(thisValue).pointerBefore,
    );
    Object? step(JsNodeIterator iterator, {required bool forward}) {
      var node = iterator.reference;
      var before = iterator.pointerBefore;
      while (true) {
        if (forward) {
          if (!before) {
            node = _following(node, iterator.root);
          } else {
            before = false;
          }
        } else {
          if (before) {
            node = _preceding(node, iterator.root);
          } else {
            before = true;
          }
        }
        if (node == DocumentArena.noNode) return null;
        if (_filter(iterator, node) == _accept) {
          iterator
            ..reference = node
            ..pointerBefore = before;
          return ctx.wrap(node);
        }
      }
    }

    vm.method(
      iteratorProto,
      'nextNode',
      (thisValue, _) => step(_iterator(thisValue), forward: true),
    );
    vm.method(
      iteratorProto,
      'previousNode',
      (thisValue, _) => step(_iterator(thisValue), forward: false),
    );
    vm.method(iteratorProto, 'detach', (_, _) => undefined);
  }
}
