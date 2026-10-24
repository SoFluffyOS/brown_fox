import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// `DOMException`, and the errors the DOM throws as instances of it.
final class DomExceptionApi {
  DomExceptionApi(this.ctx);

  final DomContext ctx;

  Interpreter get vm => ctx.vm;

  /// The legacy numeric code and constant name of each error name.
  static const _codes = <String, (int, String)>{
    'IndexSizeError': (1, 'INDEX_SIZE_ERR'),
    'HierarchyRequestError': (3, 'HIERARCHY_REQUEST_ERR'),
    'WrongDocumentError': (4, 'WRONG_DOCUMENT_ERR'),
    'InvalidCharacterError': (5, 'INVALID_CHARACTER_ERR'),
    'NoModificationAllowedError': (7, 'NO_MODIFICATION_ALLOWED_ERR'),
    'NotFoundError': (8, 'NOT_FOUND_ERR'),
    'NotSupportedError': (9, 'NOT_SUPPORTED_ERR'),
    'InUseAttributeError': (10, 'INUSE_ATTRIBUTE_ERR'),
    'InvalidStateError': (11, 'INVALID_STATE_ERR'),
    'SyntaxError': (12, 'SYNTAX_ERR'),
    'InvalidModificationError': (13, 'INVALID_MODIFICATION_ERR'),
    'NamespaceError': (14, 'NAMESPACE_ERR'),
    'InvalidAccessError': (15, 'INVALID_ACCESS_ERR'),
    'TypeMismatchError': (17, 'TYPE_MISMATCH_ERR'),
    'SecurityError': (18, 'SECURITY_ERR'),
    'NetworkError': (19, 'NETWORK_ERR'),
    'AbortError': (20, 'ABORT_ERR'),
    'URLMismatchError': (21, 'URL_MISMATCH_ERR'),
    'QuotaExceededError': (22, 'QUOTA_EXCEEDED_ERR'),
    'TimeoutError': (23, 'TIMEOUT_ERR'),
    'InvalidNodeTypeError': (24, 'INVALID_NODE_TYPE_ERR'),
    'DataCloneError': (25, 'DATA_CLONE_ERR'),
  };

  /// Names with no legacy code, which are still DOMExceptions.
  static const _modern = {
    'EncodingError',
    'NotReadableError',
    'UnknownError',
    'ConstraintError',
    'DataError',
    'TransactionInactiveError',
    'ReadOnlyError',
    'VersionError',
    'OperationError',
    'NotAllowedError',
  };

  late final JsObject proto;
  final Map<String, JsObject> _named = {};

  void install() {
    final errorProto = vm.errorProto;
    proto = JsObject(errorProto)..hidesFromEnumeration = true;
    final constructor = vm.defineConstructor(
      'DOMException',
      proto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'DOMException': Please use the 'new' operator.",
      ),
      (args, target) {
        final message = switch (argAt(args, 0)) {
          final value when identical(value, undefined) => '',
          final value => vm.toStringValue(value),
        };
        final name = switch (argAt(args, 1)) {
          final value when identical(value, undefined) => 'Error',
          final JsObject options => switch (vm.getProp(options, 'name')) {
            final value when identical(value, undefined) => 'Error',
            final value => vm.toStringValue(value),
          },
          final value => vm.toStringValue(value),
        };
        return build(vm.prototypeFor(target, proto), name, message);
      },
      arity: 0,
    );
    constructor.nonEnumerable = {...?constructor.nonEnumerable, 'prototype'};
    for (final entry in _codes.entries) {
      constructor.put(entry.value.$2, entry.value.$1);
      proto.put(entry.value.$2, entry.value.$1);
      final named = JsObject(proto)..hidesFromEnumeration = true;
      named.put('name', entry.key);
      _named[entry.key] = named;
      // `SyntaxError` is also a native error, which keeps its own prototype.
      if (entry.key != 'SyntaxError') vm.errorProtos[entry.key] = named;
    }
    for (final name in _modern) {
      final named = JsObject(proto)..hidesFromEnumeration = true;
      named.put('name', name);
      _named[name] = named;
      vm.errorProtos[name] = named;
    }
    vm.domErrorFactory = make;
    proto.nonEnumerable = {
      ...?proto.nonEnumerable,
      for (final entry in _codes.values) entry.$2,
    };
    vm.accessor(proto, 'code', (thisValue, _) {
      if (thisValue is! JsObject) return 0;
      final name = vm.getProp(thisValue, 'name');
      return _codes[name]?.$1 ?? 0;
    });
  }

  /// A new DOMException with [proto] in its chain.
  JsErrorObject build(JsObject prototype, String name, String message) {
    final error = JsErrorObject(prototype);
    error
      ..put('message', message)
      ..put('name', name)
      ..put('stack', '$name: $message${vm.stackTrace()}')
      ..nonEnumerable = {'message', 'name', 'stack'};
    return error;
  }

  /// A DOMException named [name], ready to throw or reject with.
  JsErrorObject make(String name, String message) =>
      build(_named[name] ?? proto, name, message);
}
