import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/collections.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/element_classes.dart';
import 'package:fluffy_js/src/dom/rendered_text.dart';
import 'package:fluffy_js/src/dom/scroll_behavior.dart';
import 'package:fluffy_js/src/dom/serializer.dart';
import 'package:fluffy_js/src/dom/svg_names.dart';
import 'package:fluffy_js/src/dom/xml_parser.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// Installs `Node`, `Element`, `Text` and `Document` on the interpreter.
final class NodeApi {
  NodeApi(this.ctx);

  final DomContext ctx;

  Interpreter get vm => ctx.vm;
  DocumentArena get arena => ctx.arena;

  late final int _fragmentAtom = arena.atoms.intern('#fragment');

  /// The live lists `childNodes` and `children` hand out, one per node, so a
  /// loop that reads them again each step does not rebuild them.
  final Map<int, JsNodeCollection> _childNodeLists = {};
  final Map<int, JsNodeCollection> _childElementLists = {};

  void install() {
    ctx
      ..insertChild = _insertBefore
      ..removeNode = (node) {
        _unlinkChild(node);
        _noteMutation(node);
      }
      ..setText = _setText;
    CollectionApi(ctx).install();
    ctx.nodeProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    ctx.elementProto = JsObject(ctx.nodeProto)..hidesFromEnumeration = true;
    ctx.characterDataProto = JsObject(ctx.nodeProto)
      ..hidesFromEnumeration = true;
    ctx.textProto = JsObject(ctx.characterDataProto)
      ..hidesFromEnumeration = true;
    ctx.commentProto = JsObject(ctx.characterDataProto)
      ..hidesFromEnumeration = true;
    ctx.documentProto = JsObject(ctx.nodeProto)..hidesFromEnumeration = true;
    ctx.htmlDocumentProto = JsObject(ctx.documentProto)
      ..hidesFromEnumeration = true;
    _constructors();
    _nodeMembers(ctx.nodeProto);
    _elementMembers(ctx.elementProto);
    _reflectedProperties(ctx.elementProto);
    _layoutProperties(ctx.elementProto);
    ElementClasses(ctx).install();
    _textMembers(ctx.characterDataProto);
    _documentMembers(ctx.documentProto);
  }

  void _constructors() {
    NativeFunction illegal(String name, JsObject proto) {
      final function = vm.makeNative(
        name,
        (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
        construct: (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      );
      function.put('prototype', proto);
      proto.put('constructor', function);
      vm.globalObject.put(name, function);
      return function;
    }

    illegal('Node', ctx.nodeProto);
    illegal('CharacterData', ctx.characterDataProto);
    illegal('Comment', ctx.commentProto);
    illegal('Text', ctx.textProto);
    illegal('Document', ctx.documentProto);
    illegal('HTMLDocument', ctx.htmlDocumentProto);
  }

  // ───────────── helpers ─────────────

  int _self(Object? thisValue) {
    final node = ctx.unwrap(thisValue);
    if (node == DocumentArena.noNode) {
      vm.throwError('TypeError', 'Illegal invocation');
    }
    return node;
  }

  int _atom(String name) => arena.atoms.internLower(name);

  /// An attribute name as script gave it for [node]: lower case for an HTML
  /// element, as written for one of an XML document.
  /// The stored name script names; an SVG attribute named in lower case
  /// that SVG spells in mixed case (`viewbox`) is created as it is stored.
  String _attributeName(int node, Object? name) {
    final written = vm.toStringValue(name);
    return ctx.attributeKey(node, written) ?? written;
  }

  /// The atom of the attribute script names, or -1 when it names none.
  int _attributeAtom(int node, Object? name) =>
      switch (ctx.attributeKey(node, vm.toStringValue(name))) {
        final String key => arena.atoms.lookup(key),
        null => -1,
      };

  /// What `createElement` accepts as a name.
  static final _validName = RegExp(r'^[a-zA-Z:_][^\s/>\x00]*$');

  String _string(List<Object?> args, int index) =>
      vm.toStringValue(argAt(args, index));

  void _changed() => ctx.changed();

  bool _isStyleElement(int node) {
    if (!arena.isElement(node)) return false;
    final tag = arena.tagAtom[node];
    if (tag == Atoms.style) return true;
    if (tag != Atoms.link) return false;
    return (arena.attribute(node, Atoms.relAttr) ?? '').toLowerCase().contains(
      'stylesheet',
    );
  }

  bool _affectsStyleSheets(int node) {
    if (_isStyleElement(node)) return true;
    for (final inner in ctx.elementsUnder(node)) {
      if (_isStyleElement(inner)) return true;
    }
    return false;
  }

  void _noteMutation(int node) {
    if (_affectsStyleSheets(node)) ctx.onStyleSheetsChanged?.call();
    _changed();
  }

  void _checkCycle(int parent, int child) {
    if (arena.isInside(parent, child)) {
      vm.throwError(
        'HierarchyRequestError',
        'The new child element contains the parent.',
      );
    }
  }

  List<int> _moveTargets(int node) {
    if (arena.tagAtom[node] != _fragmentAtom) return [node];
    final children = <int>[];
    var child = arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      children.add(child);
      child = arena.nextSiblingIdx[child];
    }
    return children;
  }

  int _toNode(Object? value) {
    final node = ctx.unwrap(value);
    if (node != DocumentArena.noNode) return node;
    final text = arena.createTextNode(vm.toStringValue(value));
    return text;
  }

  Object? _append(int parent, int child) {
    _checkCycle(parent, child);
    for (final node in _moveTargets(child)) {
      _linkChild(parent, node, DocumentArena.noNode);
      _noteMutation(node);
      _announce(node);
    }
    return ctx.wrap(child);
  }

  /// Where [node] sits in [list], looking at the ends first, or -1.
  int _positionIn(List<int> list, int node) {
    if (list.isEmpty) return -1;
    if (list.first == node) return 0;
    if (list.last == node) return list.length - 1;
    return list.indexOf(node);
  }

  /// The child lists of [parent] that are current, or `null` for each that
  /// was never asked for or is out of date.
  (JsNodeCollection?, JsNodeCollection?) _currentChildLists(int parent) {
    final nodes = _childNodeLists[parent];
    final elements = _childElementLists[parent];
    return (
      switch (nodes) {
        final JsNodeCollection list when list.isCurrent => list,
        _ => null,
      },
      switch (elements) {
        final JsNodeCollection list when list.isCurrent => list,
        _ => null,
      },
    );
  }

  /// Moves [node] under [parent] before [reference] (the end when it is
  /// [DocumentArena.noNode]). The child lists of [parent] that were current
  /// are adjusted instead of being built again, which keeps a loop that
  /// inserts and reads `childNodes.length` linear.
  void _linkChild(int parent, int node, int before) {
    // Inserting a node before itself leaves it where it is.
    final reference = switch (before == node) {
      true => arena.nextSiblingIdx[node],
      false => before,
    };
    final (nodes, elements) = _currentChildLists(parent);
    final isMove = arena.parentIdx[node] == parent;
    final tracked = !isMove && (nodes != null || elements != null);
    var nodeIndex = -1;
    var elementIndex = -1;
    if (tracked) {
      if (nodes != null) {
        nodeIndex = switch (reference == DocumentArena.noNode) {
          true => nodes.nodes.length,
          false => _positionIn(nodes.nodes, reference),
        };
      }
      if (elements != null && arena.isElement(node)) {
        var anchor = reference;
        while (anchor != DocumentArena.noNode && !arena.isElement(anchor)) {
          anchor = arena.nextSiblingIdx[anchor];
        }
        elementIndex = switch (anchor == DocumentArena.noNode) {
          true => elements.nodes.length,
          false => _positionIn(elements.nodes, anchor),
        };
      }
    }
    switch (reference == DocumentArena.noNode) {
      case true:
        arena.appendChild(parent, node);
      case false:
        arena.insertBefore(parent, node, reference);
    }
    if (!tracked) return;
    if (nodes != null && nodeIndex >= 0) nodes.patchInsert(nodeIndex, node);
    if (elements != null) {
      switch ((arena.isElement(node), elementIndex)) {
        case (true, >= 0):
          elements.patchInsert(elementIndex, node);
        case (false, _):
          elements.keepCurrent();
        default:
      }
    }
  }

  /// Unlinks [node] from its parent, adjusting the parent's current child
  /// lists the way [_linkChild] does.
  void _unlinkChild(int node) {
    final parent = arena.parentIdx[node];
    if (parent == DocumentArena.noNode) return;
    final (nodes, elements) = _currentChildLists(parent);
    final nodeIndex = switch (nodes) {
      final JsNodeCollection list => _positionIn(list.nodes, node),
      null => -1,
    };
    final elementIndex = switch ((elements, arena.isElement(node))) {
      (final JsNodeCollection list, true) => _positionIn(list.nodes, node),
      _ => -1,
    };
    ctx.beforeRemove?.call(node);
    ctx.removing = (
      node: node,
      previous: arena.prevSiblingIdx[node],
      next: arena.nextSiblingIdx[node],
    );
    arena.detach(node);
    ctx.removing = null;
    if (nodes != null && nodeIndex >= 0) nodes.patchRemove(nodeIndex);
    if (elements != null) {
      switch ((arena.isElement(node), elementIndex)) {
        case (true, >= 0):
          elements.patchRemove(elementIndex);
        case (false, _):
          elements.keepCurrent();
        default:
      }
    }
  }

  void _announce(int node) {
    if (!ctx.isConnected(node)) return;
    ctx.onNodeInserted?.call(node);
  }

  void _insertBefore(int parent, int child, int reference) {
    _checkCycle(parent, child);
    for (final node in _moveTargets(child)) {
      _linkChild(parent, node, reference);
      _noteMutation(node);
      _announce(node);
    }
  }

  int _firstElementChild(int node) {
    var child = arena.firstChildIdx[node];
    while (child != DocumentArena.noNode && !arena.isElement(child)) {
      child = arena.nextSiblingIdx[child];
    }
    return child;
  }

  int _lastElementChild(int node) {
    var child = arena.lastChildIdx[node];
    while (child != DocumentArena.noNode && !arena.isElement(child)) {
      child = arena.prevSiblingIdx[child];
    }
    return child;
  }

  int _nextElement(int node) {
    var next = arena.nextSiblingIdx[node];
    while (next != DocumentArena.noNode && !arena.isElement(next)) {
      next = arena.nextSiblingIdx[next];
    }
    return next;
  }

  int _previousElement(int node) {
    var previous = arena.prevSiblingIdx[node];
    while (previous != DocumentArena.noNode && !arena.isElement(previous)) {
      previous = arena.prevSiblingIdx[previous];
    }
    return previous;
  }

  List<int> _children(int node) {
    final result = <int>[];
    var child = arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      result.add(child);
      child = arena.nextSiblingIdx[child];
    }
    return result;
  }

