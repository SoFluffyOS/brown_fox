import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_js/src/builtins/binary.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/network_streams.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A `WritableStream`: writes reach the sink one after another.
final class JsWritableStream extends JsObject {
  JsWritableStream(super.proto);

  JsObject? sink;
  JsObject? controller;
  var locked = false;
  var closing = false;
  var closed = false;
  var errored = false;
  Object? failure;
  JsPromise? tail;
  late final JsPromise closedPromise;

  @override
  String get className => 'WritableStream';
}

/// `WritableStream`, `TransformStream`, `pipeTo`, `pipeThrough`, the text
/// stream transforms and the queuing strategies.
final class StreamWriters {
  StreamWriters(this.ctx, this.streams);

  final DomContext ctx;
  final StreamsApi streams;

  late final JsObject writableProto;
  late final JsObject writerProto;
  late final JsObject writableControllerProto;
  late final JsObject transformProto;
  late final JsObject transformControllerProto;

  Interpreter get vm => ctx.vm;

  Object? _arg(List<Object?> args, int index) => argAt(args, index);

  JsObject _proto(String name, {JsObject? parent, bool constructible = false}) {
    final proto = JsObject(parent ?? vm.objectProto)
      ..hidesFromEnumeration = true;
    if (!constructible) {
      vm.defineConstructor(
        name,
        proto,
        (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
        (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      );
    }
    return proto;
  }

  JsPromise _failed(Object? reason) {
    final promise = vm.newPromise();
    vm.rejectPromise(promise, reason);
    return promise;
  }

  JsPromise _resolved([Object? value = undefined]) =>
      vm.promiseResolveValue(value);

  JsWritableStream _stream(Object? value) {
    if (value is JsWritableStream) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  /// A new `TransformStream`-like object driven by the native [transformer].
  JsObject createTransform(JsObject? transformer, JsObject proto) =>
      _createTransform(transformer, proto);

  /// The prototype of a stream class that inherits from [parent].
  JsObject makeProto(
    String name, {
    JsObject? parent,
    bool constructible = false,
  }) => _proto(name, parent: parent, constructible: constructible);

  void install() {
    _installWritable();
    _installTransform();
    _installPiping();
    _installTextStreams();
    _installStrategies();
  }

  // ───────────── writable ─────────────

  /// Runs [operation] once the writes before it have finished.
  JsPromise _enqueue(JsWritableStream stream, Object? Function() operation) {
    final result = vm.newPromise();
    void run() {
      if (stream.errored) {
        vm.rejectPromise(result, stream.failure);
        return;
      }
      try {
        vm.resolvePromise(result, operation());
      } on JsThrow catch (thrown) {
        _error(stream, thrown.value);
        vm.rejectPromise(result, thrown.value);
      }
    }

    final previous = stream.tail;
    stream.tail = result;
    switch (previous) {
      case null:
        run();
      case final JsPromise earlier:
        vm.promiseThen(
          earlier,
          vm.makeNative('', (_, _) {
            run();
            return undefined;
          }),
          vm.makeNative('', (_, _) {
            run();
            return undefined;
          }),
        );
    }
    return result;
  }

  void _error(JsWritableStream stream, Object? reason) {
    if (stream.errored || stream.closed) return;
    stream
      ..errored = true
      ..failure = reason;
    vm.rejectPromise(stream.closedPromise, reason);
    stream.closedPromise.handled = true;
  }

  Object? _callSink(JsWritableStream stream, String name, List<Object?> args) {
    final sink = stream.sink;
    if (sink == null) return undefined;
    final method = vm.getProp(sink, name);
    if (method is! JsFunction) return undefined;
    return vm.callFunction(method, sink, args);
  }

  JsPromise _write(JsWritableStream stream, Object? chunk) {
    if (stream.errored) return _failed(stream.failure);
    if (stream.closing || stream.closed) {
      return _failed(
        vm.makeError('TypeError', 'Cannot write to a closing writable stream'),
      );
    }
    return _enqueue(
      stream,
      () => _callSink(stream, 'write', [chunk, stream.controller]),
    );
  }

  JsPromise _close(JsWritableStream stream) {
    if (stream.errored) return _failed(stream.failure);
    if (stream.closing || stream.closed) {
      return _failed(
        vm.makeError('TypeError', 'Cannot close a closing writable stream'),
      );
    }
    stream.closing = true;
    final result = _enqueue(stream, () => _callSink(stream, 'close', const []));
    return vm.promiseThen(
      result,
      vm.makeNative('', (_, _) {
        stream.closed = true;
        vm.resolvePromise(stream.closedPromise, undefined);
        return undefined;
      }),
      undefined,
    );
  }

  JsPromise _abort(JsWritableStream stream, Object? reason) {
    if (stream.closed || stream.errored) return _resolved();
    final outcome = _enqueue(
      stream,
      () => _callSink(stream, 'abort', [reason]),
    );
    _error(stream, reason);
    return vm.promiseThen(
      outcome,
      vm.makeNative('', (_, _) => undefined),
      vm.makeNative('', (_, _) => undefined),
    );
  }

  JsWritableStream _createWritable(JsObject? sink, JsObject proto) {
    final stream = JsWritableStream(proto)
      ..sink = sink
      ..closedPromise = vm.newPromise();
    final controller = JsObject(writableControllerProto);
    controller.put('\u0000stream', stream);
    controller.nonEnumerable = {'\u0000stream'};
    stream.controller = controller;
    if (sink != null) {
      final start = vm.getProp(sink, 'start');
      if (start is JsFunction) {
        try {
          vm.callFunction(start, sink, [controller]);
        } on JsThrow catch (thrown) {
          _error(stream, thrown.value);
        }
      }
    }
    return stream;
  }

  void _installWritable() {
    writableProto = _proto('WritableStream', constructible: true);
    writerProto = _proto('WritableStreamDefaultWriter');
    writableControllerProto = _proto('WritableStreamDefaultController');
    vm.defineConstructor(
      'WritableStream',
      writableProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'WritableStream': Please use the 'new' operator.",
      ),
      (args, target) {
        final sink = _arg(args, 0);
        return _createWritable(
          switch (sink) {
            final JsObject object => object,
            _ => null,
          },
          vm.prototypeFor(target, writableProto),
        );
      },
    );
    vm.accessor(
      writableProto,
      'locked',
      (thisValue, _) => _stream(thisValue).locked,
    );
    vm.method(writableProto, 'getWriter', (thisValue, _) {
      final stream = _stream(thisValue);
      if (stream.locked) {
        vm.throwError('TypeError', 'WritableStream is locked');
      }
      stream.locked = true;
      return _writerOf(stream);
    });
    vm.method(writableProto, 'close', (thisValue, _) {
      final stream = _stream(thisValue);
      if (stream.locked) {
        return _failed(vm.makeError('TypeError', 'WritableStream is locked'));
      }
      return _close(stream);
    });
    vm.method(
      writableProto,
      'abort',
      (thisValue, args) => _abort(_stream(thisValue), _arg(args, 0)),
    );
    vm.method(writableControllerProto, 'error', (thisValue, args) {
      if (thisValue is JsObject) {
        final stream = thisValue.lookup('\u0000stream');
        if (stream is JsWritableStream) _error(stream, _arg(args, 0));
      }
      return undefined;
    }, arity: 1);
    JsWritableStream writerStream(Object? writer) {
      if (writer is JsObject) {
        final stream = writer.lookup('\u0000stream');
        if (stream is JsWritableStream) return stream;
      }
      vm.throwError('TypeError', 'Illegal invocation');
    }

    vm.method(
      writerProto,
      'write',
      (thisValue, args) => _write(writerStream(thisValue), _arg(args, 0)),
    );
    vm.method(
      writerProto,
      'close',
      (thisValue, _) => _close(writerStream(thisValue)),
    );
    vm.method(
      writerProto,
      'abort',
      (thisValue, args) => _abort(writerStream(thisValue), _arg(args, 0)),
    );
    vm.method(writerProto, 'releaseLock', (thisValue, _) {
      writerStream(thisValue).locked = false;
      return undefined;
    });
    vm.accessor(
      writerProto,
      'closed',
      (thisValue, _) => writerStream(thisValue).closedPromise,
    );
    vm.accessor(writerProto, 'ready', (_, _) => _resolved());
    vm.accessor(writerProto, 'desiredSize', (thisValue, _) {
      final stream = writerStream(thisValue);
      if (stream.errored) return null;
      if (stream.closing || stream.closed) return 0;
      return 1;
    });
  }

  JsObject _writerOf(JsWritableStream stream) {
    final writer = JsObject(writerProto);
    writer.put('\u0000stream', stream);
    writer.nonEnumerable = {'\u0000stream'};
    return writer;
  }

  // ───────────── transform ─────────────

  JsObject _transformControllerFor(
    JsReadableStream readable,
    JsWritableStream writable,
  ) {
    final controller = JsObject(transformControllerProto);
    vm.method(controller, 'enqueue', (_, args) {
      if (readable.closed) {
        vm.throwError(
          'TypeError',
          'Cannot enqueue a chunk into a closed readable stream',
        );
      }
      streams.enqueue(readable, _arg(args, 0));
      return undefined;
    }, arity: 1);
    vm.method(controller, 'error', (_, args) {
      streams.fail(readable, _arg(args, 0));
      _error(writable, _arg(args, 0));
      return undefined;
    }, arity: 1);
    vm.method(controller, 'terminate', (_, _) {
      streams.finish(readable);
      return undefined;
    });
    vm.accessor(controller, 'desiredSize', (_, _) => 1);
    return controller;
  }

  /// A transform stream over [transformer], whose `transform` and `flush`
  /// may be native.
  JsObject _createTransform(JsObject? transformer, JsObject proto) {
    final readable = streams.createStream();
    final sink = vm.newObject();
    final writable = _createWritable(sink, writableProto);
    final controller = _transformControllerFor(readable, writable);
    vm.method(sink, 'write', (_, args) {
      final transform = switch (transformer) {
        final JsObject object => vm.getProp(object, 'transform'),
        _ => undefined,
      };
      if (transform is JsFunction) {
        try {
          return vm.callFunction(transform, transformer, [
            _arg(args, 0),
            controller,
          ]);
        } on JsThrow catch (thrown) {
          // A failing transform errors the readable side as well.
          streams.fail(readable, thrown.value);
          rethrow;
        }
      }
      streams.enqueue(readable, _arg(args, 0));
      return undefined;
    });
    vm.method(sink, 'close', (_, _) {
      final flush = switch (transformer) {
        final JsObject object => vm.getProp(object, 'flush'),
        _ => undefined,
      };
      final Object? result;
      try {
        result = switch (flush) {
          final JsFunction function => vm.callFunction(
            function,
            transformer,
            [controller],
          ),
          _ => undefined,
        };
      } on JsThrow catch (thrown) {
        streams.fail(readable, thrown.value);
        rethrow;
      }
      if (result is JsPromise) {
        return vm.promiseThen(
          result,
          vm.makeNative('', (_, _) {
            streams.finish(readable);
            return undefined;
          }),
          undefined,
        );
      }
      streams.finish(readable);
      return undefined;
    });
    vm.method(sink, 'abort', (_, args) {
      streams.fail(readable, _arg(args, 0));
      return undefined;
    });
    final stream = JsObject(proto);
    stream.put('\u0000readable', readable);
    stream.put('\u0000writable', writable);
    stream.nonEnumerable = {'\u0000readable', '\u0000writable'};
    if (transformer != null) {
      final start = vm.getProp(transformer, 'start');
      if (start is JsFunction) {
        vm.callFunction(start, transformer, [controller]);
      }
    }
    return stream;
  }

  Object? _half(Object? stream, String name) {
    if (stream is JsObject) return stream.lookup('\u0000$name');
    return null;
  }

  void _installTransform() {
    transformProto = _proto('TransformStream', constructible: true);
    transformControllerProto = _proto('TransformStreamDefaultController');
    vm.defineConstructor(
      'TransformStream',
      transformProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'TransformStream': Please use the 'new' operator.",
      ),
      (args, target) => _createTransform(switch (_arg(args, 0)) {
        final JsObject object => object,
        _ => null,
      }, vm.prototypeFor(target, transformProto)),
    );
    vm.accessor(transformProto, 'readable', (thisValue, _) {
      final half = _half(thisValue, 'readable');
      if (half != null) return half;
      vm.throwError('TypeError', 'Illegal invocation');
    });
    vm.accessor(transformProto, 'writable', (thisValue, _) {
      final half = _half(thisValue, 'writable');
      if (half != null) return half;
      vm.throwError('TypeError', 'Illegal invocation');
    });
  }

  // ───────────── piping ─────────────

  JsPromise _pipe(
    JsReadableStream source,
    JsWritableStream destination, {
    required bool preventClose,
    required bool preventAbort,
  }) {
    if (source.locked || destination.locked) {
      return _failed(vm.makeError('TypeError', 'stream is locked'));
    }
    source.locked = true;
    destination.locked = true;
    final done = vm.newPromise();
    void finish() {
      source.locked = false;
      destination.locked = false;
    }

    void step() {
      final next = streams.readChunk(source);
      vm.promiseThen(
        next,
        vm.makeNative('', (_, args) {
          final result = _arg(args, 0);
          final finished = switch (result) {
            final JsObject object => vm.toBoolean(vm.getProp(object, 'done')),
            _ => true,
          };
          if (finished) {
            destination.locked = false;
            final closing = switch (preventClose) {
              true => _resolved(),
              false => _close(destination),
            };
            vm.promiseThen(
              closing,
              vm.makeNative('', (_, _) {
                finish();
                vm.resolvePromise(done, undefined);
                return undefined;
              }),
              vm.makeNative('', (_, args) {
                finish();
                vm.rejectPromise(done, _arg(args, 0));
                return undefined;
              }),
            );
            return undefined;
          }
          final chunk = switch (result) {
            final JsObject object => vm.getProp(object, 'value'),
            _ => undefined,
          };
          vm.promiseThen(
            _write(destination, chunk),
            vm.makeNative('', (_, _) {
              step();
              return undefined;
            }),
            vm.makeNative('', (_, args) {
              finish();
              vm.rejectPromise(done, _arg(args, 0));
              return undefined;
            }),
          );
          return undefined;
        }),
        vm.makeNative('', (_, args) {
          finish();
          if (!preventAbort) _abort(destination, _arg(args, 0));
          vm.rejectPromise(done, _arg(args, 0));
          return undefined;
        }),
      );
    }

    step();
    return done;
  }

  bool _flag(Object? options, String name) => switch (options) {
    final JsObject bag => vm.toBoolean(vm.getProp(bag, name)),
    _ => false,
  };

  void _installPiping() {
    final readable = streams.streamProto;
    vm.method(readable, 'pipeTo', (thisValue, args) {
      final destination = _arg(args, 0);
      if (thisValue is! JsReadableStream || destination is! JsWritableStream) {
        return _failed(
          vm.makeError(
            'TypeError',
            'pipeTo needs a ReadableStream and a WritableStream',
          ),
        );
      }
      final options = _arg(args, 1);
      return _pipe(
        thisValue,
        destination,
        preventClose: _flag(options, 'preventClose'),
        preventAbort: _flag(options, 'preventAbort'),
      );
    }, arity: 1);
    vm.method(readable, 'pipeThrough', (thisValue, args) {
      final pair = _arg(args, 0);
      final input = switch (pair) {
        final JsObject object => vm.getProp(object, 'writable'),
        _ => null,
      };
      final output = switch (pair) {
        final JsObject object => vm.getProp(object, 'readable'),
        _ => null,
      };
      if (thisValue is! JsReadableStream ||
          input is! JsWritableStream ||
          output is! JsReadableStream) {
        vm.throwError(
          'TypeError',
          "Failed to execute 'pipeThrough' on 'ReadableStream': parameter 1 is not a { readable, writable } pair.",
        );
      }
      final options = _arg(args, 1);
      final piping = _pipe(
        thisValue,
        input,
        preventClose: _flag(options, 'preventClose'),
        preventAbort: _flag(options, 'preventAbort'),
      );
      piping.handled = true;
      return output;
    }, arity: 1);
  }

  // ───────────── text streams ─────────────

  void _installTextStreams() {
    final encoderProto = _proto(
      'TextEncoderStream',
      parent: transformProto,
      constructible: true,
    );
    vm.defineConstructor(
      'TextEncoderStream',
      encoderProto,
      (_, _) => vm.throwError('TypeError', "Please use the 'new' operator."),
      (_, target) {
        final transformer = vm.newObject();
        vm.method(transformer, 'transform', (_, args) {
          final controller = _arg(args, 1);
          final bytes = Uint8List.fromList(
            utf8.encode(vm.toStringValue(_arg(args, 0))),
          );
          final enqueue = vm.getProp(controller, 'enqueue');
          if (enqueue is JsFunction) {
            vm.callFunction(enqueue, controller, [vm.newUint8Array(bytes)]);
          }
          return undefined;
        });
        return _createTransform(
          transformer,
          vm.prototypeFor(target, encoderProto),
        )..put('encoding', 'utf-8');
      },
    );
    final decoderProto = _proto(
      'TextDecoderStream',
      parent: transformProto,
      constructible: true,
    );
    vm.defineConstructor(
      'TextDecoderStream',
      decoderProto,
      (_, _) => vm.throwError('TypeError', "Please use the 'new' operator."),
      (args, target) {
        final label = switch (_arg(args, 0)) {
          final String text => text.trim().toLowerCase(),
          _ => 'utf-8',
        };
        if (label != 'utf-8' && label != 'utf8') {
          vm.throwError(
            'RangeError',
            "Failed to construct 'TextDecoderStream': The encoding label provided ('$label') is invalid.",
          );
        }
        final decoder = vm.construct(vm.globalObject.lookup('TextDecoder'), [
          label,
          _arg(args, 1),
        ]);
        final transformer = vm.newObject();
        void emit(Object? controller, Object? text) {
          if (text is String && text.isEmpty) return;
          final enqueue = vm.getProp(controller, 'enqueue');
          if (enqueue is JsFunction) {
            vm.callFunction(enqueue, controller, [text]);
          }
        }

        final decode = vm.getProp(decoder, 'decode');
        final streaming = vm.newObject()..put('stream', true);
        vm.method(transformer, 'transform', (_, args) {
          emit(
            _arg(args, 1),
            vm.callFunction(decode, decoder, [_arg(args, 0), streaming]),
          );
          return undefined;
        });
        vm.method(transformer, 'flush', (_, args) {
          emit(_arg(args, 0), vm.callFunction(decode, decoder, const []));
          return undefined;
        });
        return _createTransform(
            transformer,
            vm.prototypeFor(target, decoderProto),
          )
          ..put('encoding', 'utf-8')
          ..put('fatal', vm.getProp(decoder, 'fatal'))
          ..put('ignoreBOM', vm.getProp(decoder, 'ignoreBOM'));
      },
    );
  }

  // ───────────── queuing strategies ─────────────

  void _installStrategies() {
    for (final (name, byteLength) in const [
      ('CountQueuingStrategy', false),
      ('ByteLengthQueuingStrategy', true),
    ]) {
      final proto = _proto(name, constructible: true);
      vm.defineConstructor(
        name,
        proto,
        (_, _) => vm.throwError('TypeError', "Please use the 'new' operator."),
        (args, target) {
          final init = _arg(args, 0);
          if (init is! JsObject) {
            vm.throwError(
              'TypeError',
              "Failed to construct '$name': The provided value is not of type '$name' init.",
            );
          }
          final strategy = JsObject(vm.prototypeFor(target, proto));
          strategy.put(
            'highWaterMark',
            vm.toNumber(vm.getProp(init, 'highWaterMark')),
          );
          return strategy;
        },
        arity: 1,
      );
      vm.method(proto, 'size', (_, args) {
        if (!byteLength) return 1;
        final chunk = _arg(args, 0);
        return switch (chunk) {
          final JsObject object => vm.getProp(object, 'byteLength'),
          _ => undefined,
        };
      });
    }
  }
}
