import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// The `Node.ELEMENT_NODE` family, and the constructor chain
/// (`Element.__proto__ === Node`) that lets every node class see them.
final class NodeConstants {
  NodeConstants(this.ctx);

  final DomContext ctx;

  static const Map<String, int> values = {
    'ELEMENT_NODE': 1,
    'ATTRIBUTE_NODE': 2,
    'TEXT_NODE': 3,
    'CDATA_SECTION_NODE': 4,
    'ENTITY_REFERENCE_NODE': 5,
    'ENTITY_NODE': 6,
    'PROCESSING_INSTRUCTION_NODE': 7,
    'COMMENT_NODE': 8,
    'DOCUMENT_NODE': 9,
    'DOCUMENT_TYPE_NODE': 10,
    'DOCUMENT_FRAGMENT_NODE': 11,
    'NOTATION_NODE': 12,
    'DOCUMENT_POSITION_DISCONNECTED': 1,
    'DOCUMENT_POSITION_PRECEDING': 2,
    'DOCUMENT_POSITION_FOLLOWING': 4,
    'DOCUMENT_POSITION_CONTAINS': 8,
    'DOCUMENT_POSITION_CONTAINED_BY': 16,
    'DOCUMENT_POSITION_IMPLEMENTATION_SPECIFIC': 32,
  };

  /// Run once every node class is defined.
  void install() {
    final global = ctx.vm.globalObject;
    final nodeProto = ctx.nodeProto;
    final nodeConstructor = global.lookup('Node');
    if (nodeConstructor is! JsObject) return;
    values.forEach((name, value) {
      nodeConstructor.put(name, value);
      nodeProto.put(name, value);
    });
    nodeConstructor.nonEnumerable = {
      ...?nodeConstructor.nonEnumerable,
      ...values.keys,
    };
    nodeProto.nonEnumerable = {...?nodeProto.nonEnumerable, ...values.keys};
    for (final name in global.rawKeys.toList()) {
      final first = switch (name.isEmpty) {
        true => 0,
        false => name.codeUnitAt(0),
      };
      final isInterfaceName = first >= 0x41 && first <= 0x5a;
      if (!isInterfaceName) continue;
      final function = global.lookup(name);
      if (function is! JsFunction || identical(function, nodeConstructor)) {
        continue;
      }
      final proto = function.getOwn('prototype');
      if (proto is! JsObject || !_inherits(proto, nodeProto)) continue;
      final parent = proto.proto?.getOwn('constructor');
      if (parent is JsObject) function.proto = parent;
    }
  }

  bool _inherits(JsObject proto, JsObject ancestor) {
    var cursor = proto.proto;
    while (cursor != null) {
      if (identical(cursor, ancestor)) return true;
      cursor = cursor.proto;
    }
    return false;
  }
}