  List<int> _elementChildren(int node) => [
    for (final child in _children(node))
      if (arena.isElement(child)) child,
  ];

  void _setText(int node, String text) {
    final tag = arena.tagAtom[node];
    if (tag == Atoms.text || tag == Atoms.comment) {
      final before = _textContent(node);
      final edit = switch (ctx.pendingDataEdit) {
        final pending? when pending.node == node => pending,
        _ => (node: node, offset: 0, count: before.length),
      };
      ctx.pendingDataEdit = null;
      final inserted = text.length - before.length + edit.count;
      ctx.onReplaceData?.call(node, edit.offset, edit.count, inserted);
      arena.textOverrides[node] = text;
      ctx.onCharacterData?.call(node, before);
      arena.markDirty(node, DirtyFlags.all);
      final parent = arena.parentIdx[node];
      if (parent != DocumentArena.noNode) {
        arena.markDirty(parent, DirtyFlags.all);
      }
      _noteMutation(node);
      return;
    }
    final hadStyle = _affectsStyleSheets(node) || _isStyleElement(node);
    ctx.batchChildren(node, () {
      arena.clearChildren(node);
      if (text.isNotEmpty) {
        final created = arena.createTextNode(text);
        arena.appendChild(node, created);
      }
    });
    if (hadStyle || _isStyleElement(node)) ctx.onStyleSheetsChanged?.call();
    _changed();
  }

  /// `innerText = text`: the text with each line break as a `<br>`.
  void _setRenderedText(int node, String text) {
    final lines = text.replaceAll('\r\n', '\n').split(RegExp('[\r\n]'));
    if (lines.length == 1) {
      _setText(node, text);
      return;
    }
    ctx.batchChildren(node, () {
      arena.clearChildren(node);
      for (var index = 0; index < lines.length; index++) {
        if (index > 0) arena.appendChild(node, arena.createElement(Atoms.br));
        final line = lines[index];
        if (line.isEmpty) continue;
        arena.appendChild(node, arena.createTextNode(line));
      }
    });
    _changed();
  }

  String _textContent(int node) {
    final tag = arena.tagAtom[node];
    if (tag == Atoms.comment) {
      return arena.textOverrides[node] ?? arena.rawText(node);
    }
    if (tag == Atoms.document) return '';
    return arena.textContent(node);
  }

  void _setInnerHtml(int node, String html) {
    // A script or a style holds raw text, which the fragment algorithm reads
    // in the tokenizer state of its context: its `<` starts no tag.
    final tag = arena.tagAtom[node];
    if (tag == Atoms.script || tag == Atoms.style) {
      _setText(node, html);
      return;
    }
    final hadStyle = _affectsStyleSheets(node);
    ctx.batchChildren(node, () {
      arena.clearChildren(node);
      ctx.parser.parseFragment(StringSourceText(html), node);
    });
    ctx.adoptTemplates(node);
    ctx.markParsed(node);
    arena.markDirty(node, DirtyFlags.all);
    for (final child in _children(node)) {
      arena.markDirty(child, DirtyFlags.all);
    }
    if (hadStyle || _affectsStyleSheets(node)) ctx.onStyleSheetsChanged?.call();
    _changed();
  }

  int _cloneNode(int node, bool deep) {
    final tag = arena.tagAtom[node];
    if (tag == Atoms.comment) {
      return arena.createComment(
        arena.textOverrides[node] ?? arena.rawText(node),
      );
    }
    if (tag == Atoms.text) return arena.createTextNode(arena.textOf(node));
    final copy = arena.createElement(tag);
    // The copy is in no tree yet: nothing observes its attributes. Setting
    // them one at a time asked every mutation observer about each, 12 to
    // 25 ms for a template github.com clones.
    arena
      ..copyAttributes(node, copy)
      ..controls.copy(node, copy);
    if (!deep) return copy;
    final contents = arena.templateContents[node];
    if (contents != null) {
      final target = ctx.templateContent(copy);
      for (final child in _children(contents)) {
        arena.appendChild(target, _cloneNode(child, true));
      }
    }
    for (final child in _children(node)) {
      arena.appendChild(copy, _cloneNode(child, true));
    }
    return copy;
  }

  // ───────────── Node ─────────────

