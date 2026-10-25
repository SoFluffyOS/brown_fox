import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/collections.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// An `Attr`: one attribute of an element, or a free-standing one made by
/// `document.createAttribute`.
final class JsAttr extends JsObject {
  JsAttr(super.proto, this.node, this.name, [this.value = '']);

  int node;
  final String name;

  /// The value while the attribute belongs to no element.
  String value;

  @override
  String get className => 'Attr';
}

/// A `NamedNodeMap` of an element's attributes, computed on each read.
final class JsAttributeMap extends JsObject {
  JsAttributeMap(super.proto, this.owner, this.attributes) {
    propShape = Shape.exotic;
  }

  final int owner;
  final List<Object?> Function() attributes;

  @override
  String get className => 'NamedNodeMap';

  static int _index(String key) {
    if (key.isEmpty || key.length > 9) return -1;
    final first = key.codeUnitAt(0);
    if (first < 0x30 || first > 0x39 || (first == 0x30 && key.length > 1)) {
      return -1;
    }
    return int.tryParse(key) ?? -1;
  }

  @override
  Object? lookup(String key) {
    final index = _index(key);
    if (index >= 0) {
      final list = attributes();
      if (index < list.length) return list[index];
      return undefined;
    }
    if (key == 'length') return attributes().length;
    final own = super.lookup(key);
    if (!identical(own, missing)) return own;
    for (final item in attributes()) {
      if (item is JsAttr && item.name == key) return item;
    }
    return missing;
  }

  @override
  bool hasOwn(String key) {
    final index = _index(key);
    if (index >= 0) return index < attributes().length;
    return key == 'length' || super.hasOwn(key);
  }

  @override
  List<String> ownKeys() => [
    for (var index = 0; index < attributes().length; index++) '$index',
  ];
}

/// `document` properties and `Node` and `Element` members that pages rely on
/// but that are not part of the core tree operations.
final class DocumentExtras {
  DocumentExtras(this.ctx);

  final DomContext ctx;

  late final JsObject attrProto;
  late final JsObject attributeMapProto;
  late final JsObject doctypeProto;

  Interpreter get vm => ctx.vm;
  DocumentArena get arena => ctx.arena;

  int _self(Object? value) {
    final node = ctx.unwrap(value);
    if (node == DocumentArena.noNode) {
      vm.throwError('TypeError', 'Illegal invocation');
    }
    return node;
  }

  String _string(List<Object?> args, int index) =>
      vm.toStringValue(argAt(args, index));

  void install() {
    attrProto = JsObject(ctx.nodeProto)..hidesFromEnumeration = true;
    attributeMapProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    doctypeProto = JsObject(ctx.nodeProto)..hidesFromEnumeration = true;
    _installAttr();
    _installDoctype();
    _installCharacterData();
    _installConstructors();
    _installDocument(ctx.documentProto);
    _installNode(ctx.elementProto);
  }

  // ───────────── Attr ─────────────

  JsAttr attrOf(int node, String name) {
    final attr = JsAttr(attrProto, node, name);
    return attr;
  }

  String _attrValue(JsAttr attr) {
    if (attr.node == DocumentArena.noNode) return attr.value;
    return arena.attribute(attr.node, arena.atoms.intern(attr.name)) ?? '';
  }

