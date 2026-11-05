import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/rendered_text.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A `Range`: two boundary points in a tree.
final class JsRange extends JsObject {
  JsRange(
    super.proto,
    this.startNode,
    this.startOffset,
    this.endNode,
    this.endOffset,
  );

  int startNode;
  int startOffset;
  int endNode;
  int endOffset;

  @override
  String get className => 'Range';
}

/// The page's `Selection`: at most one range.
final class JsSelection extends JsObject {
  JsSelection(super.proto);

  JsRange? range;
  var backward = false;

  @override
  String get className => 'Selection';
}

/// `Range` and `Selection`.
final class RangeApi {
  RangeApi(this.ctx, this.exceptions);

  final DomContext ctx;
  final DomExceptionApi exceptions;

  late final JsObject rangeProto;
  late final JsObject selectionProto;
  late final JsSelection selection;

  Interpreter get vm => ctx.vm;

  late final RenderedText _renderedText = RenderedText(ctx);
  DocumentArena get arena => ctx.arena;

  // ───────────── tree helpers ─────────────

  /// The boxes of [range] in document coordinates, as CSSOM View lists
  /// them: the border boxes of each element it selects whole whose parent
  /// it does not, and the part of each text node it holds, line by line.
  List<DomBox> _rangeRects(JsRange range) {
    const none = DocumentArena.noNode;
    final environment = ctx.environment;
    final startNode = range.startNode;
    final endNode = range.endNode;
    if (startNode == endNode && arena.tagAtom[startNode] == Atoms.text) {
      return environment.textRects(
        startNode,
        range.startOffset,
        range.endOffset,
      );
    }
    final first = switch (_isCharacterData(startNode)) {
      true => startNode,
      false => switch (_childAt(startNode, range.startOffset)) {
        final child when child != none => child,
        _ => _after(startNode),
      },
    };
    // The first node past the range, in tree order.
    final stop = switch (_isCharacterData(endNode)) {
      true => _next(endNode),
      false => switch (_childAt(endNode, range.endOffset)) {
        final child when child != none => child,
        _ => _after(endNode),
      },
    };
    final rects = <DomBox>[];
    final selected = <int>{};
    for (var node = first; node != none && node != stop; node = _next(node)) {
      if (arena.tagAtom[node] == Atoms.text) {
        final from = switch (node == startNode) {
          true => range.startOffset,
          false => 0,
        };
        final to = switch (node == endNode) {
          true => range.endOffset,
          false => arena.textOf(node).length,
        };
        rects.addAll(environment.textRects(node, from, to));
        continue;
      }
      final wholeElement =
          arena.isElement(node) && !_inclusiveAncestor(node, endNode);
      if (!wholeElement) continue;
      selected.add(node);
      if (!selected.contains(arena.parentIdx[node])) {
        rects.addAll(environment.clientRects(node));
      }
    }
    return rects;
  }

  /// The node after [node] in tree order, its children first.
  int _next(int node) {
    final child = arena.firstChildIdx[node];
    if (child != DocumentArena.noNode) return child;
    return _after(node);
  }

  /// The node after [node]'s subtree in tree order.
  int _after(int node) {
    var cursor = node;
    while (cursor != DocumentArena.noNode) {
      final sibling = arena.nextSiblingIdx[cursor];
      if (sibling != DocumentArena.noNode) return sibling;
      cursor = arena.parentIdx[cursor];
    }
    return DocumentArena.noNode;
  }

  bool _isCharacterData(int node) {
    final tag = arena.tagAtom[node];
    return tag == Atoms.text || tag == Atoms.comment;
  }

  String _data(int node) =>
      vm.toStringValue(vm.getProp(ctx.wrap(node), 'data'));

  void _setData(int node, String value) =>
      vm.setProp(ctx.wrap(node), 'data', value);

