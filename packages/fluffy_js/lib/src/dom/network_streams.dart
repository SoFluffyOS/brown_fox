import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A `ReadableStream` that keeps its chunks in a queue.
final class JsReadableStream extends JsObject {
  JsReadableStream(super.proto);

  final List<Object?> queue = [];
  final List<JsPromise> pending = [];
  var closed = false;
  var failed = false;
  Object? failure;
  var locked = false;
  JsObject? source;
  JsObject? controller;
  var pulling = false;

  @override
  String get className => 'ReadableStream';
}

/// `ReadableStream` with readers and a controller; enough for `Response.body`
/// and for pages that build their own streams.
final class StreamsApi {
  StreamsApi(this.ctx);

  final DomContext ctx;

  late final JsObject streamProto;
  late final JsObject readerProto;
  late final JsObject controllerProto;

  Interpreter get vm => ctx.vm;

  JsObject _result(Object? value, {required bool done}) => vm.newObject()
    ..put('value', value)
    ..put('done', done);

  /// A stream that yields [chunks] and then ends.
  JsReadableStream fromChunks(List<Object?> chunks) {
    final stream = JsReadableStream(streamProto);
    stream.queue.addAll(chunks);
    stream.closed = true;
    return stream;
  }

  /// A stream with no source, filled through [enqueue], [finish] and [fail].
  JsReadableStream createStream() => JsReadableStream(streamProto);

  void enqueue(JsReadableStream stream, Object? chunk) {
    stream.queue.add(chunk);
    _settle(stream);
  }

  void finish(JsReadableStream stream) {
    stream.closed = true;
    _settle(stream);
  }

  void fail(JsReadableStream stream, Object? reason) {
    stream
      ..failed = true
      ..failure = reason
      ..queue.clear();
    _settle(stream);
  }

  /// A promise for the next `{ value, done }` of [stream].
  JsPromise readChunk(JsReadableStream stream) => _read(stream);

  void _settle(JsReadableStream stream) {
    while (stream.pending.isNotEmpty) {
      final waiting = stream.pending.first;
      if (stream.queue.isNotEmpty) {
        stream.pending.removeAt(0);
        vm.resolvePromise(
          waiting,
          _result(stream.queue.removeAt(0), done: false),
        );
        continue;
      }
      if (stream.failed) {
        stream.pending.removeAt(0);
        vm.rejectPromise(waiting, stream.failure);
        continue;
      }
      if (stream.closed) {
        stream.pending.removeAt(0);
        vm.resolvePromise(waiting, _result(undefined, done: true));
        continue;
      }
      break;
    }
  }

  void _pull(JsReadableStream stream) {
    final source = stream.source;
    if (source == null || stream.closed || stream.failed || stream.pulling) {
      return;
    }
    final pull = vm.getProp(source, 'pull');
    if (pull is! JsFunction) return;
    stream.pulling = true;
    try {
      final result = vm.callFunction(pull, source, [stream.controller]);
      if (result is JsPromise) {
        vm.promiseThen(
          result,
          vm.makeNative('', (_, _) {
            stream.pulling = false;
            _settle(stream);
            if (stream.pending.isNotEmpty) _pull(stream);
            return undefined;
          }),
          vm.makeNative('', (_, args) {
            stream.pulling = false;
            stream
              ..failed = true
              ..failure = argAt(args, 0);
            _settle(stream);
            return undefined;
          }),
        );
        return;
      }
      stream.pulling = false;
    } on JsThrow catch (thrown) {
      stream
        ..pulling = false
        ..failed = true
        ..failure = thrown.value;
    }
  }

  JsPromise _read(JsReadableStream stream) {
    final promise = vm.newPromise();
    stream.pending.add(promise);
    _settle(stream);
    if (stream.pending.contains(promise)) {
      _pull(stream);
      _settle(stream);
    }
    return promise;
  }

  void install() {
    streamProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    readerProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    controllerProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    JsReadableStream self(Object? value) {
      if (value is JsReadableStream) return value;
      vm.throwError('TypeError', 'Illegal invocation');
    }

    vm.defineConstructor(
      'ReadableStream',
      streamProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'ReadableStream': Please use the 'new' operator.",
      ),
      (args, target) {
        final stream = JsReadableStream(vm.prototypeFor(target, streamProto));
        final source = argAt(args, 0);
        if (source is JsObject) {
          stream.source = source;
          final controller = JsObject(controllerProto);
          controller.put('\u0000stream', stream);
          controller.nonEnumerable = {'\u0000stream'};
          stream.controller = controller;
          final start = vm.getProp(source, 'start');
          if (start is JsFunction) vm.callFunction(start, source, [controller]);
        }
        return stream;
      },
    );
    JsReadableStream owner(Object? controller) {
      if (controller is JsObject) {
        final stream = controller.lookup('\u0000stream');
        if (stream is JsReadableStream) return stream;
      }
      vm.throwError('TypeError', 'Illegal invocation');
    }

