import 'dart:typed_data';

import 'package:fluffy_js/src/builtins/binary.dart';
import 'package:fluffy_js/src/builtins/inspect.dart';
import 'package:fluffy_js/src/builtins/typed_arrays.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// The structured clone algorithm within one realm, behind `structuredClone`
/// and the state `history` and `postMessage` keep.
extension StructuredClone on Interpreter {
  /// A deep copy of [value]. Buffers in [transfer] move to the copy and are
  /// left empty. Functions and symbols throw `DataCloneError`.
  Object? structuredCloneOf(
    Object? value, {
    List<JsArrayBuffer> transfer = const [],
  }) {
    final seen = <JsObject, JsObject>{};
    final moved = <JsArrayBuffer>{...transfer};
    final copy = _cloneValue(value, seen, moved);
    for (final buffer in moved) {
      buffer.data = Uint8List(0);
    }
    return copy;
  }

  Never _uncloneable(Object? value) => throwError(
    'DataCloneError',
    '${inspect(value, top: false)} could not be cloned.',
  );

  Object? _cloneValue(
    Object? value,
    Map<JsObject, JsObject> seen,
    Set<JsArrayBuffer> moved,
  ) {
    if (value is JsSymbol) _uncloneable(value);
    if (value is! JsObject) return value;
    final existing = seen[value];
    if (existing != null) return existing;
    switch (value) {
      case JsFunction():
        _uncloneable(value);
      case final JsArray array:
        final copy = newArray();
        seen[value] = copy;
        copy.hasHoles = array.hasHoles;
        for (final item in array.list) {
          copy.list.add(switch (identical(item, hole)) {
            true => hole,
            false => _cloneValue(item, seen, moved),
          });
        }
        return copy;
      case final JsMap map:
        final copy = JsMap(map.proto);
        seen[value] = copy;
        map.entries.forEach(
          (key, entry) => copy.entries[_cloneValue(key, seen, moved)] =
              _cloneValue(entry, seen, moved),
        );
        return copy;
      case final JsSet set:
        final copy = JsSet(set.proto);
        seen[value] = copy;
        for (final item in set.items) {
          copy.items.add(_cloneValue(item, seen, moved));
        }
        return copy;
      case final JsDate date:
        return JsDate(date.proto, date.millis);
      case final JsRegExp pattern:
        final copy = JsRegExp(
          pattern.proto,
          pattern.source,
          pattern.flags,
          pattern.regExp,
        )..put('lastIndex', 0);
        copy.nonEnumerable = {'lastIndex'};
        return copy;
      case final JsHostObject boxed:
        if (boxed.data is JsSymbol) _uncloneable(value);
        return JsHostObject(boxed.proto, boxed.data, kind: boxed.kind);
      case final JsErrorObject error:
        return _cloneError(error, seen, moved);
      case final JsArrayBuffer buffer:
        final bytes = switch (moved.contains(buffer)) {
          true => buffer.data,
          false => Uint8List.fromList(buffer.data),
        };
        final copy = newArrayBuffer(bytes);
        seen[value] = copy;
        return copy;
      case final JsTypedArray array:
        final buffer = _cloneValue(array.buffer, seen, moved);
        if (buffer is! JsArrayBuffer) return null;
        final copy = JsTypedArray(
          array.proto,
          array.kind,
          buffer,
          array.byteOffset,
          array.length,
        );
        seen[value] = copy;
        return copy;
      case final JsDataView view:
        final buffer = _cloneValue(view.buffer, seen, moved);
        if (buffer is! JsArrayBuffer) return null;
        final copy = JsDataView(
          view.proto,
          buffer,
          view.byteOffset,
          view.byteLength,
        );
        seen[value] = copy;
        return copy;
    }
    final copy = newObject();
    seen[value] = copy;
    for (final key in value.ownKeys()) {
      copy.put(key, _cloneValue(getProp(value, key), seen, moved));
    }
    return copy;
  }

  JsErrorObject _cloneError(
    JsErrorObject error,
    Map<JsObject, JsObject> seen,
    Set<JsArrayBuffer> moved,
  ) {
    final name = switch (getProp(error, 'name')) {
      final String text => text,
      _ => 'Error',
    };
    const standard = {
      'Error',
      'EvalError',
      'RangeError',
      'ReferenceError',
      'SyntaxError',
      'TypeError',
      'URIError',
    };
    final proto = switch (standard.contains(name)) {
      true => errorProtos[name] ?? errorProto,
      false => errorProto,
    };
    final copy = JsErrorObject(proto);
    seen[error] = copy;
    final message = getProp(error, 'message');
    if (message is String) copy.put('message', message);
    final stack = getProp(error, 'stack');
    if (stack is String) copy.put('stack', stack);
    if (error.hasOwn('cause')) {
      copy.put('cause', _cloneValue(getProp(error, 'cause'), seen, moved));
    }
    copy.nonEnumerable = {'message', 'stack', 'cause'};
    return copy;
  }
}
