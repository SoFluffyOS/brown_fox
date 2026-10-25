import 'dart:typed_data';

import 'package:fluffy_js/src/builtins/bigint.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/typed_arrays.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// `SharedArrayBuffer` and `Atomics`. The engine runs one thread of script,
/// so a shared buffer is an ordinary one and the atomic operations are plain
/// reads and writes that return what was there before.
extension AtomicsBuiltins on Interpreter {
  void installAtomics() {
    final sharedProto = JsObject(objectProto)..hidesFromEnumeration = true;
    final constructor = defineConstructor(
      'SharedArrayBuffer',
      sharedProto,
      (_, _) => throwError(
        'TypeError',
        "Constructor SharedArrayBuffer requires 'new'",
      ),
      (args, target) {
        final length = switch (argAt(args, 0)) {
          final num value when value >= 0 => value.toInt(),
          final value when identical(value, undefined) => 0,
          _ => throwError('RangeError', 'Invalid array buffer length'),
        };
        return JsArrayBuffer(
          prototypeFor(target, sharedProto),
          Uint8List(length),
        );
      },
      arity: 1,
    );
    accessor(sharedProto, 'byteLength', (thisValue, _) {
      if (thisValue is! JsArrayBuffer) return 0;
      return thisValue.data.length;
    });
    accessor(sharedProto, 'growable', (_, _) => false);
    method(sharedProto, 'slice', (thisValue, args) {
      if (thisValue is! JsArrayBuffer) {
        throwError('TypeError', 'Receiver is not a SharedArrayBuffer');
      }
      final length = thisValue.data.length;
      final start = relativeIndex(argAt(args, 0), length, 0);
      final end = relativeIndex(argAt(args, 1), length, length);
      final bytes = switch (end > start) {
        true => Uint8List.fromList(thisValue.data.sublist(start, end)),
        false => Uint8List(0),
      };
      return JsArrayBuffer(sharedProto, bytes);
    }, arity: 2);
    sharedProto.put('@@toStringTag', 'SharedArrayBuffer');
    constructor.nonEnumerable = {...?constructor.nonEnumerable};

    final atomics = newObject();
    globalObject.put('Atomics', atomics);
    globalObject.nonEnumerable = {...?globalObject.nonEnumerable, 'Atomics'};
    fillOnFirstUse([atomics], () {
      atomics.put('@@toStringTag', 'Atomics');

      JsTypedArray integerArray(Object? value) {
        if (value is! JsTypedArray ||
            value.kind.isFloat ||
            value.kind == TypedKind.uint8Clamped) {
          throwError(
            'TypeError',
            '[object ${value is JsObject ? value.className : 'Object'}] is not an integer shared typed array.',
          );
        }
        return value;
      }

      int position(JsTypedArray array, Object? value) {
        final index = toInteger(value);
        if (index < 0 || index >= array.length) {
          throwError('RangeError', 'Invalid atomic access index');
        }
        return index;
      }

      Object? update(
        List<Object?> args,
        num Function(num current, num operand) combine,
        BigInt Function(BigInt current, BigInt operand) combineBig,
      ) {
        final array = integerArray(argAt(args, 0));
        final index = position(array, argAt(args, 1));
        final old = array.get(index);
        if (old is BigInt) {
          array.store(index, combineBig(old, toBigIntStrict(argAt(args, 2))));
          return old;
        }
        final operand = toNumber(argAt(args, 2));
        array.store(index, combine(old as num, operand));
        return old;
      }

      int bits(num value) => JsTypedArray.wrapInteger(value);

      method(
        atomics,
        'add',
        (_, args) => update(args, (a, b) => a + b, (a, b) => a + b),
        arity: 3,
      );
      method(
        atomics,
        'sub',
        (_, args) => update(args, (a, b) => a - b, (a, b) => a - b),
        arity: 3,
      );
      method(
        atomics,
        'and',
        (_, args) => update(args, (a, b) => bits(a) & bits(b), (a, b) => a & b),
        arity: 3,
      );
      method(
        atomics,
        'or',
        (_, args) => update(args, (a, b) => bits(a) | bits(b), (a, b) => a | b),
        arity: 3,
      );
      method(
        atomics,
        'xor',
        (_, args) => update(args, (a, b) => bits(a) ^ bits(b), (a, b) => a ^ b),
        arity: 3,
      );
      method(
        atomics,
        'exchange',
        (_, args) => update(args, (a, b) => b, (a, b) => b),
        arity: 3,
      );
      method(atomics, 'load', (_, args) {
        final array = integerArray(argAt(args, 0));
        return array.get(position(array, argAt(args, 1)));
      }, arity: 2);
      method(atomics, 'store', (_, args) {
        final array = integerArray(argAt(args, 0));
        final index = position(array, argAt(args, 1));
        final value = switch (array.kind.isBig) {
          true => toBigIntStrict(argAt(args, 2)),
          false => toNumber(argAt(args, 2)),
        };
        array.store(index, value);
        return value;
      }, arity: 3);
      method(atomics, 'compareExchange', (_, args) {
        final array = integerArray(argAt(args, 0));
        final index = position(array, argAt(args, 1));
        final old = array.get(index);
        final big = array.kind.isBig;
        final expected = switch (big) {
          true => toBigIntStrict(argAt(args, 2)),
          false => toNumber(argAt(args, 2)),
        };
        // Compare as the array would store it, so 256 matches 0 in a Uint8Array.
        final probe = JsTypedArray(
          array.proto,
          array.kind,
          JsArrayBuffer(array.proto, Uint8List(array.kind.size)),
          0,
          1,
        )..store(0, expected);
        if (probe.get(0) == old) {
          array.store(
            index,
            switch (big) {
              true => toBigIntStrict(argAt(args, 3)),
              false => toNumber(argAt(args, 3)),
            },
          );
        }
        return old;
      }, arity: 4);
      method(atomics, 'isLockFree', (_, args) {
        final size = toInteger(argAt(args, 0));
        return size == 1 || size == 2 || size == 4 || size == 8;
      }, arity: 1);
      method(atomics, 'notify', (_, args) {
        final array = integerArray(argAt(args, 0));
        position(array, argAt(args, 1));
        return 0;
      }, arity: 3);
      method(atomics, 'wait', (_, args) {
        final array = integerArray(argAt(args, 0));
        final index = position(array, argAt(args, 1));
        final expected = switch (array.kind.isBig) {
          true => toBigIntStrict(argAt(args, 2)),
          false => toNumber(argAt(args, 2)),
        };
        if (array.get(index) != expected) return 'not-equal';
        return 'timed-out';
      }, arity: 4);
    });
  }
}
