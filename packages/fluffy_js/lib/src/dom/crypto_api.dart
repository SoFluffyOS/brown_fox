import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_js/src/builtins/binary.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/typed_arrays.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/sha.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// `crypto`: random values, UUIDs and `subtle.digest`. The other
/// `SubtleCrypto` operations reject with `NotSupportedError`.
final class CryptoApi {
  CryptoApi(this.ctx, this.exceptions);

  final DomContext ctx;
  final DomExceptionApi exceptions;

  Interpreter get vm => ctx.vm;

  Object? _arg(List<Object?> args, int index) => argAt(args, index);

  Never _fail(String name, String message) =>
      throw JsThrow(exceptions.make(name, message));

  JsObject _prototype(String name) {
    final proto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      name,
      proto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    return proto;
  }

  void install() {
    final random = math.Random.secure();
    final crypto = JsObject(_prototype('Crypto'));
    vm.globalObject.put('crypto', crypto);
    vm.method(crypto, 'randomUUID', (_, _) {
      String hex(int count) => List.generate(
        count,
        (_) => random.nextInt(16).toRadixString(16),
      ).join();
      final variant = (8 + random.nextInt(4)).toRadixString(16);
      return '${hex(8)}-${hex(4)}-4${hex(3)}-$variant${hex(3)}-${hex(12)}';
    });
    vm.method(crypto, 'getRandomValues', (_, args) {
      final target = _arg(args, 0);
      if (target is! JsTypedArray || target.kind.isFloat) {
        _fail(
          'TypeMismatchError',
          "Failed to execute 'getRandomValues' on 'Crypto': The provided ArrayBufferView is of type '${switch (target) {
            final JsTypedArray array => array.kind.jsName,
            _ => 'unknown',
          }}', which is not an integer array type.",
        );
      }
      final bytes = vm.bytesOfBinary(target);
      if (bytes == null) return target;
      if (bytes.length > 65536) {
        _fail(
          'QuotaExceededError',
          "Failed to execute 'getRandomValues' on 'Crypto': The ArrayBufferView's byte length (${bytes.length}) exceeds the number of bytes of entropy available via this API (65536).",
        );
      }
      for (var index = 0; index < bytes.length; index++) {
        bytes[index] = random.nextInt(256);
      }
      return target;
    }, arity: 1);
    final subtle = JsObject(_prototype('SubtleCrypto'));
    crypto.put('subtle', subtle);
    vm.method(subtle, 'digest', (_, args) {
      final promise = vm.newPromise();
      final algorithm = switch (_arg(args, 0)) {
        final String name => name,
        final JsObject bag => vm.toStringValue(vm.getProp(bag, 'name')),
        _ => '',
      };
      final data = vm.bytesOfBinary(_arg(args, 1));
      if (data == null) {
        vm.rejectPromise(
          promise,
          vm.makeError(
            'TypeError',
            "Failed to execute 'digest' on 'SubtleCrypto': 2nd argument is not instance of ArrayBuffer, Buffer, or ArrayBufferView.",
          ),
        );
        return promise;
      }
      final digest = Sha.digest(algorithm, Uint8List.fromList(data));
      switch (digest) {
        case final bytes?:
          vm.resolvePromise(promise, vm.newArrayBuffer(bytes));
        case null:
          vm.rejectPromise(
            promise,
            exceptions.make(
              'NotSupportedError',
              'Unrecognized name.',
            ),
          );
      }
      return promise;
    }, arity: 2);
    for (final name in const [
      'importKey',
      'exportKey',
      'generateKey',
      'sign',
      'verify',
      'encrypt',
      'decrypt',
      'deriveKey',
      'deriveBits',
      'wrapKey',
      'unwrapKey',
    ]) {
      vm.method(subtle, name, (_, _) {
        final promise = vm.newPromise();
        vm.rejectPromise(
          promise,
          exceptions.make(
            'NotSupportedError',
            'Algorithm is not supported in this preview.',
          ),
        );
        return promise;
      });
    }
  }
}