    vm.method(controllerProto, 'enqueue', (thisValue, args) {
      final stream = owner(thisValue);
      if (stream.closed) {
        vm.throwError(
          'TypeError',
          'Cannot enqueue a chunk into a closed readable stream',
        );
      }
      stream.queue.add(argAt(args, 0));
      _settle(stream);
      return undefined;
    }, arity: 1);
    vm.method(controllerProto, 'close', (thisValue, _) {
      final stream = owner(thisValue);
      stream.closed = true;
      _settle(stream);
      return undefined;
    });
    vm.method(controllerProto, 'error', (thisValue, args) {
      final stream = owner(thisValue);
      stream
        ..failed = true
        ..failure = argAt(args, 0)
        ..queue.clear();
      _settle(stream);
      return undefined;
    }, arity: 1);
    vm.accessor(controllerProto, 'desiredSize', (thisValue, _) {
      final stream = owner(thisValue);
      if (stream.closed) return 0;
      return 1 - stream.queue.length;
    });

    vm.accessor(
      streamProto,
      'locked',
      (thisValue, _) => self(thisValue).locked,
    );
    vm.method(streamProto, 'getReader', (thisValue, _) {
      final stream = self(thisValue);
      if (stream.locked) {
        vm.throwError('TypeError', 'ReadableStream is locked');
      }
      stream.locked = true;
      final reader = JsObject(readerProto);
      reader.put('\u0000stream', stream);
      reader.nonEnumerable = {'\u0000stream'};
      return reader;
    });
    vm.method(streamProto, 'cancel', (thisValue, args) {
      final stream = self(thisValue);
      _cancel(stream, argAt(args, 0));
      return vm.promiseResolveValue(undefined);
    });
    vm.method(streamProto, 'tee', (thisValue, _) {
      final stream = self(thisValue);
      final chunks = List<Object?>.of(stream.queue);
      stream.queue.clear();
      stream.closed = true;
      return vm.newArray([
        fromChunks(List.of(chunks)),
        fromChunks(List.of(chunks)),
      ]);
    });
    JsObject asyncIterator(Object? thisValue) {
      final stream = self(thisValue);
      stream.locked = true;
      final iterator = JsObject(vm.objectProto);
      vm.method(iterator, 'next', (_, _) => _read(stream));
      vm.method(iterator, 'return', (_, _) {
        _cancel(stream, undefined);
        return vm.promiseResolveValue(_result(undefined, done: true));
      });
      vm.method(iterator, '@@asyncIterator', (self, _) => self);
      return iterator;
    }

    vm.method(
      streamProto,
      'values',
      (thisValue, _) => asyncIterator(thisValue),
    );
    vm.method(
      streamProto,
      '@@asyncIterator',
      (thisValue, _) => asyncIterator(thisValue),
    );
    streamProto.put('@@toStringTag', 'ReadableStream');
    final from = vm.globalObject.lookup('ReadableStream');
    if (from is JsObject) {
      vm.method(
        from,
        'from',
        (_, args) => fromChunks(vm.iterableToList(argAt(args, 0))),
        arity: 1,
      );
    }
    for (final (name, proto) in [
      ('ReadableStreamDefaultReader', readerProto),
      ('ReadableStreamDefaultController', controllerProto),
    ]) {
      vm.defineConstructor(
        name,
        proto,
        (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
        (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      );
    }

    JsReadableStream readerStream(Object? thisValue) {
      if (thisValue is JsObject) {
        final stream = thisValue.lookup('\u0000stream');
        if (stream is JsReadableStream) return stream;
      }
      vm.throwError('TypeError', 'Illegal invocation');
    }

    vm.method(
      readerProto,
      'read',
      (thisValue, _) => _read(readerStream(thisValue)),
    );
    vm.method(readerProto, 'releaseLock', (thisValue, _) {
      readerStream(thisValue).locked = false;
      return undefined;
    });
    vm.method(readerProto, 'cancel', (thisValue, args) {
      _cancel(readerStream(thisValue), argAt(args, 0));
      return vm.promiseResolveValue(undefined);
    });
    vm.accessor(readerProto, 'closed', (thisValue, _) {
      final stream = readerStream(thisValue);
      if (stream.closed && stream.queue.isEmpty) {
        return vm.promiseResolveValue(undefined);
      }
      return vm.newPromise();
    });
  }

  void _cancel(JsReadableStream stream, Object? reason) {
    stream.queue.clear();
    stream.closed = true;
    final source = stream.source;
    if (source != null) {
      final cancel = vm.getProp(source, 'cancel');
      if (cancel is JsFunction) vm.callFunction(cancel, source, [reason]);
    }
    _settle(stream);
  }
}
