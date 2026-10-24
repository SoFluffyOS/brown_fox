import 'dart:typed_data';

import 'package:fluffy_js/src/builtins/binary.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/abort_api.dart';
import 'package:fluffy_js/src/dom/cache_api.dart';
import 'package:fluffy_js/src/dom/compression_streams.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/event_source_api.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/network_data.dart';
import 'package:fluffy_js/src/dom/network_fetch.dart';
import 'package:fluffy_js/src/dom/network_streams.dart';
import 'package:fluffy_js/src/dom/network_xhr.dart';
import 'package:fluffy_js/src/dom/stream_writers.dart';
import 'package:fluffy_js/src/dom/window_api.dart';
import 'package:fluffy_js/src/dom/worker_api.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// Everything a page uses to reach files and servers: `fetch`, `Headers`,
/// `Request`, `Response`, `Blob`, `File`, `FormData`, streams,
/// `XMLHttpRequest` and `FileReader`.
final class NetworkApi {
  NetworkApi(this.ctx, this.window, this.targets, this.abort, this.exceptions);

  final DomContext ctx;
  final WindowApi window;
  final EventTargets targets;
  final AbortApi abort;
  final DomExceptionApi exceptions;

  late final NetworkData data;
  late final StreamsApi streams;
  late final FetchApi fetch;
  late final XhrApi xhr;

  void install() {
    data = NetworkData(ctx)..install();
    streams = StreamsApi(ctx)..install();
    final writers = StreamWriters(ctx, streams)..install();
    CompressionStreams(ctx, writers).install();
    ctx.vm.method(
      data.blobProto,
      'stream',
      (thisValue, _) => switch (thisValue) {
        final JsBlob blob => streams.fromChunks([
          ctx.vm.newUint8Array(Uint8List.fromList(blob.bytes)),
        ]),
        _ => ctx.vm.throwError('TypeError', 'Illegal invocation'),
      },
    );
    fetch = FetchApi(ctx, window, data, streams, abort, exceptions)..install();
    xhr = XhrApi(ctx, window, targets, data, fetch, exceptions)..install();
    CacheApi(ctx, fetch, data).install();
    EventSourceApi(ctx, targets, fetch).install();
    WorkerApi(ctx, targets, fetch, data).install();
    final vm = ctx.vm;
    final urlConstructor = vm.globalObject.lookup('URL');
    if (urlConstructor is JsObject) {
      vm.method(urlConstructor, 'createObjectURL', (_, args) {
        final blob = argAt(args, 0);
        if (blob is! JsBlob) {
          vm.throwError(
            'TypeError',
            "Failed to execute 'createObjectURL' on 'URL': Overload resolution failed.",
          );
        }
        return data.registerBlobUrl(blob);
      }, arity: 1);
      vm.method(urlConstructor, 'revokeObjectURL', (_, args) {
        data.blobUrls.remove(vm.toStringValue(argAt(args, 0)));
        return undefined;
      }, arity: 1);
    }
  }
}
