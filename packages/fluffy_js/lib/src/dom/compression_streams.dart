import 'dart:typed_data';

import 'package:fluffy_js/src/builtins/binary.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/compression_formats.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/inflate.dart';
import 'package:fluffy_js/src/dom/stream_writers.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// `CompressionStream` and `DecompressionStream`: gzip, zlib and raw DEFLATE
/// as transform streams. Input is gathered and the result is written when
/// the writable side closes.
final class CompressionStreams {
  CompressionStreams(this.ctx, this.writers);

  final DomContext ctx;
  final StreamWriters writers;

  Interpreter get vm => ctx.vm;

  void install() {
    for (final (name, compress) in const [
      ('CompressionStream', true),
      ('DecompressionStream', false),
    ]) {
      final proto = writers.makeProto(
        name,
        parent: writers.transformProto,
        constructible: true,
      );
      proto.put('@@toStringTag', name);
      vm.defineConstructor(
        name,
        proto,
        (_, _) => vm.throwError(
          'TypeError',
          "Failed to construct '$name': Please use the 'new' operator.",
        ),
        (args, target) {
          final format = vm.toStringValue(argAt(args, 0));
          if (!compressionFormats.contains(format)) {
            vm.throwError(
              'TypeError',
              "Failed to construct '$name': Unsupported compression format: '$format'",
            );
          }
          return writers.createTransform(
            _transformer(format, compress: compress),
            vm.prototypeFor(target, proto),
          );
        },
        arity: 1,
      );
    }
  }

  JsObject _transformer(String format, {required bool compress}) {
    final chunks = <Uint8List>[];
    final transformer = vm.newObject();
    vm.method(transformer, 'transform', (_, args) {
      final bytes = vm.bytesOfBinary(argAt(args, 0));
      if (bytes == null) {
        vm.throwError(
          'TypeError',
          "Failed to execute 'write' on 'WritableStreamDefaultWriter': chunk is not a BufferSource",
        );
      }
      chunks.add(Uint8List.fromList(bytes));
      return undefined;
    }, arity: 2);
    vm.method(transformer, 'flush', (_, args) {
      final builder = BytesBuilder(copy: false);
      chunks.forEach(builder.add);
      final input = builder.takeBytes();
      chunks.clear();
      Uint8List output;
      try {
        output = switch (compress) {
          true => compressBytes(format, input),
          false => decompressBytes(format, input),
        };
      } on InflateException catch (error) {
        vm.throwError('TypeError', error.message);
      }
      final controller = argAt(args, 0);
      final enqueue = vm.getProp(controller, 'enqueue');
      if (enqueue is JsFunction && output.isNotEmpty) {
        vm.callFunction(enqueue, controller, [vm.newUint8Array(output)]);
      }
      return undefined;
    }, arity: 1);
    return transformer;
  }
}
