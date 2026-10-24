import 'dart:typed_data';

import 'package:fluffy_js/src/builtins/binary.dart';
import 'package:fluffy_js/src/builtins/typed_arrays.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// Copies script values from one interpreter into another, as the
/// structured clone algorithm does for a message between a page and a
/// worker. Functions and other things that cannot travel throw
/// `DataCloneError` in the sender.
final class RealmClone {
  RealmClone(this.from, this.to);

  final Interpreter from;
  final Interpreter to;
  final Map<JsObject, JsObject> _seen = {};

  Object? copy(Object? value) {
    if (value is! JsObject) return value;
    final known = _seen[value];
    if (known != null) return known;
    switch (value) {
      case JsFunction():
        from.throwError('DataCloneError', 'function could not be cloned');
      case final JsArray array:
        final made = to.newArray();
        _seen[value] = made;
        made.hasHoles = array.hasHoles;
        for (final item in array.list) {
          made.list.add(switch (identical(item, hole)) {
            true => hole,
            false => copy(item),
          });
        }
        return made;
      case final JsMap map:
        final made = JsMap(_prototype('Map'));
        _seen[value] = made;
        map.entries.forEach(
          (key, entry) => made.entries[copy(key)] = copy(entry),
        );
        return made;
      case final JsSet set:
        final made = JsSet(_prototype('Set'));
        _seen[value] = made;
        for (final item in set.items) {
          made.items.add(copy(item));
        }
        return made;
      case final JsDate date:
        return JsDate(_prototype('Date'), date.millis);
      case final JsArrayBuffer buffer:
        final made = to.newArrayBuffer(Uint8List.fromList(buffer.data));
        _seen[value] = made;
        return made;
      case final JsTypedArray array:
        final buffer = copy(array.buffer);
        if (buffer is! JsArrayBuffer) return null;
        final made = JsTypedArray(
          _prototype(array.kind.jsName),
          array.kind,
          buffer,
          array.byteOffset,
          array.length,
        );
        _seen[value] = made;
        return made;
      default:
        final made = to.newObject();
        _seen[value] = made;
        for (final key in value.ownKeys()) {
          made.put(key, copy(from.getProp(value, key)));
        }
        return made;
    }
  }

  JsObject _prototype(String constructor) {
    final function = to.globalObject.lookup(constructor);
    if (function is JsObject) {
      final proto = function.lookup('prototype');
      if (proto is JsObject) return proto;
    }
    return to.objectProto;
  }
}
