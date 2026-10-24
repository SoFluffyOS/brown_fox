import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/index_deque.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A `NodeList` or `HTMLCollection`: element wrappers addressed by index.
///
/// A static list (`querySelectorAll`) holds its nodes. A live one keeps a
/// recipe that selects them and runs it again only after the document's tree
/// or attributes changed, so a `for` loop over `getElementsByTagName` stays
/// linear.
final class JsNodeCollection extends JsObject {
  JsNodeCollection(
    super.proto,
    this._ctx, {
    required this.isHtmlCollection,
    List<int> Function()? select,
    List<int> items = const [],
    this.attributeSensitive = true,
  }) : _select = select,
       _items = items {
    propShape = Shape.exotic;
  }

  final DomContext _ctx;
  final List<int> Function()? _select;
  final bool isHtmlCollection;

  /// Takes `list[index] = value`, which `HTMLOptionsCollection` allows.
  void Function(int index, Object? value)? indexSetter;

  /// Answers a name in place of [named], for `HTMLFormControlsCollection`,
  /// which hands out a `RadioNodeList` when several controls share it.
  /// Returns [missing] for no match.
  Object? Function(String name)? namedLookup;

  /// Whether an attribute change can alter the list. A node's children do
  /// not depend on attributes, so for them only the tree matters.
  final bool attributeSensitive;
  List<int> _items;
  int _structure = -1;
  int _attributes = -1;

  @override
  String get className => switch (isHtmlCollection) {
    true => 'HTMLCollection',
    false => 'NodeList',
  };

  /// Whether the stored nodes still match the document.
  bool get isCurrent {
    if (_select == null) return true;
    return _structure == _ctx.treeStamp &&
        (!attributeSensitive || _attributes == _ctx.arena.attributeVersion);
  }

  /// The node ids the list holds right now.
  List<int> get nodes {
    final select = _select;
    if (select == null) return _items;
    if (isCurrent) return _items;
    _items = select();
    _structure = _ctx.treeStamp;
    _attributes = _ctx.arena.attributeVersion;
    return _items;
  }

  /// The stored ids as a list that is cheap to change in place.
  IndexDeque get _editable => switch (_items) {
    final IndexDeque deque => deque,
    final plain => _items = IndexDeque.of(plain),
  };

  /// Adds [node] at [index] to a list that was current before the document
  /// changed by exactly that insertion, and makes it current again.
  void patchInsert(int index, int node) {
    _editable.insert(index, node);
    _structure = _ctx.treeStamp;
  }

  /// Drops position [index] from a list that was current before the document
  /// changed by exactly that removal, and makes it current again.
  void patchRemove(int index) {
    _editable.removeAt(index);
    _structure = _ctx.treeStamp;
  }

  /// Makes a list current again after a change that did not touch it.
  void keepCurrent() {
    _structure = _ctx.treeStamp;
  }

  /// The element whose `id` or `name` is [name], for `namedItem`.
  int named(String name) {
    final arena = _ctx.arena;
    final nameAtom = arena.atoms.lookup('name');
    for (final node in nodes) {
      if (!arena.isElement(node)) continue;
      final id = arena.attribute(node, Atoms.idAttr);
      if (id == name) return node;
      if (nameAtom >= 0 && arena.attribute(node, nameAtom) == name) return node;
    }
    return DocumentArena.noNode;
  }

  static int _indexOf(String key) {
    if (key.isEmpty || key.length > 9) return -1;
    final first = key.codeUnitAt(0);
    if (first == 0x30) return key.length == 1 ? 0 : -1;
    var value = 0;
    for (var position = 0; position < key.length; position++) {
      final unit = key.codeUnitAt(position);
      if (unit < 0x30 || unit > 0x39) return -1;
      value = value * 10 + (unit - 0x30);
    }
    return value;
  }

  @override
  Object? lookup(String key) {
    final index = _indexOf(key);
    if (index >= 0) {
      final list = nodes;
      if (index >= list.length) return missing;
      return _ctx.wrap(list[index]);
    }
    final found = super.lookup(key);
    if (!isHtmlCollection || !identical(found, missing)) return found;
    if (namedLookup case final lookupName?) return lookupName(key);
    final node = named(key);
    if (node == DocumentArena.noNode) return missing;
    return _ctx.wrap(node);
  }