  int _length(int node) {
    if (_isCharacterData(node)) return _data(node).length;
    var count = 0;
    var child = arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      count++;
      child = arena.nextSiblingIdx[child];
    }
    return count;
  }

  int _index(int node) {
    var count = 0;
    var cursor = arena.prevSiblingIdx[node];
    while (cursor != DocumentArena.noNode) {
      count++;
      cursor = arena.prevSiblingIdx[cursor];
    }
    return count;
  }

  int _root(int node) {
    var cursor = node;
    while (arena.parentIdx[cursor] != DocumentArena.noNode) {
      cursor = arena.parentIdx[cursor];
    }
    return cursor;
  }

  bool _inclusiveAncestor(int ancestor, int node) =>
      arena.isInside(node, ancestor);

  int _childAt(int parent, int index) {
    var child = arena.firstChildIdx[parent];
    var at = 0;
    while (child != DocumentArena.noNode && at < index) {
      child = arena.nextSiblingIdx[child];
      at++;
    }
    return child;
  }

  /// -1, 0 or 1 for the order of boundary point A against B.
  int _compare(int nodeA, int offsetA, int nodeB, int offsetB) {
    if (nodeA == nodeB) return offsetA.compareTo(offsetB).sign;
    if (_inclusiveAncestor(nodeB, nodeA)) {
      // A is inside B: find B's child that holds A.
      var child = nodeA;
      while (arena.parentIdx[child] != nodeB) {
        child = arena.parentIdx[child];
      }
      return switch (_index(child) < offsetB) {
        true => -1,
        false => 1,
      };
    }
    if (_inclusiveAncestor(nodeA, nodeB)) {
      var child = nodeB;
      while (arena.parentIdx[child] != nodeA) {
        child = arena.parentIdx[child];
      }
      return switch (_index(child) < offsetA) {
        true => 1,
        false => -1,
      };
    }
    // Neither contains the other: compare along the paths from the root.
    final pathA = _path(nodeA);
    final pathB = _path(nodeB);
    var depth = 0;
    while (depth < pathA.length &&
        depth < pathB.length &&
        pathA[depth] == pathB[depth]) {
      depth++;
    }
    if (depth >= pathA.length || depth >= pathB.length) return 0;
    return pathA[depth].compareTo(pathB[depth]).sign;
  }

  List<int> _path(int node) {
    final out = <int>[];
    var cursor = node;
    while (arena.parentIdx[cursor] != DocumentArena.noNode) {
      out.insert(0, _index(cursor));
      cursor = arena.parentIdx[cursor];
    }
    return out;
  }

  Never _fail(String name, String message) =>
      throw JsThrow(exceptions.make(name, message));

  JsRange _self(Object? value) {
    if (value is JsRange) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  bool _collapsed(JsRange range) =>
      range.startNode == range.endNode && range.startOffset == range.endOffset;

  void _setStart(JsRange range, int node, int offset) {
    if (arena.tagAtom[node] == Atoms.doctype) {
      _fail('InvalidNodeTypeError', 'The node provided is a doctype.');
    }
    if (offset > _length(node)) {
      _fail(
        'IndexSizeError',
        'The offset $offset is larger than the node\'s length (${_length(node)}).',
      );
    }
    if (_root(node) != _root(range.endNode) ||
        _compare(node, offset, range.endNode, range.endOffset) > 0) {
      range
        ..endNode = node
        ..endOffset = offset;
    }
    range
      ..startNode = node
      ..startOffset = offset;
  }

  void _setEnd(JsRange range, int node, int offset) {
    if (arena.tagAtom[node] == Atoms.doctype) {
      _fail('InvalidNodeTypeError', 'The node provided is a doctype.');
    }
    if (offset > _length(node)) {
      _fail(
        'IndexSizeError',
        'The offset $offset is larger than the node\'s length (${_length(node)}).',
      );
    }
    if (_root(node) != _root(range.startNode) ||
        _compare(node, offset, range.startNode, range.startOffset) < 0) {
      range
        ..startNode = node
        ..startOffset = offset;
    }
    range
      ..endNode = node
      ..endOffset = offset;
  }

  int _commonAncestor(JsRange range) {
    var cursor = range.startNode;
    while (!_inclusiveAncestor(cursor, range.endNode)) {
      cursor = arena.parentIdx[cursor];
    }
    return cursor;
  }

  /// Whether a selection of [range] holds all of [node], as Chrome's
  /// `containsNode` tells it: from the first position in text the range
  /// starts at to the last it ends at, so an element whose text begins the
  /// selection is not whole; a text node it reaches into counts as whole.
  bool _selectsWhole(JsRange range, int node) {
    final parent = arena.parentIdx[node];
    if (parent == DocumentArena.noNode) return false;
    final index = _index(node);
    var (startNode, startOffset) = (range.startNode, range.startOffset);
    while (!_isCharacterData(startNode) && startOffset < _length(startNode)) {
      final child = _childAt(startNode, startOffset);
      if (child == DocumentArena.noNode || !_hasChildrenOrText(child)) break;
      (startNode, startOffset) = (child, 0);
    }
    var (endNode, endOffset) = (range.endNode, range.endOffset);
    while (!_isCharacterData(endNode) && endOffset > 0) {
      final child = _childAt(endNode, endOffset - 1);
      if (child == DocumentArena.noNode || !_hasChildrenOrText(child)) break;
      (endNode, endOffset) = (child, _length(child));
    }
    final whole =
        _compare(parent, index, startNode, startOffset) >= 0 &&
        _compare(parent, index + 1, endNode, endOffset) <= 0;
    if (whole) return true;
    final outside =
        _compare(parent, index, endNode, endOffset) > 0 ||
        _compare(parent, index + 1, startNode, startOffset) < 0;
    return !outside && arena.tagAtom[node] == Atoms.text;
  }

  bool _hasChildrenOrText(int node) =>
      _isCharacterData(node) ||
      arena.firstChildIdx[node] != DocumentArena.noNode;

  bool _contained(JsRange range, int node) =>
      _root(node) == _root(range.startNode) &&
      _compare(node, 0, range.startNode, range.startOffset) > 0 &&
      _compare(node, _length(node), range.endNode, range.endOffset) < 0;

  bool _partiallyContained(JsRange range, int node) =>
      _inclusiveAncestor(node, range.startNode) !=
      _inclusiveAncestor(node, range.endNode);

  Object? _call(int node, String method, List<Object?> args) {
    final target = ctx.wrap(node);
    final function = vm.getProp(target, method);
    if (function is! JsFunction) return undefined;
    return vm.callFunction(function, target, args);
  }

  int _newFragment() => ctx.unwrap(
    vm.callFunction(
      vm.getProp(ctx.wrap(0), 'createDocumentFragment') as JsFunction,
      ctx.wrap(0),
      const [],
    ),
  );

  int _shallowClone(int node) => ctx.unwrap(_call(node, 'cloneNode', [false]));
  int _deepClone(int node) => ctx.unwrap(_call(node, 'cloneNode', [true]));

  void _append(int parent, int child) =>
      _call(parent, 'appendChild', [ctx.wrap(child)]);

  void _replaceData(int node, int offset, int count, String replacement) {
    final text = _data(node);
    final end = (offset + count).clamp(0, text.length);
    ctx.pendingDataEdit = (node: node, offset: offset, count: end - offset);
    _setData(
      node,
      '${text.substring(0, offset)}$replacement${text.substring(end)}',
    );
  }

  // ───────────── contents ─────────────

  int _cloneContents(JsRange range) {
    final fragment = _newFragment();
    if (_collapsed(range)) return fragment;
    if (range.startNode == range.endNode && _isCharacterData(range.startNode)) {
      final clone = _shallowClone(range.startNode);
      _setData(
        clone,
        _data(range.startNode).substring(range.startOffset, range.endOffset),
      );
      _append(fragment, clone);
      return fragment;
    }
    final common = _commonAncestor(range);
    var firstPartial = DocumentArena.noNode;
    if (!_inclusiveAncestor(range.startNode, range.endNode)) {
      var child = arena.firstChildIdx[common];
      while (child != DocumentArena.noNode) {
        if (_partiallyContained(range, child)) {
          firstPartial = child;
          break;
        }
        child = arena.nextSiblingIdx[child];
      }
    }
    var lastPartial = DocumentArena.noNode;
    if (!_inclusiveAncestor(range.endNode, range.startNode)) {
      var child = arena.lastChildIdx[common];
      while (child != DocumentArena.noNode) {
        if (_partiallyContained(range, child)) {
          lastPartial = child;
          break;
        }
        child = arena.prevSiblingIdx[child];
      }
    }
    final contained = <int>[];
    var child = arena.firstChildIdx[common];
    while (child != DocumentArena.noNode) {
      if (_contained(range, child)) contained.add(child);
      child = arena.nextSiblingIdx[child];
    }
    if (firstPartial != DocumentArena.noNode) {
      final clone = _shallowClone(firstPartial);
      if (_isCharacterData(firstPartial)) {
        _setData(clone, _data(firstPartial).substring(range.startOffset));
        _append(fragment, clone);
      } else {
        _append(fragment, clone);
        final sub = JsRange(
          rangeProto,
          range.startNode,
          range.startOffset,
          firstPartial,
          _length(firstPartial),
        );
        _append(clone, _cloneContents(sub));
      }
    }
    for (final node in contained) {
      _append(fragment, _deepClone(node));
    }
    if (lastPartial != DocumentArena.noNode) {
      final clone = _shallowClone(lastPartial);
      if (_isCharacterData(lastPartial)) {
        _setData(clone, _data(lastPartial).substring(0, range.endOffset));
        _append(fragment, clone);
      } else {
        _append(fragment, clone);
        final sub = JsRange(
          rangeProto,
          lastPartial,
          0,
          range.endNode,
          range.endOffset,
        );
        _append(clone, _cloneContents(sub));
      }
    }
    return fragment;
  }

  int _extractContents(JsRange range) {
    final fragment = _newFragment();
    if (_collapsed(range)) return fragment;
    if (range.startNode == range.endNode && _isCharacterData(range.startNode)) {
      final clone = _shallowClone(range.startNode);
      _setData(
        clone,
        _data(range.startNode).substring(range.startOffset, range.endOffset),
      );
      _append(fragment, clone);
      _replaceData(
        range.startNode,
        range.startOffset,
        range.endOffset - range.startOffset,
        '',
      );
      return fragment;
    }
    final common = _commonAncestor(range);
    var firstPartial = DocumentArena.noNode;
    if (!_inclusiveAncestor(range.startNode, range.endNode)) {
      var child = arena.firstChildIdx[common];
      while (child != DocumentArena.noNode) {
        if (_partiallyContained(range, child)) {
          firstPartial = child;
          break;
        }
        child = arena.nextSiblingIdx[child];
      }
    }
    var lastPartial = DocumentArena.noNode;
    if (!_inclusiveAncestor(range.endNode, range.startNode)) {
      var child = arena.lastChildIdx[common];
      while (child != DocumentArena.noNode) {
        if (_partiallyContained(range, child)) {
          lastPartial = child;
          break;
        }
        child = arena.prevSiblingIdx[child];
      }
    }
    final contained = <int>[];
    var child = arena.firstChildIdx[common];
    while (child != DocumentArena.noNode) {
      if (_contained(range, child)) contained.add(child);
      child = arena.nextSiblingIdx[child];
    }
    int newNode;
    int newOffset;
    if (_inclusiveAncestor(range.startNode, range.endNode)) {
      newNode = range.startNode;
      newOffset = range.startOffset;
    } else {
      var reference = range.startNode;
      while (!_inclusiveAncestor(arena.parentIdx[reference], range.endNode)) {
        reference = arena.parentIdx[reference];
      }
      newNode = arena.parentIdx[reference];
      newOffset = _index(reference) + 1;
    }
    final startNode = range.startNode;
    final startOffset = range.startOffset;
    final endNode = range.endNode;
    final endOffset = range.endOffset;
    if (firstPartial != DocumentArena.noNode) {
      final clone = _shallowClone(firstPartial);
      if (_isCharacterData(firstPartial)) {
        _setData(clone, _data(firstPartial).substring(startOffset));
        _append(fragment, clone);
        _replaceData(
          startNode,
          startOffset,
          _length(startNode) - startOffset,
          '',
        );
      } else {
        _append(fragment, clone);
        final sub = JsRange(
          rangeProto,
          startNode,
          startOffset,
          firstPartial,
          _length(firstPartial),
        );
        _append(clone, _extractContents(sub));
      }
    }
    for (final node in contained) {
      _append(fragment, node);
    }
    if (lastPartial != DocumentArena.noNode) {
      final clone = _shallowClone(lastPartial);
      if (_isCharacterData(lastPartial)) {
        _setData(clone, _data(lastPartial).substring(0, endOffset));
        _append(fragment, clone);
        _replaceData(endNode, 0, endOffset, '');
      } else {
        _append(fragment, clone);
        final sub = JsRange(rangeProto, lastPartial, 0, endNode, endOffset);
        _append(clone, _extractContents(sub));
      }
    }
    range
      ..startNode = newNode
      ..startOffset = newOffset
      ..endNode = newNode
      ..endOffset = newOffset;
    return fragment;
  }

  void _deleteContents(JsRange range) {
    if (_collapsed(range)) return;
    if (range.startNode == range.endNode && _isCharacterData(range.startNode)) {
      _replaceData(
        range.startNode,
        range.startOffset,
        range.endOffset - range.startOffset,
        '',
      );
      return;
    }
    final startNode = range.startNode;
    final startOffset = range.startOffset;
    final endNode = range.endNode;
    final endOffset = range.endOffset;
    final toRemove = <int>[];
    final common = _commonAncestor(range);
    void walk(int parent) {
      var child = arena.firstChildIdx[parent];
      while (child != DocumentArena.noNode) {
        if (_contained(range, child)) {
          toRemove.add(child);
        } else {
          walk(child);
        }
        child = arena.nextSiblingIdx[child];
      }
    }

    walk(common);
    int newNode;
    int newOffset;
    if (_inclusiveAncestor(startNode, endNode)) {
      newNode = startNode;
      newOffset = startOffset;
    } else {
      var reference = startNode;
      while (!_inclusiveAncestor(arena.parentIdx[reference], endNode)) {
        reference = arena.parentIdx[reference];
      }
      newNode = arena.parentIdx[reference];
      newOffset = _index(reference) + 1;
    }
    if (_isCharacterData(startNode)) {
      _replaceData(
        startNode,
        startOffset,
        _length(startNode) - startOffset,
        '',
      );
    }
    for (final node in toRemove) {
      _call(node, 'remove', const []);
    }
    if (_isCharacterData(endNode)) {
      _replaceData(endNode, 0, endOffset, '');
    }
    range
      ..startNode = newNode
      ..startOffset = newOffset
      ..endNode = newNode
      ..endOffset = newOffset;
  }

  void _insertNode(JsRange range, int node) {
    var reference = DocumentArena.noNode;
    int parent;
    if (_isCharacterData(range.startNode)) {
      parent = arena.parentIdx[range.startNode];
      if (parent == DocumentArena.noNode) {
        _fail(
          'HierarchyRequestError',
          'The range start is in a detached text node.',
        );
      }
      reference = ctx.unwrap(
        _call(range.startNode, 'splitText', [range.startOffset]),
      );
    } else {
      parent = range.startNode;
      reference = _childAt(parent, range.startOffset);
    }
    if (reference == node) reference = arena.nextSiblingIdx[reference];
    final isFragment = arena.atoms.resolve(arena.tagAtom[node]) == '#fragment';
    final inserted = switch (isFragment) {
      true => _length(node),
      false => 1,
    };
    _call(parent, 'insertBefore', [
      ctx.wrap(node),
      switch (reference) {
        DocumentArena.noNode => null,
        final value => ctx.wrap(value),
      },
    ]);
    var newOffset = switch (reference) {
      DocumentArena.noNode => _length(parent),
      final value => _index(value),
    };
    if (reference == DocumentArena.noNode) {
      newOffset = _length(parent);
    } else {
      newOffset = _index(reference);
    }
    if (_collapsed(range)) {
      range
        ..endNode = parent
        ..endOffset = newOffset + inserted;
    }
  }

  String _text(JsRange range) {
    if (_collapsed(range)) return '';
    final buffer = StringBuffer();
    void walk(int node) {
      if (arena.tagAtom[node] == Atoms.text) {
        final text = _data(node);
        var from = 0;
        var to = text.length;
        if (node == range.startNode) from = range.startOffset;
        if (node == range.endNode) to = range.endOffset;
        final inside =
            node == range.startNode ||
            node == range.endNode ||
            (_compare(node, 0, range.startNode, range.startOffset) > 0 &&
                _compare(node, text.length, range.endNode, range.endOffset) <
                    0);
        if (inside && to > from) buffer.write(text.substring(from, to));
        return;
      }
      var child = arena.firstChildIdx[node];
      while (child != DocumentArena.noNode) {
        walk(child);
        child = arena.nextSiblingIdx[child];
      }
    }

    walk(_commonAncestor(range));
    return buffer.toString();
  }

  // ───────────── installation ─────────────

  JsRange newRange() => _live(JsRange(rangeProto, 0, 0, 0, 0));

  // ───────────── live ranges ─────────────

  /// The ranges script can reach, which follow the edits of the tree as a
  /// browser's live ranges do; a range nothing holds any more drops out.
  final List<WeakReference<JsRange>> _liveRanges = [];
  var _compactAt = 64;

  JsRange _live(JsRange range) {
    if (_liveRanges.isEmpty) {
      arena.onBeforeRemove = _beforeRemove;
      ctx.onReplaceData = _replacedData;
    }
    _liveRanges.add(WeakReference(range));
    if (_liveRanges.length >= _compactAt) {
      _liveRanges.removeWhere((entry) => entry.target == null);
      _compactAt = _liveRanges.length * 2 + 64;
    }
    return range;
  }

  Iterable<JsRange> get _ranges sync* {
    for (final entry in _liveRanges) {
      if (entry.target case final range?) yield range;
    }
  }

  /// The removing steps: a boundary inside [node] moves to where it stood
  /// in [parent], and one after it in [parent] moves back by one.
  void _beforeRemove(int parent, int node, int index) {
    for (final range in _ranges) {
      if (_inclusiveAncestor(node, range.startNode)) {
        range
          ..startNode = parent
          ..startOffset = index;
      }
      if (_inclusiveAncestor(node, range.endNode)) {
        range
          ..endNode = parent
          ..endOffset = index;
      }
      if (range.startNode == parent && range.startOffset > index) {
        range.startOffset--;
      }
      if (range.endNode == parent && range.endOffset > index) {
        range.endOffset--;
      }
    }
  }

  /// The inserting steps for [child], just added to [parent]: a boundary
  /// in [parent] after where it went moves on by one.
  void childInserted(int parent, int child) {
    if (_liveRanges.isEmpty) return;
    final touched = _ranges.where(
      (range) => range.startNode == parent || range.endNode == parent,
    );
    if (touched.isEmpty) return;
    var index = 0;
    for (
      var cursor = arena.prevSiblingIdx[child];
      cursor != DocumentArena.noNode;
      cursor = arena.prevSiblingIdx[cursor]
    ) {
      index++;
    }
    for (final range in touched) {
      if (range.startNode == parent && range.startOffset > index) {
        range.startOffset++;
      }
      if (range.endNode == parent && range.endOffset > index) {
        range.endOffset++;
      }
    }
  }

  /// The replace data steps: a boundary inside the [count] code units
  /// from [offset] of [node] moves to [offset], one after them by what
  /// the [inserted] units add.
  void _replacedData(int node, int offset, int count, int inserted) {
    for (final range in _ranges) {
      if (range.startNode == node) {
        range.startOffset = _movedOffset(
          range.startOffset,
          offset,
          count,
          inserted,
        );
      }
      if (range.endNode == node) {
        range.endOffset = _movedOffset(
          range.endOffset,
          offset,
          count,
          inserted,
        );
      }
    }
  }

  static int _movedOffset(int at, int offset, int count, int inserted) {
    if (at > offset + count) return at + inserted - count;
    if (at > offset) return offset;
    return at;
  }

  void install() {
    rangeProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    selectionProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    selection = JsSelection(selectionProto);
    final constructor = vm.defineConstructor(
      'Range',
      rangeProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'Range': Please use the 'new' operator.",
      ),
      (_, target) =>
          _live(JsRange(vm.prototypeFor(target, rangeProto), 0, 0, 0, 0)),
    );
    const constants = {
      'START_TO_START': 0,
      'START_TO_END': 1,
      'END_TO_END': 2,
      'END_TO_START': 3,
    };
    constants.forEach((name, value) {
      constructor.put(name, value);
      rangeProto.put(name, value);
    });
    vm.method(ctx.documentProto, 'createRange', (_, _) => newRange());
    _installRange();
    _staticRange();
    _installSelection();
    vm.method(ctx.documentProto, 'getSelection', (_, _) => selection);
    vm.method(vm.globalObject, 'getSelection', (_, _) => selection);
  }

  void _installRange() {
    vm.fillOnFirstUse([rangeProto], () {
      vm.accessor(
        rangeProto,
        'startContainer',
        (thisValue, _) => ctx.wrap(_self(thisValue).startNode),
      );
      vm.accessor(
        rangeProto,
        'startOffset',
        (thisValue, _) => _self(thisValue).startOffset,
      );
      vm.accessor(
        rangeProto,
        'endContainer',
        (thisValue, _) => ctx.wrap(_self(thisValue).endNode),
      );
      vm.accessor(
        rangeProto,
        'endOffset',
        (thisValue, _) => _self(thisValue).endOffset,
      );
      vm.accessor(
        rangeProto,
        'collapsed',
        (thisValue, _) => _collapsed(_self(thisValue)),
      );
      vm.accessor(
        rangeProto,
        'commonAncestorContainer',
        (thisValue, _) => ctx.wrap(_commonAncestor(_self(thisValue))),
      );

      vm.method2(rangeProto, 'setStart', (thisValue, first, second) {
        _setStart(
          _self(thisValue),
          ctx.requireNode(first),
          vm.toNumber(second).toInt(),
        );
        return undefined;
      }, arity: 2);
      vm.method2(rangeProto, 'setEnd', (thisValue, first, second) {
        _setEnd(
          _self(thisValue),
          ctx.requireNode(first),
          vm.toNumber(second).toInt(),
        );
        return undefined;
      }, arity: 2);
      int parentOf(int node) {
        final parent = arena.parentIdx[node];
        if (parent == DocumentArena.noNode) {
          _fail('InvalidNodeTypeError', 'The node has no parent.');
        }
        return parent;
      }

      vm.method1(rangeProto, 'setStartBefore', (thisValue, first) {
        final node = ctx.requireNode(first);
        _setStart(_self(thisValue), parentOf(node), _index(node));
        return undefined;
      }, arity: 1);
      vm.method1(rangeProto, 'setStartAfter', (thisValue, first) {
        final node = ctx.requireNode(first);
        _setStart(_self(thisValue), parentOf(node), _index(node) + 1);
        return undefined;
      }, arity: 1);
      vm.method1(rangeProto, 'setEndBefore', (thisValue, first) {
        final node = ctx.requireNode(first);
        _setEnd(_self(thisValue), parentOf(node), _index(node));
        return undefined;
      }, arity: 1);
      vm.method1(rangeProto, 'setEndAfter', (thisValue, first) {
        final node = ctx.requireNode(first);
        _setEnd(_self(thisValue), parentOf(node), _index(node) + 1);
        return undefined;
      }, arity: 1);
      vm.method1(rangeProto, 'collapse', (thisValue, first) {
        final range = _self(thisValue);
        if (vm.toBoolean(first)) {
          range
            ..endNode = range.startNode
            ..endOffset = range.startOffset;
        } else {
          range
            ..startNode = range.endNode
            ..startOffset = range.endOffset;
        }
        return undefined;
      });
      vm.method1(rangeProto, 'selectNode', (thisValue, first) {
        final range = _self(thisValue);
        final node = ctx.requireNode(first);
        final parent = parentOf(node);
        final index = _index(node);
        range
          ..startNode = parent
          ..startOffset = index
          ..endNode = parent
          ..endOffset = index + 1;
        return undefined;
      }, arity: 1);
      vm.method1(rangeProto, 'selectNodeContents', (thisValue, first) {
        final range = _self(thisValue);
        final node = ctx.requireNode(first);
        if (arena.tagAtom[node] == Atoms.doctype) {
          _fail('InvalidNodeTypeError', 'The node provided is a doctype.');
        }
        range
          ..startNode = node
          ..startOffset = 0
          ..endNode = node
          ..endOffset = _length(node);
        return undefined;
      }, arity: 1);
      vm.method(rangeProto, 'cloneRange', (thisValue, _) {
        final range = _self(thisValue);
        return _live(
          JsRange(
            rangeProto,
            range.startNode,
            range.startOffset,
            range.endNode,
            range.endOffset,
          ),
        );
      });
      vm.method(rangeProto, 'detach', (_, _) => undefined);
      vm.method(
        rangeProto,
        'toString',
        (thisValue, _) => _text(_self(thisValue)),
      );
      vm.method2(rangeProto, 'compareBoundaryPoints', (
        thisValue,
        first,
        second,
      ) {
        final range = _self(thisValue);
        final how = vm.toNumber(first).toInt();
        final other = second;
        if (other is! JsRange) {
          vm.throwError(
            'TypeError',
            "Failed to execute 'compareBoundaryPoints' on 'Range': parameter 2 is not of type 'Range'.",
          );
        }
        return switch (how) {
          0 => _compare(
            range.startNode,
            range.startOffset,
            other.startNode,
            other.startOffset,
          ),
          1 => _compare(
            range.endNode,
            range.endOffset,
            other.startNode,
            other.startOffset,
          ),
          2 => _compare(
            range.endNode,
            range.endOffset,
            other.endNode,
            other.endOffset,
          ),
          3 => _compare(
            range.startNode,
            range.startOffset,
            other.endNode,
            other.endOffset,
          ),
          _ => _fail(
            'NotSupportedError',
            'The comparison method provided must be one of START_TO_START, START_TO_END, END_TO_END, or END_TO_START.',
          ),
        };
      }, arity: 2);
      vm.method2(rangeProto, 'comparePoint', (thisValue, first, second) {
        final range = _self(thisValue);
        final node = ctx.requireNode(first);
        final offset = vm.toNumber(second).toInt();
        if (_root(node) != _root(range.startNode)) {
          _fail(
            'WrongDocumentError',
            'The node provided is in a different tree.',
          );
        }
        if (offset > _length(node)) {
          _fail(
            'IndexSizeError',
            'The offset $offset is larger than the node\'s length.',
          );
        }
        if (_compare(node, offset, range.startNode, range.startOffset) < 0) {
          return -1;
        }
        if (_compare(node, offset, range.endNode, range.endOffset) > 0) {
          return 1;
        }
        return 0;
      }, arity: 2);
      vm.method2(rangeProto, 'isPointInRange', (thisValue, first, second) {
        final range = _self(thisValue);
        final node = ctx.requireNode(first);
        final offset = vm.toNumber(second).toInt();
        if (_root(node) != _root(range.startNode)) return false;
        if (offset > _length(node)) {
          _fail(
            'IndexSizeError',
            'The offset $offset is larger than the node\'s length.',
          );
        }
        return _compare(node, offset, range.startNode, range.startOffset) >=
                0 &&
            _compare(node, offset, range.endNode, range.endOffset) <= 0;
      }, arity: 2);
      vm.method1(rangeProto, 'intersectsNode', (thisValue, first) {
        final range = _self(thisValue);
        final node = ctx.requireNode(first);
        if (_root(node) != _root(range.startNode)) return false;
        final parent = arena.parentIdx[node];
        if (parent == DocumentArena.noNode) return true;
        final offset = _index(node);
        return _compare(parent, offset, range.endNode, range.endOffset) < 0 &&
            _compare(parent, offset + 1, range.startNode, range.startOffset) >
                0;
      }, arity: 1);
      vm.method(
        rangeProto,
        'cloneContents',
        (thisValue, _) => ctx.wrap(_cloneContents(_self(thisValue))),
      );
      vm.method(
        rangeProto,
        'extractContents',
        (thisValue, _) => ctx.wrap(_extractContents(_self(thisValue))),
      );
      vm.method(rangeProto, 'deleteContents', (thisValue, _) {
        _deleteContents(_self(thisValue));
        return undefined;
      });
      vm.method1(rangeProto, 'insertNode', (thisValue, first) {
        _insertNode(_self(thisValue), ctx.requireNode(first));
        return undefined;
      }, arity: 1);
      vm.method1(rangeProto, 'surroundContents', (thisValue, first) {
        final range = _self(thisValue);
        final parent = ctx.requireNode(first);
        final fragment = _extractContents(range);
        while (arena.firstChildIdx[parent] != DocumentArena.noNode) {
          _call(arena.firstChildIdx[parent], 'remove', const []);
        }
        _insertNode(range, parent);
        _append(parent, fragment);
        final owner = arena.parentIdx[parent];
        range
          ..startNode = owner
          ..startOffset = _index(parent)
          ..endNode = owner
          ..endOffset = _index(parent) + 1;
        return undefined;
      }, arity: 1);
      vm.method1(rangeProto, 'createContextualFragment', (thisValue, first) {
        final holder = arena.createElement(Atoms.div);
        ctx.parser.parseFragment(
          StringSourceText(vm.toStringValue(first)),
          holder,
        );
        ctx.adoptTemplates(holder);
        final fragment = _newFragment();
        var child = arena.firstChildIdx[holder];
        while (child != DocumentArena.noNode) {
          final next = arena.nextSiblingIdx[child];
          arena.detach(child);
          arena.appendChild(fragment, child);
          child = next;
        }
        return ctx.wrap(fragment);
      }, arity: 1);
      vm.method(rangeProto, 'getBoundingClientRect', (thisValue, _) {
        ctx.environment.ensureLayout();
        final rects = _rangeRects(_self(thisValue));
        return ctx.viewportRect(DomContext.boundsOf(rects));
      });
      vm.method(rangeProto, 'getClientRects', (thisValue, _) {
        ctx.environment.ensureLayout();
        return ctx.rectList(_rangeRects(_self(thisValue)));
      });
      rangeProto.put('@@toStringTag', 'Range');
    });
  }

  /// `new StaticRange({startContainer, startOffset, endContainer,
  /// endOffset})`: fixed boundary points that do not follow the tree.
  void _staticRange() {
    final proto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'StaticRange',
      proto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'StaticRange': Please use the 'new' operator.",
      ),
      (args, target) {
        final init = argAt(args, 0);
        if (init is! JsObject) {
          vm.throwError(
            'TypeError',
            "Failed to construct 'StaticRange': 1 argument required, but "
                'only 0 present.',
          );
        }
        int node(String key) => ctx.requireNode(vm.getProp(init, key), key);
        final range = JsObject(vm.prototypeFor(target, proto));
        final start = node('startContainer');
        final end = node('endContainer');
        final startOffset = vm.toInteger(vm.getProp(init, 'startOffset'));
        final endOffset = vm.toInteger(vm.getProp(init, 'endOffset'));
        for (final (key, value) in [
          ('startContainer', ctx.wrap(start)),
          ('startOffset', startOffset),
          ('endContainer', ctx.wrap(end)),
          ('endOffset', endOffset),
          ('collapsed', start == end && startOffset == endOffset),
        ]) {
          range.put(key, value);
        }
        return range;
      },
      arity: 1,
    );
  }

  // ───────────── Selection ─────────────

  void _tellHost() {
    final listener = onScriptChange;
    if (listener == null) return;
    final range = selection.range;
    if (range == null) {
      listener(null, null);
      return;
    }
    final start = (node: range.startNode, offset: range.startOffset);
    final end = (node: range.endNode, offset: range.endOffset);
    switch (selection.backward) {
      case true:
        listener(end, start);
      case false:
        listener(start, end);
    }
  }

  /// Called after script changed the selection, with its anchor and focus;
  /// set, it is told the selection script made before it was there.
  void Function(BoundaryPoint? anchor, BoundaryPoint? focus)?
  get onScriptChange => _onScriptChange;
  set onScriptChange(
    void Function(BoundaryPoint? anchor, BoundaryPoint? focus)? listener,
  ) {
    _onScriptChange = listener;
    if (selection.range != null) _tellHost();
  }

  void Function(BoundaryPoint? anchor, BoundaryPoint? focus)? _onScriptChange;

  var _fromUser = false;

  /// Mirrors a selection the user made with the pointer or keyboard.
  void selectFromUser(
    int anchorNode,
    int anchorOffset,
    int focusNode,
    int focusOffset,
  ) {
    final backward =
        _compare(anchorNode, anchorOffset, focusNode, focusOffset) > 0;
    final (startNode, startOffset, endNode, endOffset) = switch (backward) {
      true => (focusNode, focusOffset, anchorNode, anchorOffset),
      false => (anchorNode, anchorOffset, focusNode, focusOffset),
    };
    selection
      ..range = JsRange(rangeProto, startNode, startOffset, endNode, endOffset)
      ..backward = backward;
    _fromUser = true;
    _changed();
    _fromUser = false;
  }

  /// Empties the selection after the user's went away.
  void clearFromUser() {
    if (selection.range == null) return;
    selection
      ..range = null
      ..backward = false;
    _fromUser = true;
    _changed();
    _fromUser = false;
  }

  JsSelection _selfSelection(Object? value) {
    if (value is JsSelection) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  void _changed() {
    if (!_fromUser) _tellHost();
    ctx.schedule?.call(() {
      final document = ctx.document;
      final event = vm.globalObject.lookup('Event');
      if (event is! JsObject) return;
      final created = vm.construct(event, ['selectionchange']);
      final dispatch = vm.getProp(document, 'dispatchEvent');
      if (dispatch is JsFunction) {
        vm.call1(dispatch, document, created);
      }
    }, 0);
  }

  void _installSelection() {
    vm.defineConstructor(
      'Selection',
      selectionProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    vm.fillOnFirstUse([selectionProto], () {
      Object? node(JsSelection selection, {required bool anchor}) {
        final range = selection.range;
        if (range == null) return null;
        final useStart = anchor != selection.backward;
        return ctx.wrap(switch (useStart) {
          true => range.startNode,
          false => range.endNode,
        });
      }

      int offset(JsSelection selection, {required bool anchor}) {
        final range = selection.range;
        if (range == null) return 0;
        final useStart = anchor != selection.backward;
        return switch (useStart) {
          true => range.startOffset,
          false => range.endOffset,
        };
      }

      vm.accessor(
        selectionProto,
        'rangeCount',
        (thisValue, _) => switch (_selfSelection(thisValue).range) {
          null => 0,
          _ => 1,
        },
      );
      vm.accessor(
        selectionProto,
        'anchorNode',
        (thisValue, _) => node(_selfSelection(thisValue), anchor: true),
      );
      vm.accessor(
        selectionProto,
        'anchorOffset',
        (thisValue, _) => offset(_selfSelection(thisValue), anchor: true),
      );
      vm.accessor(
        selectionProto,
        'focusNode',
        (thisValue, _) => node(_selfSelection(thisValue), anchor: false),
      );
      vm.accessor(
        selectionProto,
        'focusOffset',
        (thisValue, _) => offset(_selfSelection(thisValue), anchor: false),
      );
      vm.accessor(
        selectionProto,
        'baseNode',
        (thisValue, _) => node(_selfSelection(thisValue), anchor: true),
      );
      vm.accessor(
        selectionProto,
        'baseOffset',
        (thisValue, _) => offset(_selfSelection(thisValue), anchor: true),
      );
      vm.accessor(
        selectionProto,
        'extentNode',
        (thisValue, _) => node(_selfSelection(thisValue), anchor: false),
      );
      vm.accessor(
        selectionProto,
        'extentOffset',
        (thisValue, _) => offset(_selfSelection(thisValue), anchor: false),
      );
      vm.accessor(selectionProto, 'isCollapsed', (thisValue, _) {
        final range = _selfSelection(thisValue).range;
        return range == null || _collapsed(range);
      });
      vm.accessor(selectionProto, 'type', (thisValue, _) {
        final range = _selfSelection(thisValue).range;
        if (range == null) return 'None';
        return switch (_collapsed(range)) {
          true => 'Caret',
          false => 'Range',
        };
      });
      vm.accessor(selectionProto, 'direction', (thisValue, _) {
        final selection = _selfSelection(thisValue);
        final range = selection.range;
        if (range == null || _collapsed(range)) return 'none';
        return switch (selection.backward) {
          true => 'backward',
          false => 'forward',
        };
      });
      vm.method1(selectionProto, 'getRangeAt', (thisValue, first) {
        final range = _selfSelection(thisValue).range;
        final index = vm.toNumber(first).toInt();
        if (range == null || index != 0) {
          _fail(
            'IndexSizeError',
            'Failed to execute \'getRangeAt\' on \'Selection\': $index is not a valid index.',
          );
        }
        return range;
      }, arity: 1);
      vm.method1(selectionProto, 'addRange', (thisValue, first) {
        final selection = _selfSelection(thisValue);
        final range = first;
        if (range is! JsRange) return undefined;
        if (selection.range == null) {
          selection
            ..range = range
            ..backward = false;
          _changed();
        }
        return undefined;
      }, arity: 1);
      vm.method1(selectionProto, 'removeRange', (thisValue, first) {
        final selection = _selfSelection(thisValue);
        if (identical(selection.range, first)) {
          selection.range = null;
          _changed();
        }
        return undefined;
      }, arity: 1);
      for (final name in const ['removeAllRanges', 'empty']) {
        vm.method(selectionProto, name, (thisValue, _) {
          final selection = _selfSelection(thisValue);
          if (selection.range != null) {
            selection.range = null;
            _changed();
          }
          return undefined;
        });
      }
      vm.method2(selectionProto, 'collapse', (thisValue, first, second) {
        final selection = _selfSelection(thisValue);
        final target = first;
        if (target == null) {
          selection.range = null;
          return undefined;
        }
        final nodeId = ctx.requireNode(target);
        final offset = switch (second) {
          final value when identical(value, undefined) => 0,
          final value => vm.toNumber(value).toInt(),
        };
        final range = JsRange(rangeProto, nodeId, 0, nodeId, 0);
        _setStart(range, nodeId, offset);
        _setEnd(range, nodeId, offset);
        selection
          ..range = range
          ..backward = false;
        _changed();
        return undefined;
      }, arity: 2);
      vm.method(selectionProto, 'setPosition', (thisValue, args) {
        final collapse = vm.getProp(thisValue, 'collapse');
        if (collapse is JsFunction) vm.callFunction(collapse, thisValue, args);
        return undefined;
      }, arity: 2);
      vm.method(selectionProto, 'collapseToStart', (thisValue, _) {
        final range = _selfSelection(thisValue).range;
        if (range == null) return undefined;
        range
          ..endNode = range.startNode
          ..endOffset = range.startOffset;
        _changed();
        return undefined;
      });
      vm.method(selectionProto, 'collapseToEnd', (thisValue, _) {
        final range = _selfSelection(thisValue).range;
        if (range == null) return undefined;
        range
          ..startNode = range.endNode
          ..startOffset = range.endOffset;
        _changed();
        return undefined;
      });
      vm.method2(selectionProto, 'extend', (thisValue, first, second) {
        final selection = _selfSelection(thisValue);
        final range = selection.range;
        if (range == null) {
          _fail(
            'InvalidStateError',
            "Failed to execute 'extend' on 'Selection': This Selection object doesn't have any Ranges.",
          );
        }
        final nodeId = ctx.requireNode(first);
        final offset = switch (second) {
          final value when identical(value, undefined) => 0,
          final value => vm.toNumber(value).toInt(),
        };
        final anchorNode = switch (selection.backward) {
          true => range.endNode,
          false => range.startNode,
        };
        final anchorOffset = switch (selection.backward) {
          true => range.endOffset,
          false => range.startOffset,
        };
        final fresh = JsRange(
          rangeProto,
          anchorNode,
          anchorOffset,
          anchorNode,
          anchorOffset,
        );
        if (_compare(nodeId, offset, anchorNode, anchorOffset) < 0) {
          _setStart(fresh, nodeId, offset);
          selection.backward = true;
        } else {
          _setEnd(fresh, nodeId, offset);
          selection.backward = false;
        }
        selection.range = fresh;
        _changed();
        return undefined;
      }, arity: 2);
      vm.method(selectionProto, 'setBaseAndExtent', (thisValue, args) {
        final selection = _selfSelection(thisValue);
        final anchor = ctx.requireNode(argAt(args, 0));
        final anchorOffset = vm.toNumber(argAt(args, 1)).toInt();
        final focus = ctx.requireNode(argAt(args, 2));
        final focusOffset = vm.toNumber(argAt(args, 3)).toInt();
        final range = JsRange(rangeProto, anchor, 0, anchor, 0);
        final backward = _compare(anchor, anchorOffset, focus, focusOffset) > 0;
        if (backward) {
          _setStart(range, focus, focusOffset);
          _setEnd(range, anchor, anchorOffset);
        } else {
          _setStart(range, anchor, anchorOffset);
          _setEnd(range, focus, focusOffset);
        }
        selection
          ..range = range
          ..backward = backward;
        _changed();
        return undefined;
      }, arity: 4);
      vm.method1(selectionProto, 'selectAllChildren', (thisValue, first) {
        final selection = _selfSelection(thisValue);
        final nodeId = ctx.requireNode(first);
        selection
          ..range = JsRange(rangeProto, nodeId, 0, nodeId, _length(nodeId))
          ..backward = false;
        _changed();
        return undefined;
      }, arity: 1);
      vm.method2(selectionProto, 'containsNode', (thisValue, first, second) {
        final range = _selfSelection(thisValue).range;
        if (range == null) return false;
        final nodeId = ctx.requireNode(first);
        final partial = vm.toBoolean(second);
        if (_root(nodeId) != _root(range.startNode)) return false;
        if (partial) {
          final parent = arena.parentIdx[nodeId];
          if (parent == DocumentArena.noNode) return true;
          final index = _index(nodeId);
          return _compare(parent, index, range.endNode, range.endOffset) < 0 &&
              _compare(parent, index + 1, range.startNode, range.startOffset) >
                  0;
        }
        return _selectsWhole(range, nodeId);
      }, arity: 1);
      vm.method(selectionProto, 'deleteFromDocument', (thisValue, _) {
        final range = _selfSelection(thisValue).range;
        if (range != null) _deleteContents(range);
        return undefined;
      });
      // A selection reads as its text is rendered, as innerText does; a
      // range reads its text data alone.
      vm.method(selectionProto, 'toString', (thisValue, _) {
        final range = _selfSelection(thisValue).range;
        if (range == null) return '';
        return _renderedText.of(
          _commonAncestor(range),
          startNode: range.startNode,
          startOffset: range.startOffset,
          endNode: range.endNode,
          endOffset: range.endOffset,
        );
      });
      vm.method(selectionProto, 'modify', (_, _) => undefined);
      selectionProto.put('@@toStringTag', 'Selection');
    });
  }
}