  void _installAttr() {
    JsAttr self(Object? value) {
      if (value is JsAttr) return value;
      vm.throwError('TypeError', 'Illegal invocation');
    }

    vm.defineConstructor(
      'Attr',
      attrProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    vm.fillOnFirstUse([attrProto], () {
      vm.accessor(attrProto, 'name', (thisValue, _) => self(thisValue).name);
      vm.accessor(
        attrProto,
        'localName',
        (thisValue, _) => self(thisValue).name,
      );
      vm.accessor(
        attrProto,
        'nodeName',
        (thisValue, _) => self(thisValue).name,
      );
      vm.accessor(attrProto, 'nodeType', (_, _) => 2);
      vm.accessor(attrProto, 'specified', (_, _) => true);
      vm.accessor(attrProto, 'namespaceURI', (_, _) => null);
      vm.accessor(attrProto, 'prefix', (_, _) => null);
      for (final name in const ['value', 'nodeValue', 'textContent']) {
        vm.accessor(
          attrProto,
          name,
          (thisValue, _) => _attrValue(self(thisValue)),
          (thisValue, args) {
            final attr = self(thisValue);
            final text = vm.toStringValue(argAt(args, 0));
            if (attr.node == DocumentArena.noNode) {
              attr.value = text;
            } else {
              vm.call2(
                vm.getProp(ctx.wrap(attr.node), 'setAttribute') as JsFunction,
                ctx.wrap(attr.node),
                attr.name,
                text,
              );
            }
            return undefined;
          },
        );
      }
      vm.accessor(attrProto, 'ownerElement', (thisValue, _) {
        final attr = self(thisValue);
        if (attr.node == DocumentArena.noNode) return null;
        return ctx.wrap(attr.node);
      });
      vm.accessor(
        attrProto,
        'isId',
        (thisValue, _) => self(thisValue).name == 'id',
      );
    });
  }

  List<Object?> _attributesOf(int node) {
    final out = <Object?>[];
    var slot = arena.firstAttr[node];
    while (slot != DocumentArena.noNode) {
      out.add(attrOf(node, arena.atoms.resolve(arena.attrName[slot])));
      slot = arena.attrNext[slot];
    }
    return out;
  }

  // ───────────── CharacterData, constructors ─────────────

  void _installCharacterData() {
    final proto = ctx.characterDataProto;
    vm.fillOnFirstUse([proto], () {
      String data(Object? thisValue) =>
          vm.toStringValue(vm.getProp(thisValue, 'data'));
      void set(Object? thisValue, String text) =>
          vm.setProp(thisValue, 'data', text);
      int offset(List<Object?> args, int index, String text) {
        final value = vm.toNumber(argAt(args, index)).toInt();
        if (value < 0 || value > text.length) {
          vm.throwError(
            'IndexSizeError',
            'The offset $value is larger than the node\'s length (${text.length}).',
          );
        }
        return value;
      }

      vm.method(proto, 'substringData', (thisValue, args) {
        final text = data(thisValue);
        final start = offset(args, 0, text);
        final count = vm.toNumber(argAt(args, 1)).toInt();
        return text.substring(start, (start + count).clamp(start, text.length));
      }, arity: 2);
      vm.method1(proto, 'appendData', (thisValue, first) {
        set(thisValue, data(thisValue) + vm.toStringValue(first));
        return undefined;
      }, arity: 1);
      vm.method(proto, 'insertData', (thisValue, args) {
        final text = data(thisValue);
        final at = offset(args, 0, text);
        set(
          thisValue,
          text.substring(0, at) + _string(args, 1) + text.substring(at),
        );
        return undefined;
      }, arity: 2);
      vm.method(proto, 'deleteData', (thisValue, args) {
        final text = data(thisValue);
        final start = offset(args, 0, text);
        final end = (start + vm.toNumber(argAt(args, 1)).toInt()).clamp(
          start,
          text.length,
        );
        set(thisValue, text.substring(0, start) + text.substring(end));
        return undefined;
      }, arity: 2);
      vm.method(proto, 'replaceData', (thisValue, args) {
        final text = data(thisValue);
        final start = offset(args, 0, text);
        final end = (start + vm.toNumber(argAt(args, 1)).toInt()).clamp(
          start,
          text.length,
        );
        set(
          thisValue,
          text.substring(0, start) + _string(args, 2) + text.substring(end),
        );
        return undefined;
      }, arity: 3);
      vm.method(proto, 'splitText', (thisValue, args) {
        final node = _self(thisValue);
        final text = data(thisValue);
        final at = offset(args, 0, text);
        set(thisValue, text.substring(0, at));
        final created = ctx.wrap(arena.createTextNode(text.substring(at)));
        final parent = arena.parentIdx[node];
        if (parent != DocumentArena.noNode) {
          final insert = vm.getProp(ctx.wrap(parent), 'insertBefore');
          final next = arena.nextSiblingIdx[node];
          if (insert is JsFunction) {
            vm.call2(insert, ctx.wrap(parent), created, switch (next) {
              DocumentArena.noNode => null,
              final sibling => ctx.wrap(sibling),
            });
          }
        }
        return created;
      }, arity: 1);
      for (final name in const [
        'previousElementSibling',
        'nextElementSibling',
      ]) {
        final base = ctx.elementProto.lookup(name);
        if (base is Accessor) proto.put(name, base);
      }
    });
  }

  void _installConstructors() {
    vm.defineConstructor(
      'Text',
      ctx.textProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'Text': Please use the 'new' operator.",
      ),
      (args, _) => ctx.wrap(
        arena.createTextNode(switch (argAt(args, 0)) {
          final value when identical(value, undefined) => '',
          final value => vm.toStringValue(value),
        }),
      ),
    );
    vm.defineConstructor(
      'Comment',
      ctx.commentProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'Comment': Please use the 'new' operator.",
      ),
      (args, _) => ctx.wrap(
        arena.createComment(switch (argAt(args, 0)) {
          final value when identical(value, undefined) => '',
          final value => vm.toStringValue(value),
        }),
      ),
    );
    final fragmentAtom = arena.atoms.intern('#fragment');
    ctx.fragmentProto = JsObject(ctx.elementProto)..hidesFromEnumeration = true;
    ctx.tagProtos[fragmentAtom] = ctx.fragmentProto;
    vm.defineConstructor(
      'DocumentFragment',
      ctx.fragmentProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'DocumentFragment': Please use the 'new' operator.",
      ),
      (_, _) => ctx.wrap(arena.createElement(fragmentAtom)),
    );
    vm.accessor(ctx.fragmentProto, 'nodeType', (_, _) => 11);
    vm.accessor(ctx.fragmentProto, 'nodeName', (_, _) => '#document-fragment');
    vm.method1(ctx.fragmentProto, 'getElementById', (thisValue, first) {
      final id = arena.atoms.lookup(vm.toStringValue(first));
      if (id < 0) return null;
      for (final node in ctx.elementsUnder(_self(thisValue))) {
        if (arena.idAtom[node] == id) return ctx.wrap(node);
      }
      return null;
    }, arity: 1);
    vm.defineConstructor(
      'Audio',
      ctx.tagProtos[arena.atoms.intern('audio')] ?? ctx.htmlElementProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'Audio': Please use the 'new' operator.",
      ),
      (args, _) {
        final audio = arena.createElement(arena.atoms.intern('audio'));
        arena.setAttribute(audio, arena.atoms.intern('preload'), 'auto');
        if (args.isNotEmpty && !identical(args[0], undefined)) {
          arena.setAttribute(audio, Atoms.srcAttr, vm.toStringValue(args[0]));
        }
        return ctx.wrap(audio);
      },
    );
    // The constructor above replaced `constructor` on shared prototypes.
    ctx.tagProtos[arena.atoms.intern('audio')]?.put(
      'constructor',
      vm.globalObject.lookup('HTMLAudioElement'),
    );
  }

  // ───────────── DocumentType ─────────────

  void _installDoctype() {
    vm.defineConstructor(
      'DocumentType',
      doctypeProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    ctx.tagProtos[Atoms.doctype] = doctypeProto;
    vm.fillOnFirstUse([doctypeProto], () {
      String name(Object? thisValue) {
        final raw = arena.rawText(_self(thisValue));
        return RegExp(
              r'<!doctype\s+([^\s>]+)',
              caseSensitive: false,
            ).firstMatch(raw)?.group(1) ??
            'html';
      }

      vm.accessor(doctypeProto, 'name', (thisValue, _) => name(thisValue));
      vm.accessor(doctypeProto, 'nodeName', (thisValue, _) => name(thisValue));
      vm.accessor(doctypeProto, 'publicId', (thisValue, _) {
        final raw = arena.rawText(_self(thisValue));
        return RegExp(
              r'public\s+"([^"]*)"',
              caseSensitive: false,
            ).firstMatch(raw)?.group(1) ??
            '';
      });
      vm.accessor(doctypeProto, 'systemId', (thisValue, _) {
        final raw = arena.rawText(_self(thisValue));
        return RegExp(r'"[^"]*"\s+"([^"]*)"').firstMatch(raw)?.group(1) ?? '';
      });
    });
  }

  // ───────────── document ─────────────

  List<int> _select(bool Function(int node) test) => [
    for (final node in ctx.elementsUnder(0))
      if (test(node)) node,
  ];

  JsNodeCollection _collect(bool Function(int node) test) =>
      ctx.htmlCollection(() => _select(test));

  void _installDocument(JsObject proto) {
    vm.accessor(
      proto,
      'currentScript',
      (_, _) => switch (ctx.currentScript) {
        DocumentArena.noNode => null,
        final node => ctx.wrap(node),
      },
    );
    vm.accessor(
      proto,
      'visibilityState',
      (_, _) => switch (ctx.visible) {
        true => 'visible',
        false => 'hidden',
      },
    );
    vm.accessor(proto, 'hidden', (_, _) => !ctx.visible);
    vm.accessor(
      proto,
      'webkitVisibilityState',
      (_, _) => switch (ctx.visible) {
        true => 'visible',
        false => 'hidden',
      },
    );
    vm.accessor(proto, 'webkitHidden', (_, _) => !ctx.visible);
    vm.accessor(proto, 'referrer', (_, _) => '');
    vm.accessor(
      proto,
      'compatMode',
      (_, _) => switch (ctx.quirks) {
        true => 'BackCompat',
        false => 'CSS1Compat',
      },
    );
    for (final name in const ['characterSet', 'charset', 'inputEncoding']) {
      vm.accessor(proto, name, (_, _) => 'UTF-8');
    }
    vm.accessor(proto, 'contentType', (_, _) => 'text/html');
    vm.accessor(
      proto,
      'domain',
      (_, _) => Uri.tryParse(ctx.baseUrl)?.host ?? '',
    );
    vm.accessor(proto, 'lastModified', (_, _) {
      final now = DateTime.now();
      String two(int value) => '$value'.padLeft(2, '0');
      return '${two(now.month)}/${two(now.day)}/${now.year} ${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
    });
    vm.accessor(
      proto,
      'dir',
      (_, _) => '',
      (_, _) => undefined,
    );
    vm.accessor(proto, 'designMode', (_, _) => 'off', (_, _) => undefined);
    vm.accessor(proto, 'doctype', (_, _) {
      var child = arena.firstChildIdx[0];
      while (child != DocumentArena.noNode) {
        if (arena.tagAtom[child] == Atoms.doctype) return ctx.wrap(child);
        child = arena.nextSiblingIdx[child];
      }
      return null;
    });
    vm.accessor(
      proto,
      'scripts',
      (_, _) => _collect((node) => arena.tagAtom[node] == Atoms.script),
    );
    vm.accessor(
      proto,
      'images',
      (_, _) => _collect((node) => arena.tagAtom[node] == Atoms.img),
    );
    vm.accessor(
      proto,
      'links',
      (_, _) => _collect((node) {
        final tag = arena.tagAtom[node];
        final name = arena.atoms.resolve(tag);
        return (tag == Atoms.a || name == 'area') &&
            arena.hasAttribute(node, Atoms.hrefAttr);
      }),
    );
    vm.accessor(
      proto,
      'anchors',
      (_, _) => _collect(
        (node) =>
            arena.tagAtom[node] == Atoms.a &&
            arena.hasAttribute(node, Atoms.name),
      ),
    );
    vm.accessor(
      proto,
      'embeds',
      (_, _) => _collect(
        (node) => arena.atoms.resolve(arena.tagAtom[node]) == 'embed',
      ),
    );
    vm.accessor(proto, 'plugins', (_, _) => vm.newArray([]));
    vm.accessor(proto, 'all', (_, _) => _collect((_) => true));
    vm.method1(proto, 'getElementsByName', (_, first) {
      final name = vm.toStringValue(first);
      return ctx.liveNodeList(() {
        final atom = arena.atoms.lookup('name');
        return _select(
          (node) => atom >= 0 && arena.attribute(node, atom) == name,
        );
      });
    }, arity: 1);
    vm.method2(proto, 'elementsFromPoint', (_, first, second) {
      final node = ctx.hitTest?.call(
        vm.toNumber(first).toDouble(),
        vm.toNumber(second).toDouble(),
      );
      final out = <int>[];
      var cursor = node ?? DocumentArena.noNode;
      while (cursor != DocumentArena.noNode && cursor != 0) {
        out.add(cursor);
        cursor = arena.parentIdx[cursor];
      }
      return ctx.arrayOfNodes(out);
    }, arity: 2);
    vm.method2(proto, 'importNode', (_, first, second) {
      final node = ctx.requireNode(first);
      final clone = vm.getProp(ctx.wrap(node), 'cloneNode');
      if (clone is! JsFunction) return ctx.wrap(node);
      return vm.call1(clone, ctx.wrap(node), vm.toBoolean(second));
    }, arity: 1);
    vm.method1(proto, 'adoptNode', (_, first) {
      final node = ctx.requireNode(first);
      if (arena.parentIdx[node] != DocumentArena.noNode) arena.detach(node);
      return ctx.wrap(node);
    }, arity: 1);
    vm.method1(
      proto,
      'createAttribute',
      (_, first) => JsAttr(
        attrProto,
        DocumentArena.noNode,
        vm.toStringValue(first).toLowerCase(),
      ),
      arity: 1,
    );
    vm.method(
      proto,
      'createAttributeNS',
      (_, args) => JsAttr(
        attrProto,
        DocumentArena.noNode,
        _string(args, 1).toLowerCase(),
      ),
      arity: 2,
    );
    vm.method1(
      proto,
      'createCDATASection',
      (_, first) => ctx.wrap(arena.createTextNode(vm.toStringValue(first))),
      arity: 1,
    );
    vm.method2(
      proto,
      'createProcessingInstruction',
      (_, first, second) => ctx.wrap(
        arena.createComment(
          '${vm.toStringValue(first)} ${vm.toStringValue(second)}',
        ),
      ),
      arity: 2,
    );
    vm.accessor(proto, 'fullscreenElement', (_, _) => null);
    vm.accessor(proto, 'webkitFullscreenElement', (_, _) => null);
    vm.accessor(proto, 'fullscreenEnabled', (_, _) => false);
    vm.accessor(proto, 'pictureInPictureEnabled', (_, _) => false);
    vm.accessor(proto, 'pictureInPictureElement', (_, _) => null);
    vm.accessor(proto, 'pointerLockElement', (_, _) => null);
    vm.accessor(proto, 'prerendering', (_, _) => false);
    vm.method(
      proto,
      'exitFullscreen',
      (_, _) => vm.promiseResolveValue(undefined),
    );
    vm.method(proto, 'exitPointerLock', (_, _) => undefined);
    vm.method(proto, 'queryCommandSupported', (_, _) => false);
    vm.method(proto, 'queryCommandEnabled', (_, _) => false);
    vm.method(proto, 'queryCommandState', (_, _) => false);
    vm.method(proto, 'queryCommandValue', (_, _) => '');
    vm.method(proto, 'writeln', (_, _) => undefined);
    vm.method(proto, 'open', (thisValue, _) => thisValue);
    vm.method(proto, 'releaseCapture', (_, _) => undefined);
  }

  // ───────────── Node and Element ─────────────

  void _installNode(JsObject element) {
    final node = ctx.nodeProto;
    vm.accessor(node, 'baseURI', (_, _) => ctx.baseUrl);
    vm.method1(node, 'getRootNode', (thisValue, first) {
      final options = first;
      final composed =
          options is JsObject && vm.toBoolean(vm.getProp(options, 'composed'));
      var cursor = arena.shadow.scopeOf(_self(thisValue));
      // A composed root goes on through shadow hosts to the document.
      while (composed && arena.shadow.isRoot(cursor)) {
        cursor = arena.shadow.scopeOf(arena.shadow.hostOf(cursor));
      }
      return ctx.wrap(cursor);
    });
    vm.method1(node, 'isEqualNode', (thisValue, first) {
      final other = ctx.unwrap(first);
      if (other == DocumentArena.noNode) return false;
      return _equal(_self(thisValue), other);
    }, arity: 1);
    vm.method(node, 'lookupNamespaceURI', (_, _) => null, arity: 1);
    vm.method(node, 'lookupPrefix', (_, _) => null, arity: 1);
    vm.method(node, 'isDefaultNamespace', (_, _) => false, arity: 1);
    vm.accessor(node, 'prefix', (_, _) => null);
    vm.accessor(element, 'namespaceURI', (thisValue, _) {
      final id = _self(thisValue);
      if (!arena.isElement(id)) return null;
      return switch (ctx.isSvg(id)) {
        true => 'http://www.w3.org/2000/svg',
        false => 'http://www.w3.org/1999/xhtml',
      };
    });

    vm.accessor(element, 'attributes', (thisValue, _) {
      final id = _self(thisValue);
      return JsAttributeMap(attributeMapProto, id, () => _attributesOf(id));
    });
    vm.defineConstructor(
      'NamedNodeMap',
      attributeMapProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    JsAttributeMap map(Object? value) {
      if (value is JsAttributeMap) return value;
      vm.throwError('TypeError', 'Illegal invocation');
    }

    vm.method1(attributeMapProto, 'item', (thisValue, first) {
      final list = map(thisValue).attributes();
      final index = vm.toNumber(first).toInt();
      if (index < 0 || index >= list.length) return null;
      return list[index];
    }, arity: 1);
    vm.method1(attributeMapProto, 'getNamedItem', (thisValue, first) {
      final name = vm.toStringValue(first).toLowerCase();
      for (final item in map(thisValue).attributes()) {
        if (item is JsAttr && item.name == name) return item;
      }
      return null;
    }, arity: 1);
    vm.method1(attributeMapProto, 'removeNamedItem', (thisValue, first) {
      final owner = map(thisValue).owner;
      final name = vm.toStringValue(first).toLowerCase();
      final attr = attrOf(owner, name);
      final value = _attrValue(attr);
      arena.removeAttribute(owner, arena.atoms.intern(name));
      ctx.changed();
      return JsAttr(attrProto, DocumentArena.noNode, name, value);
    }, arity: 1);
    vm.method1(attributeMapProto, 'setNamedItem', (thisValue, first) {
      final attr = first;
      if (attr is JsAttr) _attach(map(thisValue).owner, attr);
      return null;
    }, arity: 1);
    vm.method(
      attributeMapProto,
      '@@iterator',
      (thisValue, _) => vm.listIterator(map(thisValue).attributes()),
    );

    vm.method1(element, 'getAttributeNode', (thisValue, first) {
      final id = _self(thisValue);
      final name = vm.toStringValue(first).toLowerCase();
      final atom = arena.atoms.lookup(name);
      if (atom < 0 || !arena.hasAttribute(id, atom)) return null;
      return attrOf(id, name);
    }, arity: 1);
    vm.method(element, 'getAttributeNodeNS', (thisValue, args) {
      final id = _self(thisValue);
      final name = _string(args, 1).toLowerCase();
      final atom = arena.atoms.lookup(name);
      if (atom < 0 || !arena.hasAttribute(id, atom)) return null;
      return attrOf(id, name);
    }, arity: 2);
    vm.method1(element, 'setAttributeNode', (thisValue, first) {
      final attr = first;
      if (attr is! JsAttr) {
        vm.throwError(
          'TypeError',
          "Failed to execute 'setAttributeNode' on 'Element': parameter 1 is not of type 'Attr'.",
        );
      }
      _attach(_self(thisValue), attr);
      return null;
    }, arity: 1);
    vm.method1(element, 'removeAttributeNode', (thisValue, first) {
      final attr = first;
      if (attr is! JsAttr) {
        vm.throwError(
          'TypeError',
          "Failed to execute 'removeAttributeNode' on 'Element': parameter 1 is not of type 'Attr'.",
        );
      }
      final id = _self(thisValue);
      final value = _attrValue(attr);
      arena.removeAttribute(id, arena.atoms.intern(attr.name));
      ctx.changed();
      return JsAttr(attrProto, DocumentArena.noNode, attr.name, value);
    }, arity: 1);
    // A namespaced attribute keeps its qualified name (`xlink:href`); the
    // namespace methods find it by local name.
    int namespaced(int node, Object? namespace, String localName) {
      final wantsPrefix = namespace != null && !identical(namespace, undefined);
      var slot = arena.firstAttr[node];
      while (slot != DocumentArena.noNode) {
        final name = arena.atoms.resolve(arena.attrName[slot]);
        final colon = name.indexOf(':');
        final local = switch (colon < 0) {
          true => name,
          false => name.substring(colon + 1),
        };
        final prefixed = colon >= 0;
        if (local == localName && prefixed == wantsPrefix) {
          return arena.attrName[slot];
        }
        slot = arena.attrNext[slot];
      }
      if (!wantsPrefix) return -1;
      return arena.atoms.lookup(localName);
    }

    vm.method(element, 'hasAttributeNS', (thisValue, args) {
      final node = _self(thisValue);
      final atom = namespaced(node, argAt(args, 0), _string(args, 1));
      return atom >= 0 && arena.hasAttribute(node, atom);
    }, arity: 2);
    vm.method(element, 'getAttributeNS', (thisValue, args) {
      final node = _self(thisValue);
      final atom = namespaced(node, argAt(args, 0), _string(args, 1));
      if (atom < 0) return null;
      return arena.attribute(node, atom);
    }, arity: 2);
    Object? callOn(Object? thisValue, String method, List<Object?> args) {
      final function = vm.getProp(thisValue, method);
      if (function is! JsFunction) return undefined;
      return vm.callFunction(function, thisValue, args);
    }

    vm.method(
      element,
      'setAttributeNS',
      (thisValue, args) =>
          callOn(thisValue, 'setAttribute', [_string(args, 1), argAt(args, 2)]),
      arity: 3,
    );
    vm.method(element, 'removeAttributeNS', (thisValue, args) {
      final node = _self(thisValue);
      final atom = namespaced(node, argAt(args, 0), _string(args, 1));
      if (atom < 0) return undefined;
      return callOn(thisValue, 'removeAttribute', [arena.atoms.resolve(atom)]);
    }, arity: 2);

    vm.accessor(element, 'shadowRoot', (_, _) => null);
    vm.accessor(element, 'clientTop', (_, _) => 0);
    vm.accessor(element, 'clientLeft', (_, _) => 0);
    vm.accessor(element, 'isContentEditable', (thisValue, _) {
      var cursor = _self(thisValue);
      final atom = arena.atoms.lookup('contenteditable');
      if (atom < 0) return false;
      while (cursor != DocumentArena.noNode && cursor != 0) {
        final value = arena.attribute(cursor, atom);
        if (value != null) {
          return value.isEmpty || value == 'true' || value == 'plaintext-only';
        }
        cursor = arena.parentIdx[cursor];
      }
      return false;
    });
    vm.method(element, 'checkVisibility', (thisValue, _) {
      final id = _self(thisValue);
      final style = ctx.styles?.styleOf(id);
      if (style != null && style.isDisplayNone) return false;
      ctx.environment.ensureLayout();
      return ctx.environment.boundingBox(id) != null;
    });
    vm.method(element, 'requestFullscreen', (_, _) {
      final promise = vm.newPromise();
      vm.rejectPromise(
        promise,
        vm.makeError('TypeError', 'Fullscreen is not supported'),
      );
      return promise;
    });
    for (final name in const [
      'setPointerCapture',
      'releasePointerCapture',
      'requestPointerLock',
      'showPopover',
      'hidePopover',
      'scrollIntoViewIfNeeded',
    ]) {
      vm.method(element, name, (_, _) => undefined);
    }
    vm.method(element, 'hasPointerCapture', (_, _) => false);
    vm.method(element, 'togglePopover', (_, _) => false);

    void reflect(String property, String attribute, {bool boolean = false}) {
      final atom = arena.atoms.intern(attribute);
      vm.accessor(
        element,
        property,
        (thisValue, _) {
          final id = _self(thisValue);
          if (boolean) return arena.hasAttribute(id, atom);
          return arena.attribute(id, atom) ??
              switch (property.startsWith('aria')) {
                true => null,
                false => '',
              };
        },
        (thisValue, args) {
          final id = _self(thisValue);
          final value = argAt(args, 0);
          if (boolean) {
            if (vm.toBoolean(value)) {
              arena.setAttribute(id, atom, '');
            } else {
              arena.removeAttribute(id, atom);
            }
          } else if (value == null) {
            arena.removeAttribute(id, atom);
          } else {
            arena.setAttribute(id, atom, vm.toStringValue(value));
          }
          ctx.changed();
          return undefined;
        },
      );
    }

    reflect('inert', 'inert', boolean: true);
    reflect('popover', 'popover');
    reflect('slot', 'slot');
    reflect('nonce', 'nonce');
    reflect('enterKeyHint', 'enterkeyhint');
    reflect('inputMode', 'inputmode');
    reflect('accessKey', 'accesskey');
    reflect('autocapitalize', 'autocapitalize');
    final spellcheck = arena.atoms.intern('spellcheck');
    vm.accessor(
      element,
      'spellcheck',
      (thisValue, _) {
        final value = arena.attribute(_self(thisValue), spellcheck);
        return value?.toLowerCase() != 'false';
      },
      (thisValue, args) {
        final on = vm.toBoolean(argAt(args, 0));
        arena.setAttribute(_self(thisValue), spellcheck, '$on');
        ctx.changed();
        return undefined;
      },
    );
    final editable = arena.atoms.intern('contenteditable');
    vm.accessor(
      element,
      'contentEditable',
      (thisValue, _) {
        final value = arena.attribute(_self(thisValue), editable);
        return switch (value?.toLowerCase()) {
          '' || 'true' => 'true',
          'false' => 'false',
          'plaintext-only' => 'plaintext-only',
          _ => 'inherit',
        };
      },
      (thisValue, args) {
        final node = _self(thisValue);
        final value = vm.toStringValue(argAt(args, 0));
        switch (value.toLowerCase()) {
          case 'true' || 'false' || 'plaintext-only':
            arena.setAttribute(node, editable, value.toLowerCase());
          case 'inherit':
            arena.removeAttribute(node, editable);
          default:
            vm.throwDomError(
              'SyntaxError',
              "Failed to set the 'contentEditable' property on 'HTMLElement': "
                  "The value provided ('$value') is not one of 'true', "
                  "'false', 'plaintext-only', or 'inherit'.",
            );
        }
        ctx.changed();
        return undefined;
      },
    );
    reflect('translate', 'translate');
    for (final aria in const [
      'ActiveDescendant',
      'Atomic',
      'AutoComplete',
      'Busy',
      'Checked',
      'ColCount',
      'ColIndex',
      'ColSpan',
      'Controls',
      'Current',
      'DescribedBy',
      'Description',
      'Details',
      'Disabled',
      'ErrorMessage',
      'Expanded',
      'FlowTo',
      'HasPopup',
      'Hidden',
      'Invalid',
      'KeyShortcuts',
      'Label',
      'LabelledBy',
      'Level',
      'Live',
      'Modal',
      'MultiLine',
      'MultiSelectable',
      'Orientation',
      'Owns',
      'Placeholder',
      'PosInSet',
      'Pressed',
      'ReadOnly',
      'Relevant',
      'Required',
      'RoleDescription',
      'RowCount',
      'RowIndex',
      'RowSpan',
      'Selected',
      'SetSize',
      'Sort',
      'ValueMax',
      'ValueMin',
      'ValueNow',
      'ValueText',
    ]) {
      reflect('aria$aria', 'aria-${aria.toLowerCase()}');
    }
  }

  void _attach(int node, JsAttr attr) {
    final text = _attrValue(attr);
    attr.node = node;
    arena.setAttribute(node, arena.atoms.intern(attr.name), text);
    ctx.changed();
  }

  bool _equal(int a, int b) {
    if (a == b) return true;
    if (arena.tagAtom[a] != arena.tagAtom[b]) return false;
    final tag = arena.tagAtom[a];
    if (tag == Atoms.text || tag == Atoms.comment) {
      return arena.textOf(a) == arena.textOf(b);
    }
    if (arena.isElement(a)) {
      final left = _attributesOf(a);
      final right = _attributesOf(b);
      if (left.length != right.length) return false;
      for (final item in left) {
        if (item is! JsAttr) return false;
        final other = arena.attribute(b, arena.atoms.intern(item.name));
        if (other != _attrValue(item)) return false;
      }
    }
    var x = arena.firstChildIdx[a];
    var y = arena.firstChildIdx[b];
    while (x != DocumentArena.noNode && y != DocumentArena.noNode) {
      if (!_equal(x, y)) return false;
      x = arena.nextSiblingIdx[x];
      y = arena.nextSiblingIdx[y];
    }
    return x == DocumentArena.noNode && y == DocumentArena.noNode;
  }
}