  void _nodeMembers(JsObject proto) {
    vm.accessor(proto, 'nodeType', (thisValue, _) {
      final node = _self(thisValue);
      return switch (arena.tagAtom[node]) {
        Atoms.text => 3,
        Atoms.comment => 8,
        Atoms.document => 9,
        Atoms.doctype => 10,
        _ => switch (arena.tagAtom[node] == _fragmentAtom) {
          true => 11,
          false => 1,
        },
      };
    });
    vm.accessor(proto, 'nodeName', (thisValue, _) {
      final node = _self(thisValue);
      return switch (arena.tagAtom[node]) {
        Atoms.text => '#text',
        Atoms.comment => '#comment',
        Atoms.document => '#document',
        _ => ctx.displayName(node),
      };
    });
    vm.accessor(
      proto,
      'nodeValue',
      (thisValue, _) {
        final node = _self(thisValue);
        final tag = arena.tagAtom[node];
        if (tag == Atoms.text || tag == Atoms.comment) {
          return _textContent(node);
        }
        return null;
      },
      (thisValue, args) {
        _setText(_self(thisValue), _string(args, 0));
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'parentNode',
      (thisValue, _) => ctx.wrap(arena.parentIdx[_self(thisValue)]),
    );
    vm.accessor(proto, 'parentElement', (thisValue, _) {
      final parent = arena.parentIdx[_self(thisValue)];
      if (parent == DocumentArena.noNode ||
          !arena.isElement(parent) ||
          ctx.isFragmentLike(parent)) {
        return null;
      }
      return ctx.wrap(parent);
    });
    vm.accessor(
      proto,
      'firstChild',
      (thisValue, _) => ctx.wrap(arena.firstChildIdx[_self(thisValue)]),
    );
    vm.accessor(
      proto,
      'lastChild',
      (thisValue, _) => ctx.wrap(arena.lastChildIdx[_self(thisValue)]),
    );
    vm.accessor(
      proto,
      'nextSibling',
      (thisValue, _) => ctx.wrap(arena.nextSiblingIdx[_self(thisValue)]),
    );
    vm.accessor(
      proto,
      'previousSibling',
      (thisValue, _) => ctx.wrap(arena.prevSiblingIdx[_self(thisValue)]),
    );
    vm.accessor(
      proto,
      'childNodes',
      (thisValue, _) {
        final node = _self(thisValue);
        return _childNodeLists.putIfAbsent(
          node,
          () => ctx.liveNodeList(
            () => _children(node),
            attributeSensitive: false,
          ),
        );
      },
    );
    vm.accessor(proto, 'ownerDocument', (thisValue, _) {
      if (arena.tagAtom[_self(thisValue)] == Atoms.document) return null;
      return ctx.wrap(0);
    });
    vm.accessor(
      proto,
      'isConnected',
      (thisValue, _) => ctx.isConnected(_self(thisValue)),
    );
    vm.accessor(
      proto,
      'textContent',
      (thisValue, _) => _textContent(_self(thisValue)),
      (thisValue, args) {
        _setText(_self(thisValue), switch (argAt(args, 0)) {
          null => '',
          final value => vm.toStringValue(value),
        });
        return undefined;
      },
    );
    vm.method1(
      proto,
      'appendChild',
      (thisValue, first) => _append(_self(thisValue), ctx.requireNode(first)),
      arity: 1,
    );
    vm.method1(proto, 'removeChild', (thisValue, first) {
      final parent = _self(thisValue);
      final child = ctx.requireNode(first);
      if (arena.parentIdx[child] != parent) {
        vm.throwError(
          'NotFoundError',
          'The node to be removed is not a child of this node.',
        );
      }
      _unlinkChild(child);
      _noteMutation(child);
      return ctx.wrap(child);
    }, arity: 1);
    vm.method2(proto, 'insertBefore', (thisValue, first, second) {
      final parent = _self(thisValue);
      final child = ctx.requireNode(first);
      final reference = switch (second) {
        null => DocumentArena.noNode,
        final value when identical(value, undefined) => DocumentArena.noNode,
        final value => ctx.requireNode(value),
      };
      if (reference != DocumentArena.noNode &&
          arena.parentIdx[reference] != parent) {
        vm.throwError(
          'NotFoundError',
          'The node before which the new node is to be inserted is not a child of this node.',
        );
      }
      _insertBefore(parent, child, reference);
      return ctx.wrap(child);
    }, arity: 2);
    vm.method2(proto, 'replaceChild', (thisValue, first, second) {
      final parent = _self(thisValue);
      final replacement = ctx.requireNode(first);
      final old = ctx.requireNode(second);
      if (arena.parentIdx[old] != parent) {
        vm.throwError(
          'NotFoundError',
          'The node to be replaced is not a child of this node.',
        );
      }
      _insertBefore(parent, replacement, old);
      arena.detach(old);
      _noteMutation(old);
      return ctx.wrap(old);
    }, arity: 2);
    vm.method1(
      proto,
      'cloneNode',
      (thisValue, first) =>
          ctx.wrap(_cloneNode(_self(thisValue), vm.toBoolean(first))),
      arity: 1,
    );
    vm.method1(proto, 'contains', (thisValue, first) {
      final other = ctx.unwrap(first);
      if (other == DocumentArena.noNode) return false;
      return arena.isInside(other, _self(thisValue));
    }, arity: 1);
    vm.method(
      proto,
      'hasChildNodes',
      (thisValue, _) =>
          arena.firstChildIdx[_self(thisValue)] != DocumentArena.noNode,
    );
    vm.method(proto, 'normalize', (thisValue, _) {
      final root = _self(thisValue);
      for (final parent in [root, ...ctx.elementsUnder(root)]) {
        _normalizeChildren(parent);
      }
      return undefined;
    });
    vm.method1(
      proto,
      'isSameNode',
      (thisValue, first) => ctx.unwrap(first) == _self(thisValue),
      arity: 1,
    );
    vm.method1(proto, 'compareDocumentPosition', (thisValue, first) {
      final a = _self(thisValue);
      final b = ctx.requireNode(first);
      if (a == b) return 0;
      if (arena.isInside(b, a)) return 20;
      if (arena.isInside(a, b)) return 10;
      final pathA = _ancestry(a);
      final pathB = _ancestry(b);
      // Nodes in different trees still compare the same way every time.
      if (pathA.first != pathB.first) {
        return 1 |
            32 |
            switch (pathA.first < pathB.first) {
              true => 4,
              false => 2,
            };
      }
      var depth = 0;
      while (pathA[depth] == pathB[depth]) {
        depth++;
      }
      var cursor = arena.nextSiblingIdx[pathA[depth]];
      while (cursor != DocumentArena.noNode) {
        if (cursor == pathB[depth]) return 4;
        cursor = arena.nextSiblingIdx[cursor];
      }
      return 2;
    }, arity: 1);
  }

  /// Drops the empty text children of [parent] and joins adjacent ones.
  void _normalizeChildren(int parent) {
    var child = arena.firstChildIdx[parent];
    while (child != DocumentArena.noNode) {
      final next = arena.nextSiblingIdx[child];
      if (arena.tagAtom[child] != Atoms.text) {
        child = next;
        continue;
      }
      final buffer = StringBuffer(_textContent(child));
      var follower = next;
      while (follower != DocumentArena.noNode &&
          arena.tagAtom[follower] == Atoms.text) {
        final after = arena.nextSiblingIdx[follower];
        buffer.write(_textContent(follower));
        _unlinkChild(follower);
        _noteMutation(follower);
        follower = after;
      }
      final joined = buffer.toString();
      final grew = joined.isNotEmpty && joined != _textContent(child);
      if (grew) _setText(child, joined);
      if (joined.isEmpty) {
        _unlinkChild(child);
        _noteMutation(child);
      }
      child = follower;
    }
  }

  /// The `tabIndex` of an element without the attribute: 0 for what can
  /// take focus by itself, -1 for the rest.
  int _defaultTabIndex(int node) {
    final tag = arena.tagAtom[node];
    final focusable = switch (tag) {
      Atoms.a => arena.hasAttribute(node, Atoms.hrefAttr),
      Atoms.button || Atoms.select || Atoms.textarea || Atoms.summary => true,
      Atoms.input =>
        (arena.attribute(node, Atoms.typeAttr) ?? '').toLowerCase() != 'hidden',
      Atoms.video || Atoms.audio => arena.hasAttribute(node, _atom('controls')),
      _ =>
        tag == _atom('iframe') ||
            tag == _atom('area') && arena.hasAttribute(node, Atoms.hrefAttr),
    };
    if (focusable) return 0;
    final editable = arena.attribute(node, _atom('contenteditable'));
    return switch (editable?.toLowerCase()) {
      '' || 'true' || 'plaintext-only' => 0,
      _ => -1,
    };
  }

  /// [node] and its ancestors, the root first.
  List<int> _ancestry(int node) {
    final path = <int>[];
    var cursor = node;
    while (cursor != DocumentArena.noNode) {
      path.add(cursor);
      cursor = arena.parentIdx[cursor];
    }
    return path.reversed.toList();
  }

  // ───────────── Element ─────────────

  /// The element children of a node, as elements and documents have them.
  void _parentNodeMembers(JsObject proto) {
    vm.accessor(
      proto,
      'children',
      (thisValue, _) {
        final node = _self(thisValue);
        return _childElementLists.putIfAbsent(
          node,
          () => ctx.htmlCollection(
            () => _elementChildren(node),
            attributeSensitive: false,
          ),
        );
      },
    );
    vm.accessor(
      proto,
      'childElementCount',
      (thisValue, _) {
        var count = 0;
        var child = arena.firstChildIdx[_self(thisValue)];
        while (child != DocumentArena.noNode) {
          if (arena.isElement(child)) count++;
          child = arena.nextSiblingIdx[child];
        }
        return count;
      },
    );
    vm.accessor(
      proto,
      'firstElementChild',
      (thisValue, _) => ctx.wrap(_firstElementChild(_self(thisValue))),
    );
    vm.accessor(
      proto,
      'lastElementChild',
      (thisValue, _) => ctx.wrap(_lastElementChild(_self(thisValue))),
    );
  }

  void _elementMembers(JsObject proto) {
    vm.accessor(
      proto,
      'tagName',
      (thisValue, _) => ctx.displayName(_self(thisValue)),
    );
    vm.accessor(
      proto,
      'localName',
      (thisValue, _) => ctx.localName(_self(thisValue)),
    );
    _parentNodeMembers(proto);
    vm.accessor(
      proto,
      'nextElementSibling',
      (thisValue, _) => ctx.wrap(_nextElement(_self(thisValue))),
    );
    vm.accessor(
      proto,
      'previousElementSibling',
      (thisValue, _) => ctx.wrap(_previousElement(_self(thisValue))),
    );
    vm.accessor(
      proto,
      'innerHTML',
      (thisValue, _) => HtmlSerializer.inner(arena, _self(thisValue)),
      (thisValue, args) {
        _setInnerHtml(_self(thisValue), switch (argAt(args, 0)) {
          null => '',
          final value => vm.toStringValue(value),
        });
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'outerHTML',
      (thisValue, _) => HtmlSerializer.outer(arena, _self(thisValue)),
      (thisValue, args) {
        final node = _self(thisValue);
        final parent = arena.parentIdx[node];
        if (parent == DocumentArena.noNode) return undefined;
        _insertHtml(node, 'beforebegin', _string(args, 0));
        arena.detach(node);
        _changed();
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'innerText',
      (thisValue, _) => _innerText(_self(thisValue)),
      (thisValue, args) {
        _setRenderedText(_self(thisValue), _string(args, 0));
        return undefined;
      },
    );
    vm.method(
      proto,
      'getHTML',
      (thisValue, _) => HtmlSerializer.inner(arena, _self(thisValue)),
    );
    vm.method1(proto, 'setHTMLUnsafe', (thisValue, first) {
      _setInnerHtml(_self(thisValue), vm.toStringValue(first));
      return undefined;
    }, arity: 1);

    vm.method1(proto, 'getAttribute', (thisValue, first) {
      final node = _self(thisValue);
      final atom = _attributeAtom(node, first);
      if (atom < 0) return null;
      return arena.attribute(node, atom);
    }, arity: 1);
    vm.method2(proto, 'setAttribute', (thisValue, first, second) {
      final node = _self(thisValue);
      final name = _attributeName(node, first);
      final value = vm.toStringValue(second);
      arena.setAttribute(node, arena.atoms.intern(name), value);
      _afterAttribute(node, name);
      return undefined;
    }, arity: 2);
    vm.method1(proto, 'removeAttribute', (thisValue, first) {
      final node = _self(thisValue);
      final atom = _attributeAtom(node, first);
      if (atom < 0 || !arena.hasAttribute(node, atom)) return undefined;
      arena.removeAttribute(node, atom);
      _afterAttribute(node, arena.atoms.resolve(atom));
      return undefined;
    }, arity: 1);
    vm.method1(
      proto,
      'hasAttribute',
      (thisValue, first) {
        final node = _self(thisValue);
        final atom = _attributeAtom(node, first);
        return atom >= 0 && arena.hasAttribute(node, atom);
      },
      arity: 1,
    );
    vm.method(
      proto,
      'hasAttributes',
      (thisValue, _) =>
          arena.firstAttr[_self(thisValue)] != DocumentArena.noNode,
    );
    vm.method2(proto, 'toggleAttribute', (thisValue, first, second) {
      final node = _self(thisValue);
      final atom = arena.atoms.intern(_attributeName(node, first));
      final force = second;
      final has = arena.hasAttribute(node, atom);
      final want = switch (force) {
        final value when identical(value, undefined) => !has,
        final value => vm.toBoolean(value),
      };
      if (want && !has) arena.setAttribute(node, atom, '');
      if (!want && has) arena.removeAttribute(node, atom);
      _changed();
      return want;
    }, arity: 1);
    vm.method(proto, 'getAttributeNames', (thisValue, _) {
      final names = <Object?>[];
      final node = _self(thisValue);
      final svg = SvgNames.inSvg(arena, node);
      var slot = arena.firstAttr[node];
      while (slot != DocumentArena.noNode) {
        final name = arena.atoms.resolve(arena.attrName[slot]);
        names.add(switch (svg) {
          true => SvgNames.attribute(name),
          false => name,
        });
        slot = arena.attrNext[slot];
      }
      return vm.newArray(names);
    });

    vm.method1(proto, 'querySelector', (thisValue, first) {
      final list = ctx.parseSelector(vm.toStringValue(first));
      final scope = _self(thisValue);
      for (final node in ctx.elementsUnder(scope)) {
        if (ctx.matches(node, list, scope: scope)) return ctx.wrap(node);
      }
      return null;
    }, arity: 1);
    vm.method1(proto, 'querySelectorAll', (thisValue, first) {
      final list = ctx.parseSelector(vm.toStringValue(first));
      final scope = _self(thisValue);
      return ctx.nodeList([
        for (final node in ctx.elementsUnder(scope))
          if (ctx.matches(node, list, scope: scope)) node,
      ]);
    }, arity: 1);
    for (final name in const ['matches', 'webkitMatchesSelector']) {
      vm.method1(
        proto,
        name,
        (thisValue, first) => ctx.matches(
          _self(thisValue),
          ctx.parseSelector(vm.toStringValue(first)),
          scope: _self(thisValue),
        ),
        arity: 1,
      );
    }
    vm.method1(proto, 'closest', (thisValue, first) {
      final list = ctx.parseSelector(vm.toStringValue(first));
      final scope = _self(thisValue);
      var cursor = scope;
      while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
        if (ctx.matches(cursor, list, scope: scope)) return ctx.wrap(cursor);
        cursor = arena.parentIdx[cursor];
      }
      return null;
    }, arity: 1);
    vm.method1(proto, 'getElementsByTagName', (thisValue, first) {
      final written = vm.toStringValue(first);
      final all = written == '*';
      final atom = arena.atoms.lookup(written.toLowerCase());
      // An element of an XML document matches its name as written.
      final xmlAtom = arena.atoms.lookup(written);
      final xml = ctx.xmlElements;
      final scope = _self(thisValue);
      return ctx.htmlCollection(
        () => [
          for (final node in ctx.elementsUnder(scope))
            if (all ||
                arena.tagAtom[node] ==
                    switch (xml.isNotEmpty && xml.contains(node)) {
                      true => xmlAtom,
                      false => atom,
                    })
              node,
        ],
      );
    }, arity: 1);
    vm.method2(proto, 'getElementsByTagNameNS', (thisValue, first, second) {
      final namespace = switch (first) {
        null => '',
        final value => vm.toStringValue(value),
      };
      final name = vm.toStringValue(second).toLowerCase();
      final anyName = name == '*';
      final atom = arena.atoms.lookup(name);
      final scope = _self(thisValue);
      bool inNamespace(int node) => switch (namespace) {
        '*' => true,
        'http://www.w3.org/2000/svg' => ctx.isSvg(node),
        'http://www.w3.org/1999/xhtml' => !ctx.isSvg(node),
        _ => false,
      };
      return ctx.htmlCollection(
        () => [
          for (final node in ctx.elementsUnder(scope))
            if ((anyName || arena.tagAtom[node] == atom) && inNamespace(node))
              node,
        ],
      );
    }, arity: 2);
    vm.method1(proto, 'getElementsByClassName', (thisValue, first) {
      final wanted = [
        for (final name in vm.toStringValue(first).split(RegExp(r'\s+')))
          if (name.isNotEmpty) arena.atoms.intern(name),
      ];
      final scope = _self(thisValue);
      return ctx.htmlCollection(
        () => [
          for (final node in ctx.elementsUnder(scope))
            if (wanted.every((atom) => arena.hasClass(node, atom))) node,
        ],
      );
    }, arity: 1);

    vm.method(proto, 'append', (thisValue, args) {
      final parent = _self(thisValue);
      for (final value in args) {
        _append(parent, _toNode(value));
      }
      return undefined;
    });
    vm.method(proto, 'prepend', (thisValue, args) {
      final parent = _self(thisValue);
      final first = arena.firstChildIdx[parent];
      for (final value in args) {
        _insertBefore(parent, _toNode(value), first);
      }
      return undefined;
    });
    vm.method(proto, 'before', (thisValue, args) {
      final node = _self(thisValue);
      final parent = arena.parentIdx[node];
      if (parent == DocumentArena.noNode) return undefined;
      for (final value in args) {
        _insertBefore(parent, _toNode(value), node);
      }
      return undefined;
    });
    vm.method(proto, 'after', (thisValue, args) {
      final node = _self(thisValue);
      final parent = arena.parentIdx[node];
      if (parent == DocumentArena.noNode) return undefined;
      final next = arena.nextSiblingIdx[node];
      for (final value in args) {
        _insertBefore(parent, _toNode(value), next);
      }
      return undefined;
    });
    vm.method(proto, 'remove', (thisValue, _) {
      final node = _self(thisValue);
      if (arena.parentIdx[node] == DocumentArena.noNode) return undefined;
      _unlinkChild(node);
      _noteMutation(node);
      return undefined;
    });
    vm.method(proto, 'replaceWith', (thisValue, args) {
      final node = _self(thisValue);
      final parent = arena.parentIdx[node];
      if (parent == DocumentArena.noNode) return undefined;
      final replacements = [for (final value in args) _toNode(value)];
      // The replacements go where the node was, before the first following
      // sibling that is not one of them; a node among them stays.
      var viable = arena.nextSiblingIdx[node];
      while (viable != DocumentArena.noNode && replacements.contains(viable)) {
        viable = arena.nextSiblingIdx[viable];
      }
      if (!replacements.contains(node)) {
        _unlinkChild(node);
        _noteMutation(node);
      }
      for (final replacement in replacements) {
        _insertBefore(parent, replacement, viable);
      }
      return undefined;
    });
    vm.method(proto, 'replaceChildren', (thisValue, args) {
      final node = _self(thisValue);
      arena.clearChildren(node);
      for (final value in args) {
        _append(node, _toNode(value));
      }
      _changed();
      return undefined;
    });
    vm.method2(proto, 'insertAdjacentHTML', (thisValue, first, second) {
      _insertHtml(
        _self(thisValue),
        vm.toStringValue(first).toLowerCase(),
        vm.toStringValue(second),
      );
      return undefined;
    }, arity: 2);
    vm.method2(proto, 'insertAdjacentText', (thisValue, first, second) {
      final node = _self(thisValue);
      final text = arena.createTextNode(vm.toStringValue(second));
      _adjacent(node, vm.toStringValue(first).toLowerCase(), text);
      return undefined;
    }, arity: 2);
    vm.method2(proto, 'insertAdjacentElement', (thisValue, first, second) {
      final node = _self(thisValue);
      final element = ctx.requireNode(second);
      _adjacent(node, vm.toStringValue(first).toLowerCase(), element);
      return ctx.wrap(element);
    }, arity: 2);
    vm.method(proto, 'focus', (thisValue, _) {
      ctx.onFocus?.call(_self(thisValue));
      return undefined;
    });
    vm.method(proto, 'blur', (thisValue, _) {
      ctx.onFocus?.call(DocumentArena.noNode);
      return undefined;
    });
    vm.method(proto, 'click', (thisValue, _) {
      final node = _self(thisValue);
      final handled = ctx.onClick?.call(node) ?? false;
      if (!handled) ctx.clickWithoutHost?.call(node);
      return undefined;
    });
    vm.method1(proto, 'getContext', (thisValue, first) {
      final node = _self(thisValue);
      if (arena.tagAtom[node] != _atom('canvas')) return null;
      final type = vm.toStringValue(first);
      return ctx.onGetContext?.call(node, type);
    }, arity: 1);
    vm.method1(proto, 'toDataURL', (thisValue, first) {
      final node = _self(thisValue);
      final type = switch (first) {
        final String value => value,
        _ => 'image/png',
      };
      return ctx.onCanvasDataUrl?.call(node, type) ?? 'data:image/png;base64,';
    });
    vm.method(proto, 'scrollIntoView', (thisValue, args) {
      final first = argAt(args, 0);
      final (block, inline, behavior) = switch (first) {
        final JsObject options => (
          vm.getProp(options, 'block'),
          vm.getProp(options, 'inline'),
          vm.getProp(options, 'behavior'),
        ),
        false => ('end', undefined, undefined),
        _ => ('start', undefined, undefined),
      };
      final node = _self(thisValue);
      ctx.environment.ensureLayoutFor(node);
      // The boxes that scroll the element come first, the page last, to
      // where the element then stands.
      final (:steps, :box) = ctx.environment.scrollIntoViewSteps(
        node,
        block: switch (block) {
          final String value => value,
          _ => 'start',
        },
        inline: switch (inline) {
          final String value => value,
          _ => 'nearest',
        },
      );
      for (final step in steps) {
        ctx.environment.scrollElementTo(
          step.node,
          left: step.left,
          top: step.top,
          smooth: ctx.scrollsSmoothly(behavior, step.node),
        );
      }
      if (box == null) return ctx.scrollDone();
      final scrollY = ctx.environment.scrollY;
      final viewport = ctx.environment.viewportHeight;
      final top = switch (block) {
        'center' => box.y + box.height / 2 - viewport / 2,
        'end' => box.y + box.height - viewport,
        'nearest' when box.y < scrollY => box.y,
        'nearest' when box.y + box.height > scrollY + viewport =>
          box.y + box.height - viewport,
        'nearest' => scrollY,
        _ => box.y,
      };
      ctx.environment.scrollTo(
        top,
        smooth: ctx.scrollsSmoothly(behavior, -1),
      );
      return ctx.scrollDone();
    });
    vm.method(
      proto,
      'getBoundingClientRect',
      (thisValue, _) => _rect(_self(thisValue)),
    );
    vm.method(proto, 'getClientRects', (thisValue, _) {
      ctx.environment.ensureLayoutFor(_self(thisValue));
      return ctx.rectList(ctx.environment.clientRects(_self(thisValue)));
    });
  }

  void _afterAttribute(int node, String name) {
    if (name == 'class' || name == 'style' || name == 'id') {
      _changed();
      return;
    }
    if (name.startsWith('on') && name.length > 2) {
      ctx.onInlineHandler?.call(node, name.substring(2));
    }
    if (name == 'rel' || name == 'href') {
      if (_isStyleElement(node)) ctx.onStyleSheetsChanged?.call();
    }
    _changed();
  }

  void _adjacent(int node, String position, int child) {
    switch (position) {
      case 'beforebegin':
        final parent = arena.parentIdx[node];
        if (parent != DocumentArena.noNode) _insertBefore(parent, child, node);
      case 'afterbegin':
        _insertBefore(node, child, arena.firstChildIdx[node]);
      case 'beforeend':
        _append(node, child);
      case 'afterend':
        final parent = arena.parentIdx[node];
        if (parent != DocumentArena.noNode) {
          _insertBefore(parent, child, arena.nextSiblingIdx[node]);
        }
      default:
        vm.throwError(
          'SyntaxError',
          "The value provided ('$position') is not one of 'beforebegin', 'afterbegin', 'beforeend', or 'afterend'.",
        );
    }
  }

  void _insertHtml(int node, String position, String html) {
    final holder = arena.createElement(Atoms.div);
    ctx.parser.parseFragment(StringSourceText(html), holder);
    ctx.adoptTemplates(holder);
    final moving = _children(holder);
    for (final child in moving) {
      arena.detach(child);
      _adjacent(node, position, child);
    }
  }

  String _innerText(int node) => _renderedText.of(node);

  late final RenderedText _renderedText = RenderedText(ctx);

  JsObject _rect(int node) {
    ctx.environment.ensureLayoutFor(node);
    return ctx.viewportRect(
      DomContext.boundsOf(ctx.environment.clientRects(node)),
    );
  }

  // ───────────── reflected properties ─────────────

  void _reflectedProperties(JsObject proto) {
    void string(String property, String attribute) {
      vm.accessor(
        proto,
        property,
        (thisValue, _) =>
            arena.attribute(_self(thisValue), _atom(attribute)) ?? '',
        (thisValue, args) {
          final node = _self(thisValue);
          arena.setAttribute(
            node,
            arena.atoms.intern(attribute),
            _string(args, 0),
          );
          _afterAttribute(node, attribute);
          return undefined;
        },
      );
    }

    void boolean(String property, String attribute) {
      vm.accessor(
        proto,
        property,
        (thisValue, _) =>
            arena.hasAttribute(_self(thisValue), _atom(attribute)),
        (thisValue, args) {
          final node = _self(thisValue);
          final atom = arena.atoms.intern(attribute);
          switch (vm.toBoolean(argAt(args, 0))) {
            case true:
              if (!arena.hasAttribute(node, atom)) {
                arena.setAttribute(node, atom, '');
              }
            case false:
              arena.removeAttribute(node, atom);
          }
          _changed();
          return undefined;
        },
      );
    }

    string('id', 'id');
    string('className', 'class');
    for (final entry in const {
      'title': 'title',
      'lang': 'lang',
      'dir': 'dir',
      'href': 'href',
      'src': 'src',
      'alt': 'alt',
      'name': 'name',
      'placeholder': 'placeholder',
      'htmlFor': 'for',
      'rel': 'rel',
      'target': 'target',
      'action': 'action',
      'method': 'method',
      'type': 'type',
      'min': 'min',
      'max': 'max',
      'step': 'step',
      'pattern': 'pattern',
      'accept': 'accept',
      'autocomplete': 'autocomplete',
      'content': 'content',
    }.entries) {
      string(entry.key, entry.value);
    }
    for (final entry in const {
      'hidden': 'hidden',
      'disabled': 'disabled',
      'readOnly': 'readonly',
      'required': 'required',
      'multiple': 'multiple',
      'autofocus': 'autofocus',
      'selected': 'selected',
      'open': 'open',
      'draggable': 'draggable',
    }.entries) {
      boolean(entry.key, entry.value);
    }
    for (final entry in const {
      'tabIndex': 'tabindex',
      'colSpan': 'colspan',
      'rowSpan': 'rowspan',
      'maxLength': 'maxlength',
      'width': 'width',
      'height': 'height',
      'size': 'size',
      'cols': 'cols',
      'rows': 'rows',
    }.entries) {
      vm.accessor(
        proto,
        entry.key,
        (thisValue, _) {
          final node = _self(thisValue);
          final isImage = arena.tagAtom[node] == Atoms.img;
          if (isImage && (entry.key == 'width' || entry.key == 'height')) {
            if (_renderedImageSize(node, entry.key == 'width')
                case final rendered?) {
              return rendered;
            }
          }
          final raw = arena.attribute(node, _atom(entry.value));
          final isCanvas = arena.tagAtom[node] == _atom('canvas');
          return switch (int.tryParse(raw ?? '')) {
            final int value => value,
            null => switch (entry.key) {
              'tabIndex' => _defaultTabIndex(node),
              'colSpan' || 'rowSpan' => 1,
              'width' when isCanvas => 300,
              'height' when isCanvas => 150,
              _ => 0,
            },
          };
        },
        (thisValue, args) {
          final node = _self(thisValue);
          arena.setAttribute(
            node,
            arena.atoms.intern(entry.value),
            _string(args, 0),
          );
          _changed();
          return undefined;
        },
      );
    }
  }

  /// The width or height of the picture [node] as it is rendered, inside
  /// its padding and borders, as an image's `width` and `height` read it;
  /// `null` when it is not rendered, and they read its attributes.
  int? _renderedImageSize(int node, bool width) {
    final environment = ctx.environment;
    environment.ensureLayoutFor(node);
    final box = environment.boundingBox(node);
    if (box == null) return null;
    final inside = environment.clientBox(node);
    double padding(int prop) => environment.usedLength(node, prop) ?? 0;
    final size = switch (width) {
      true =>
        inside.width - padding(Prop.paddingLeft) - padding(Prop.paddingRight),
      false =>
        inside.height - padding(Prop.paddingTop) - padding(Prop.paddingBottom),
    };
    return size.round();
  }

  void _layoutProperties(JsObject proto) {
    num read(
      int node,
      double Function(({double x, double y, double width, double height}) box)
      pick,
    ) {
      ctx.environment.ensureLayoutFor(node);
      final box = ctx.environment.boundingBox(node);
      if (box == null) return 0;
      return pick(box).round();
    }

    bool isViewportNode(int node) =>
        node == ctx.documentElement() || node == ctx.body();

    // The element whose scroll position is the page's: the root, or the body
    // of a document in quirks mode.
    bool scrollsViewport(int node) => switch (ctx.quirks) {
      true => node == ctx.body(),
      false => node == ctx.documentElement(),
    };

    num scrollMetric(
      int node,
      double Function(
        ({
          double left,
          double top,
          double width,
          double height,
          double clientWidth,
          double clientHeight,
        })
        scroll,
      )
      pick,
      double Function(({double x, double y, double width, double height}) box)
      fallback,
    ) {
      final target = switch (ctx.quirks && node == ctx.body()) {
        true => ctx.documentElement(),
        false => node,
      };
      ctx.environment.ensureLayoutFor(target);
      final scroll =
          ctx.environment.elementScroll(target) ??
          ctx.environment.unscrolledOverflow(target);
      if (scroll != null) return pick(scroll).round();
      return read(target, fallback);
    }

    num client(int node, double Function(DomBox box) pick) {
      ctx.environment.ensureLayoutFor(node);
      return pick(ctx.environment.clientBox(node)).round();
    }

    num clientSize(int node, bool horizontal) {
      // The root's client box is the viewport, whatever the page holds:
      // pages read it on every scroll and resize, and laying out the whole
      // document to answer it cost github.com 100 ms a read.
      final isRoot = node == ctx.documentElement();
      final shown = !(ctx.styles?.styleOf(node).isDisplayNone ?? false);
      if (isRoot && shown) {
        return switch (horizontal) {
          true => ctx.environment.viewportWidth,
          false => ctx.environment.viewportHeight,
        }.round();
      }
      // A width needs only the boxes holding the element laid out.
      if (horizontal && shown) {
        if (ctx.environment.widths(node) case (
          client: final width,
          offset: _,
        )) {
          return width.round();
        }
      }
      ctx.environment.ensureLayoutFor(node);
      final scroll = ctx.environment.elementScroll(node);
      if (scroll != null && !isViewportNode(node)) {
        return switch (horizontal) {
          true => scroll.clientWidth,
          false => scroll.clientHeight,
        }.round();
      }
      final box = ctx.environment.clientBox(node);
      return switch (horizontal) {
        true => box.width,
        false => box.height,
      }.round();
    }

    vm.accessor(
      proto,
      'clientWidth',
      (thisValue, _) => clientSize(_self(thisValue), true),
    );
    vm.accessor(
      proto,
      'clientHeight',
      (thisValue, _) => clientSize(_self(thisValue), false),
    );
    vm.accessor(
      proto,
      'clientLeft',
      (thisValue, _) => client(_self(thisValue), (box) => box.x),
    );
    vm.accessor(
      proto,
      'clientTop',
      (thisValue, _) => client(_self(thisValue), (box) => box.y),
    );
    vm.accessor(
      proto,
      'scrollWidth',
      (thisValue, _) => scrollMetric(
        _self(thisValue),
        (scroll) => scroll.width,
        (box) => box.width,
      ),
    );
    vm.accessor(
      proto,
      'scrollHeight',
      (thisValue, _) => scrollMetric(
        _self(thisValue),
        (scroll) => scroll.height,
        (box) => box.height,
      ),
    );
    vm.accessor(
      proto,
      'scrollTop',
      (thisValue, _) {
        final node = _self(thisValue);
        if (scrollsViewport(node)) return ctx.environment.scrollY;
        return ctx.environment.elementScroll(node)?.top ?? 0;
      },
      (thisValue, args) {
        final node = _self(thisValue);
        final value = vm.toNumber(argAt(args, 0)).toDouble();
        if (scrollsViewport(node)) {
          ctx.environment.scrollTo(
            value,
            smooth: ctx.scrollsSmoothly(undefined, -1),
          );
          return undefined;
        }
        ctx.environment.scrollElementTo(
          node,
          top: value,
          smooth: ctx.scrollsSmoothly(undefined, node),
        );
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'scrollLeft',
      (thisValue, _) {
        final node = _self(thisValue);
        if (scrollsViewport(node)) return ctx.environment.scrollX;
        return ctx.environment.elementScroll(node)?.left ?? 0;
      },
      (thisValue, args) {
        final node = _self(thisValue);
        final value = vm.toNumber(argAt(args, 0)).toDouble();
        if (scrollsViewport(node)) {
          ctx.environment.scrollAcrossTo(value);
          return undefined;
        }
        ctx.environment.scrollElementTo(
          node,
          left: value,
          smooth: ctx.scrollsSmoothly(undefined, node),
        );
        return undefined;
      },
    );
    num offset(int node, double Function(DomBox box) pick) {
      ctx.environment.ensureLayoutFor(node);
      final geometry = ctx.environment.offsetGeometry(node);
      if (geometry == null) return 0;
      return pick(geometry.box).round();
    }

    vm.accessor(proto, 'offsetWidth', (thisValue, _) {
      final node = _self(thisValue);
      if (ctx.environment.widths(node) case (offset: final width, client: _)) {
        return width.round();
      }
      return offset(node, (box) => box.width);
    });
    vm.accessor(
      proto,
      'offsetHeight',
      (thisValue, _) => offset(_self(thisValue), (box) => box.height),
    );
    // Where a box sits in its offset parent needs only what places it there.
    vm.accessor(proto, 'offsetTop', (thisValue, _) {
      final node = _self(thisValue);
      if (ctx.environment.offsetPosition(node) case (left: _, :final top)) {
        return top.round();
      }
      return offset(node, (box) => box.y);
    });
    vm.accessor(proto, 'offsetLeft', (thisValue, _) {
      final node = _self(thisValue);
      if (ctx.environment.offsetPosition(node) case (:final left, top: _)) {
        return left.round();
      }
      return offset(node, (box) => box.x);
    });
    vm.accessor(proto, 'offsetParent', (thisValue, _) {
      ctx.environment.ensureLayoutFor(_self(thisValue));
      final parent = ctx.environment.offsetGeometry(_self(thisValue))?.parent;
      if (parent == null || parent < 0) return null;
      return ctx.wrap(parent);
    });
    vm.method(proto, 'scrollTo', (thisValue, args) {
      final first = argAt(args, 0);
      final top = switch (first) {
        final JsObject options => vm.getProp(options, 'top'),
        _ => argAt(args, 1),
      };
      final node = _self(thisValue);
      final leftValue = switch (first) {
        final JsObject options => vm.getProp(options, 'left'),
        _ => first,
      };
      final behavior = switch (first) {
        final JsObject options => vm.getProp(options, 'behavior'),
        _ => undefined,
      };
      if (scrollsViewport(node)) {
        final x = vm.toNumber(leftValue).toDouble();
        if (!x.isNaN) ctx.environment.scrollAcrossTo(x);
        final y = vm.toNumber(top).toDouble();
        ctx.environment.scrollTo(
          switch (y.isNaN) {
            true => ctx.environment.scrollY,
            false => y,
          },
          smooth: ctx.scrollsSmoothly(behavior, -1),
        );
        return ctx.scrollDone();
      }
      ctx.environment.scrollElementTo(
        node,
        left: switch (leftValue) {
          JsUndefined() => null,
          final value => vm.toNumber(value).toDouble(),
        },
        top: switch (top) {
          JsUndefined() => null,
          final value => vm.toNumber(value).toDouble(),
        },
        smooth: ctx.scrollsSmoothly(behavior, node),
      );
      return ctx.scrollDone();
    });
    vm.method(proto, 'scrollBy', (thisValue, args) {
      final first = argAt(args, 0);
      final dx = switch (first) {
        final JsObject options => vm.toNumber(vm.getProp(options, 'left')),
        _ => vm.toNumber(first),
      };
      final dy = switch (first) {
        final JsObject options => vm.toNumber(vm.getProp(options, 'top')),
        _ => vm.toNumber(argAt(args, 1)),
      };
      final node = _self(thisValue);
      final behavior = switch (first) {
        final JsObject options => vm.getProp(options, 'behavior'),
        _ => undefined,
      };
      final deltaX = switch (dx.isNaN) {
        true => 0.0,
        false => dx.toDouble(),
      };
      final deltaY = switch (dy.isNaN) {
        true => 0.0,
        false => dy.toDouble(),
      };
      if (scrollsViewport(node)) {
        if (deltaX != 0) {
          ctx.environment.scrollAcrossTo(ctx.environment.scrollX + deltaX);
        }
        ctx.environment.scrollTo(
          ctx.environment.scrollY + deltaY,
          smooth: ctx.scrollsSmoothly(behavior, -1),
        );
        return ctx.scrollDone();
      }
      final current = ctx.environment.elementScroll(node);
      ctx.environment.scrollElementTo(
        node,
        left: (current?.left ?? 0) + deltaX,
        top: (current?.top ?? 0) + deltaY,
        smooth: ctx.scrollsSmoothly(behavior, node),
      );
      return ctx.scrollDone();
    });
    proto.put('scroll', proto.lookup('scrollTo'));
  }

  // ───────────── Text and comments ─────────────

  void _textMembers(JsObject proto) {
    for (final name in const ['data', 'wholeText']) {
      vm.accessor(
        proto,
        name,
        (thisValue, _) => _textContent(_self(thisValue)),
        (thisValue, args) {
          _setText(_self(thisValue), _string(args, 0));
          return undefined;
        },
      );
    }
    vm.accessor(
      proto,
      'length',
      (thisValue, _) => _textContent(_self(thisValue)).length,
    );
    vm.method(proto, 'remove', (thisValue, _) {
      final node = _self(thisValue);
      if (arena.parentIdx[node] == DocumentArena.noNode) return undefined;
      _unlinkChild(node);
      _noteMutation(node);
      return undefined;
    });
  }

  // ───────────── Document ─────────────

  /// `document.body = value`, as HTML sets it: a body element replaces the
  /// body there is, or is appended to the root element when there is none.
  void _setBody(int document, int value) {
    final tag = arena.tagAtom[value];
    final isBody = tag == Atoms.body || tag == arena.atoms.intern('frameset');
    if (!isBody) {
      vm.throwError(
        'HierarchyRequestError',
        'The new body element is of type '
            "'${arena.atoms.resolve(tag).toUpperCase()}'. It must be either "
            "a 'BODY' or 'FRAMESET' element.",
      );
    }
    final current = ctx.body(document);
    if (current == value) return;
    if (current != DocumentArena.noNode) {
      _insertBefore(arena.parentIdx[current], value, current);
      arena.detach(current);
      _noteMutation(current);
      return;
    }
    final root = ctx.documentElement(document);
    if (root == DocumentArena.noNode) {
      vm.throwError('HierarchyRequestError', 'The document has no root.');
    }
    _append(root, value);
  }

  void _documentMembers(JsObject proto) {
    vm.accessor(
      proto,
      'documentElement',
      (thisValue, _) => ctx.wrap(ctx.documentElement(_self(thisValue))),
    );
    vm.accessor(
      proto,
      'body',
      (thisValue, _) => ctx.wrap(ctx.body(_self(thisValue))),
      (thisValue, args) {
        _setBody(_self(thisValue), ctx.requireNode(argAt(args, 0)));
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'head',
      (thisValue, _) => ctx.wrap(ctx.head(_self(thisValue))),
    );
    vm.accessor(
      proto,
      'title',
      (thisValue, _) {
        for (final node in ctx.elementsUnder(_self(thisValue))) {
          if (arena.tagAtom[node] == Atoms.title) {
            return arena
                .textContent(node)
                .replaceAll(RegExp(r'[ \t\n\f\r]+'), ' ')
                .trim();
          }
        }
        return '';
      },
      (thisValue, args) {
        final root = _self(thisValue);
        var title = DocumentArena.noNode;
        for (final node in ctx.elementsUnder(root)) {
          if (arena.tagAtom[node] == Atoms.title) {
            title = node;
            break;
          }
        }
        if (title == DocumentArena.noNode) {
          final head = ctx.head(root);
          if (head == DocumentArena.noNode) return undefined;
          title = arena.createElement(Atoms.title);
          arena.appendChild(head, title);
        }
        _setText(title, _string(args, 0));
        if (root == 0) ctx.onTitleChanged?.call(_string(args, 0));
        return undefined;
      },
    );
    vm.accessor(proto, 'readyState', (_, _) => ctx.readyState);
    vm.accessor(
      proto,
      'activeElement',
      (_, _) => ctx.wrap(switch (ctx.activeElement?.call()) {
        final int node when node != DocumentArena.noNode => switch (arena.shadow
            .retarget(node, 0)) {
          DocumentArena.noNode => ctx.body(),
          final visible => visible,
        },
        _ => ctx.body(),
      }),
    );
    vm.accessor(
      proto,
      'cookie',
      (_, _) => ctx.cookies?.read() ?? '',
      (_, args) {
        ctx.cookies?.write(_string(args, 0));
        return undefined;
      },
    );
    vm.accessor(proto, 'URL', (_, _) => ctx.baseUrl);
    vm.accessor(proto, 'documentURI', (_, _) => ctx.baseUrl);
    vm.accessor(
      proto,
      'forms',
      (_, _) => ctx.htmlCollection(
        () => [
          for (final node in ctx.elementsUnder(0))
            if (arena.tagAtom[node] == Atoms.form) node,
        ],
      ),
    );
    vm.accessor(
      proto,
      'scrollingElement',
      (_, _) => switch (ctx.quirks) {
        true => ctx.wrap(ctx.body()),
        false => ctx.wrap(ctx.documentElement()),
      },
    );
    vm.accessor(proto, 'defaultView', (_, _) => vm.globalObject);
    vm.method(proto, 'hasFocus', (_, _) => true);
    vm.method1(proto, 'getElementById', (thisValue, first) {
      final root = _self(thisValue);
      final id = vm.toStringValue(first);
      final atom = arena.atoms.lookup(id);
      if (atom < 0) return null;
      final node = arena.elementById(atom);
      if (node == DocumentArena.noNode) return null;
      if (arena.isInside(node, root)) return ctx.wrap(node);
      // The index remembers the last element given this id, which may live
      // in another document or be detached; look in this tree instead.
      for (final candidate in ctx.elementsUnder(root)) {
        if (arena.idAtom[candidate] == atom) return ctx.wrap(candidate);
      }
      return null;
    }, arity: 1);
    vm.method1(proto, 'createElement', (_, first) {
      final name = vm.toStringValue(first).toLowerCase();
      if (!_validName.hasMatch(name)) {
        vm.throwDomError(
          'InvalidCharacterError',
          "Failed to execute 'createElement' on 'Document': The tag name "
              "provided ('${vm.toStringValue(first)}') is not a valid name.",
        );
      }
      final tag = arena.atoms.intern(name);
      if (ctx.createCustom(tag) case final custom?) return custom;
      final node = ctx.createDetachedElement(tag);
      if (tag == Atoms.script) ctx.forcedAsyncScripts.add(node);
      return ctx.wrap(node);
    }, arity: 1);
    vm.method(proto, 'createElementNS', (_, args) {
      final name = _string(args, 1).toLowerCase();
      return ctx.wrap(ctx.createDetachedElement(arena.atoms.intern(name)));
    }, arity: 2);
    vm.method1(
      proto,
      'createTextNode',
      (_, first) => ctx.wrap(ctx.createDetachedText(vm.toStringValue(first))),
      arity: 1,
    );
    vm.method1(
      proto,
      'createComment',
      (_, first) =>
          ctx.wrap(ctx.createDetachedComment(vm.toStringValue(first))),
      arity: 1,
    );
    _implementation(proto);
    vm.method(
      proto,
      'createDocumentFragment',
      (_, _) => ctx.wrap(ctx.createDetachedElement(_fragmentAtom)),
    );
    vm.fillOnFirstUse([proto], () {
      for (final name in const [
        'querySelector',
        'querySelectorAll',
        'getElementsByTagName',
        'getElementsByTagNameNS',
        'getElementsByClassName',
        'append',
        'prepend',
        'replaceChildren',
      ]) {
        proto.put(name, ctx.elementProto.lookup(name));
      }
    });
    _parentNodeMembers(proto);
    vm.method2(proto, 'elementFromPoint', (_, first, second) {
      // What a script changed is laid out before it is asked what is there.
      ctx.environment.ensureLayout();
      final node = ctx.hitTest?.call(
        vm.toNumber(first).toDouble(),
        vm.toNumber(second).toDouble(),
      );
      if (node == null || node == DocumentArena.noNode) return null;
      return ctx.wrap(node);
    }, arity: 2);
    vm.method1(
      proto,
      'createEvent',
      (_, first) => ctx.createEvent?.call(vm.toStringValue(first)),
      arity: 1,
    );
    vm.method(proto, 'execCommand', (_, _) => false);
    vm.method(proto, 'write', (_, _) => undefined);
    vm.method(proto, 'close', (_, _) => undefined);
  }

  /// A new document for `document.implementation` and `DOMParser`: a detached
  /// `#document` node with `html`, `head` and `body` in the shared arena.
  int _newDocument(String? title) {
    final root = arena.createElement(Atoms.document);
    final html = arena.createElement(Atoms.html);
    final head = arena.createElement(Atoms.head);
    arena
      ..appendChild(root, html)
      ..appendChild(html, head);
    if (title != null) {
      final element = arena.createElement(Atoms.title);
      arena.appendChild(head, element);
      if (title.isNotEmpty) {
        arena.appendChild(element, arena.createTextNode(title));
      }
    }
    arena.appendChild(html, arena.createElement(Atoms.body));
    return root;
  }

  void _implementation(JsObject documentProto) {
    final implementationProto = JsObject(vm.objectProto)
      ..hidesFromEnumeration = true;
    vm.defineConstructor(
      'DOMImplementation',
      implementationProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    final implementation = JsObject(implementationProto);
    vm.method1(implementationProto, 'createHTMLDocument', (_, first) {
      final title = switch (first) {
        final value when identical(value, undefined) => null,
        final value => vm.toStringValue(value),
      };
      return ctx.wrap(_newDocument(title));
    });
    vm.method(implementationProto, 'createDocument', (_, _) {
      return ctx.wrap(arena.createElement(Atoms.document));
    });
    vm.method(implementationProto, 'hasFeature', (_, _) => true);
    vm.accessor(documentProto, 'implementation', (_, _) => implementation);

    final parserProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'DOMParser',
      parserProto,
      (_, _) => vm.throwError('TypeError', "Please use the 'new' operator."),
      (_, target) => JsObject(vm.prototypeFor(target, parserProto)),
    );
    vm.method2(parserProto, 'parseFromString', (_, first, second) {
      final text = vm.toStringValue(first);
      final type = vm.toStringValue(second);
      final root = _newDocument(null);
      switch (type) {
        case 'text/html':
          final html = ctx.documentElement(root);
          arena.clearChildren(html);
          final fresh = ctx.parser.parse(StringSourceText(text));
          ctx.adoptTemplates(fresh.root);
          for (final child in _children(fresh.root)) {
            arena.appendChild(root, child);
          }
          arena.detach(html);
        case 'application/xml' || 'text/xml':
          arena.clearChildren(root);
          if (!XmlTreeBuilder(ctx, text).buildInto(root)) {
            arena.clearChildren(root);
            arena.appendChild(
              root,
              arena.createElement(arena.atoms.intern('parsererror')),
            );
          }
        default:
          final element = arena.createElement(
            arena.atoms.intern('parsererror'),
          );
          arena.clearChildren(root);
          _setInnerHtml(root, text);
          if (_children(root).isEmpty) arena.appendChild(root, element);
      }
      return ctx.wrap(root);
    }, arity: 2);
  }
}