  @override
  bool hasOwn(String key) {
    final index = _indexOf(key);
    if (index >= 0) return index < nodes.length;
    return super.hasOwn(key);
  }

  @override
  void put(String key, Object? value) {
    final index = _indexOf(key);
    if (index >= 0) {
      indexSetter?.call(index, value);
      return;
    }
    super.put(key, value);
  }

  @override
  bool delete(String key) {
    if (_indexOf(key) >= 0) return false;
    return super.delete(key);
  }

  @override
  List<String> ownKeys() => [
    for (var index = 0; index < nodes.length; index++) '$index',
    ...super.ownKeys(),
  ];
}

/// Installs `NodeList` and `HTMLCollection`.
final class CollectionApi {
  CollectionApi(this.ctx);

  final DomContext ctx;

  Interpreter get vm => ctx.vm;

  void install() {
    ctx.nodeListProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    ctx.htmlCollectionProto = JsObject(vm.objectProto)
      ..hidesFromEnumeration = true;
    for (final (name, proto) in [
      ('NodeList', ctx.nodeListProto),
      ('HTMLCollection', ctx.htmlCollectionProto),
    ]) {
      vm.defineConstructor(
        name,
        proto,
        (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
        (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      );
      proto.put('@@toStringTag', name);
      proto.nonEnumerable = {...?proto.nonEnumerable, '@@toStringTag'};
      _shared(proto);
    }
    _nodeListMembers(ctx.nodeListProto);
    vm.method(ctx.htmlCollectionProto, 'namedItem', (thisValue, args) {
      final node = _self(thisValue).named(vm.toStringValue(argAt(args, 0)));
      return ctx.wrap(node);
    }, arity: 1);
  }

  JsNodeCollection _self(Object? value) {
    if (value is JsNodeCollection) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  /// Members both lists have: `length`, `item` and the value iterator.
  void _shared(JsObject proto) {
    vm.accessor(
      proto,
      'length',
      (thisValue, _) => _self(thisValue).nodes.length,
    );
    vm.method(proto, 'item', (thisValue, args) {
      final list = _self(thisValue).nodes;
      final index = vm.toNumber(argAt(args, 0));
      if (index is! int || index < 0 || index >= list.length) return null;
      return ctx.wrap(list[index]);
    }, arity: 1);
    vm.method(
      proto,
      'values',
      (thisValue, _) => vm.listIterator(_wrapped(_self(thisValue))),
    );
    proto.put('@@iterator', proto.lookup('values'));
    proto.nonEnumerable = {...?proto.nonEnumerable, 'values', '@@iterator'};
  }

  List<Object?> _wrapped(JsNodeCollection list) => [
    for (final node in list.nodes) ctx.wrap(node),
  ];

  void _nodeListMembers(JsObject proto) {
    vm.method(proto, 'forEach', (thisValue, args) {
      final list = _self(thisValue);
      final callback = argAt(args, 0);
      if (callback is! JsFunction) {
        vm.throwError('TypeError', 'forEach callback is not a function');
      }
      for (var index = 0; index < list.nodes.length; index++) {
        vm.call3(
          callback,
          argAt(args, 1),
          ctx.wrap(list.nodes[index]),
          index,
          list,
        );
      }
      return undefined;
    }, arity: 1);
    vm.method(
      proto,
      'keys',
      (thisValue, _) => vm.listIterator([
        for (var index = 0; index < _self(thisValue).nodes.length; index++)
          index,
      ]),
    );
    vm.method(proto, 'entries', (thisValue, _) {
      final items = _wrapped(_self(thisValue));
      return vm.listIterator([
        for (var index = 0; index < items.length; index++)
          vm.newArray([index, items[index]]),
      ]);
    });
    proto.nonEnumerable = {
      ...?proto.nonEnumerable,
      'forEach',
      'keys',
      'entries',
    };
  }
}
