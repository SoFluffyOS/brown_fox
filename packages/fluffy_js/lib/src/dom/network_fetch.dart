import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_js/src/builtins/binary.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/abort_api.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/network_data.dart';
import 'package:fluffy_js/src/dom/network_streams.dart';
import 'package:fluffy_js/src/dom/url_api.dart';
import 'package:fluffy_js/src/dom/window_api.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A `Request`.
final class JsRequest extends JsObject {
  JsRequest(super.proto, this.url, this.method, this.headers, this.signal);

  final String url;
  final String method;
  final JsHeaders headers;
  final JsAbortSignal signal;
  Uint8List? body;
  var used = false;
  var credentials = 'same-origin';
  var mode = 'cors';
  var cache = 'default';
  var redirect = 'follow';
  var referrer = 'about:client';
  var referrerPolicy = '';
  var integrity = '';
  var keepalive = false;

  @override
  String get className => 'Request';
}

/// A `Response`.
final class JsResponse extends JsObject {
  JsResponse(
    super.proto,
    this.status,
    this.statusText,
    this.headers,
    this.bytes,
  );

  final int status;
  final String statusText;
  final JsHeaders headers;
  Uint8List bytes;
  var url = '';
  var redirected = false;
  var type = 'default';
  var used = false;
  var hasBody = false;
  JsReadableStream? stream;

  /// Whether the body is the [stream] handed to the constructor, read when a
  /// body method asks for it.
  var streamBacked = false;

  @override
  String get className => 'Response';
}

/// `Request`, `Response` and `fetch`.
final class FetchApi {
  FetchApi(
    this.ctx,
    this.window,
    this.data,
    this.streams,
    this.abort,
    this.exceptions,
  );

  final DomContext ctx;
  final WindowApi window;
  final NetworkData data;
  final StreamsApi streams;
  final AbortApi abort;
  final DomExceptionApi exceptions;

  late final JsObject requestProto;
  late final JsObject responseProto;

  Interpreter get vm => ctx.vm;

  static const _methods = {'DELETE', 'GET', 'HEAD', 'OPTIONS', 'POST', 'PUT'};

  static const _mimeTypes = {
    'json': 'application/json',
    'html': 'text/html',
    'htm': 'text/html',
    'css': 'text/css',
    'js': 'text/javascript',
    'mjs': 'text/javascript',
    'txt': 'text/plain',
    'xml': 'application/xml',
    'svg': 'image/svg+xml',
    'png': 'image/png',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'gif': 'image/gif',
    'webp': 'image/webp',
    'avif': 'image/avif',
    'ico': 'image/x-icon',
    'woff': 'font/woff',
    'woff2': 'font/woff2',
    'ttf': 'font/ttf',
    'otf': 'font/otf',
    'wasm': 'application/wasm',
    'pdf': 'application/pdf',
    'csv': 'text/csv',
    'md': 'text/markdown',
  };

  /// A content type for [url] from its file name, or `null`.
  static String? guessType(String url) {
    final path = Uri.tryParse(url)?.path ?? url;
    final dot = path.lastIndexOf('.');
    if (dot < 0 || path.lastIndexOf('/') > dot) return null;
    return _mimeTypes[path.substring(dot + 1).toLowerCase()];
  }

  // ───────────── building objects ─────────────

  String resolve(String url) =>
      Uri.tryParse(ctx.baseUrl)?.resolve(url).toString() ?? url;

  JsResponse newResponse(
    int status,
    String statusText,
    JsHeaders headers,
    Uint8List bytes, {
    String url = '',
    String type = 'basic',
    bool hasBody = true,
  }) => JsResponse(responseProto, status, statusText, headers, bytes)
    ..url = url
    ..type = type
    ..hasBody = hasBody;

  JsResponse fromHost(FetchResponse response, String requested) {
    final headers = data.newHeaders(response.headers);
    final bytes =
        response.bodyBytes ?? Uint8List.fromList(utf8.encode(response.body));
    if (!headers.contains('content-type')) {
      final guess = guessType(requested);
      if (guess != null) headers.set('content-type', guess);
    }
    return newResponse(
      response.status,
      response.statusText,
      headers,
      bytes,
      url: switch (response.url.isEmpty) {
        true => requested,
        false => response.url,
      },
    );
  }

  /// A response for the `data:` or `blob:` [url], or `null` when it is not
  /// one of those.
  JsResponse? local(String url) {
    if (url.startsWith('data:')) {
      final comma = url.indexOf(',');
      if (comma < 0) return null;
      final meta = url.substring(5, comma);
      final payload = url.substring(comma + 1);
      final base64Encoded = meta.endsWith(';base64');
      final type = switch (meta.replaceAll(';base64', '')) {
        '' => 'text/plain;charset=US-ASCII',
        final value => value,
      };
      final bytes = switch (base64Encoded) {
        true => Uint8List.fromList(
          base64.decode(base64.normalize(Uri.decodeComponent(payload))),
        ),
        false => Uint8List.fromList(utf8.encode(Uri.decodeComponent(payload))),
      };
      return newResponse(
        200,
        'OK',
        data.newHeaders({'content-type': type}),
        bytes,
        url: url,
      );
    }
    if (url.startsWith('blob:')) {
      final blob = data.blobUrls[url];
      if (blob == null) return null;
      return newResponse(
        200,
        'OK',
        data.newHeaders({
          if (blob.type.isNotEmpty) 'content-type': blob.type,
          'content-length': '${blob.bytes.length}',
        }),
        blob.bytes,
        url: url,
      );
    }
    return null;
  }

  // ───────────── fetch ─────────────

  JsRequest requestFrom(Object? input, Object? init) {
    final options = switch (init) {
      final JsObject object => object,
      _ => null,
    };
    Object? option(String name) {
      if (options == null) return undefined;
      return vm.getProp(options, name);
    }

    String? text(String name) {
      final value = option(name);
      if (identical(value, undefined)) return null;
      return vm.toStringValue(value);
    }

    final String url;
    var method = 'GET';
    final headers = data.newHeaders();
    Uint8List? body;
    JsAbortSignal? signal;
    JsRequest? base;
    switch (input) {
      case final JsRequest request:
        base = request;
        url = request.url;
        method = request.method;
        data.fillHeaders(headers, request.headers);
        body = request.body;
        signal = request.signal;
      case final JsUrl parsed:
        url = resolve(parsed.uri.toString());
      default:
        url = resolve(vm.toStringValue(input));
    }
    final methodOption = text('method');
    if (methodOption != null) {
      final upper = methodOption.toUpperCase();
      method = switch (_methods.contains(upper)) {
        true => upper,
        false => methodOption,
      };
    }
    final headerOption = option('headers');
    if (!identical(headerOption, undefined)) {
      headers.entries.clear();
      data.fillHeaders(headers, headerOption);
    }
    final bodyOption = option('body');
    if (!identical(bodyOption, undefined) && bodyOption != null) {
      if (method == 'GET' || method == 'HEAD') {
        vm.throwError(
          'TypeError',
          'Request with GET/HEAD method cannot have body.',
        );
      }
      final extracted = data.extractBody(bodyOption);
      if (extracted != null) {
        body = extracted.bytes;
        final type = extracted.contentType;
        if (type != null && !headers.contains('content-type')) {
          headers.set('content-type', type);
        }
      }
    }
    final own = abort.newSignal();
    final given = option('signal');
    for (final candidate in [signal, if (given is JsAbortSignal) given]) {
      if (candidate == null) continue;
      if (candidate.aborted) {
        abort.abort(own, candidate.reason);
      } else {
        candidate.algorithms.add(() => abort.abort(own, candidate.reason));
      }
    }
    final request = JsRequest(requestProto, url, method, headers, own)
      ..body = body;
    if (base != null) {
      request
        ..credentials = base.credentials
        ..mode = base.mode
        ..cache = base.cache
        ..redirect = base.redirect
        ..referrer = base.referrer
        ..referrerPolicy = base.referrerPolicy
        ..integrity = base.integrity
        ..keepalive = base.keepalive;
    }
    request
      ..credentials = text('credentials') ?? request.credentials
      ..mode = text('mode') ?? request.mode
      ..cache = text('cache') ?? request.cache
      ..redirect = text('redirect') ?? request.redirect
      ..referrer = text('referrer') ?? request.referrer
      ..referrerPolicy = text('referrerPolicy') ?? request.referrerPolicy
      ..integrity = text('integrity') ?? request.integrity;
    return request;
  }

  JsPromise fetch(Object? input, Object? init) {
    final promise = vm.newPromise();
    final JsRequest request;
    try {
      request = requestFrom(input, init);
    } on JsThrow catch (thrown) {
      vm.rejectPromise(promise, thrown.value);
      return promise;
    }
    final signal = request.signal;
    if (signal.aborted) {
      vm.rejectPromise(promise, signal.reason);
      return promise;
    }
    var done = false;
    void Function()? cancel;
    void finish(void Function() action) {
      if (done) return;
      done = true;
      if (cancel != null) signal.algorithms.remove(cancel);
      action();
    }

    cancel = () => finish(() => vm.rejectPromise(promise, signal.reason));
    signal.algorithms.add(cancel);

    final immediate = local(request.url);
    if (immediate != null ||
        request.url.startsWith('data:') ||
        request.url.startsWith('blob:')) {
      final response = immediate;
      ctx.schedule?.call(() {
        finish(() {
          if (response == null) {
            vm.rejectPromise(
              promise,
              vm.makeError('TypeError', 'Failed to fetch'),
            );
            return;
          }
          vm.resolvePromise(promise, response);
        });
      }, 0);
      return promise;
    }

    final handler = window.fetchHandler;
    if (handler == null) {
      finish(
        () => vm.rejectPromise(
          promise,
          vm.makeError('TypeError', 'Failed to fetch'),
        ),
      );
      return promise;
    }
    final body = request.body;
    final text = switch (body) {
      null => null,
      final bytes => utf8.decode(bytes, allowMalformed: true),
    };
    handler(request.url, request.method, text, request.headers.toMap()).then(
      (response) {
        window.runLater?.call(() {
          finish(() {
            final result = fromHost(response, request.url);
            vm.resolvePromise(promise, result);
          });
        });
      },
      onError: (Object error) {
        window.runLater?.call(() {
          finish(
            () => vm.rejectPromise(
              promise,
              vm.makeError('TypeError', 'Failed to fetch'),
            ),
          );
        });
      },
    );
    return promise;
  }

  // ───────────── bodies ─────────────

  Uint8List _consume(Object? self, String method, String what) {
    switch (self) {
      case final JsRequest request:
        if (request.used) {
          vm.throwError(
            'TypeError',
            "Failed to execute '$method' on '$what': body stream already read",
          );
        }
        request.used = true;
        return request.body ?? Uint8List(0);
      case final JsResponse response:
        if (response.used) {
          vm.throwError(
            'TypeError',
            "Failed to execute '$method' on '$what': body stream already read",
          );
        }
        response.used = true;
        return response.bytes;
    }
    vm.throwError('TypeError', 'Illegal invocation');
  }

  String _contentType(Object? self) => switch (self) {
    final JsRequest request => request.headers.get('content-type') ?? '',
    final JsResponse response => response.headers.get('content-type') ?? '',
    _ => '',
  };

  /// Reads every chunk of [source] and settles [promise] with the converted
  /// bytes.
  void _drain(
    JsReadableStream source,
    JsPromise promise,
    Object? Function(Uint8List bytes) convert,
  ) {
    final collected = BytesBuilder(copy: false);
    source.locked = true;
    void fail(Object? reason) {
      source.locked = false;
      vm.rejectPromise(promise, reason);
    }

    void step() {
      vm.promiseThen(
        streams.readChunk(source),
        vm.makeNative('', (_, args) {
          final result = argAt(args, 0);
          final finished = switch (result) {
            final JsObject object => vm.toBoolean(vm.getProp(object, 'done')),
            _ => true,
          };
          if (finished) {
            source.locked = false;
            try {
              vm.resolvePromise(promise, convert(collected.takeBytes()));
            } on JsThrow catch (thrown) {
              vm.rejectPromise(promise, thrown.value);
            }
            return undefined;
          }
          final chunk = vm.getProp(result, 'value');
          final bytes = vm.bytesOfBinary(chunk);
          if (bytes == null) {
            fail(
              vm.makeError(
                'TypeError',
                'Failed to read the body: a chunk is not a Uint8Array',
              ),
            );
            return undefined;
          }
          collected.add(Uint8List.fromList(bytes));
          step();
          return undefined;
        }),
        vm.makeNative('', (_, args) {
          fail(argAt(args, 0));
          return undefined;
        }),
      );
    }

    step();
  }

  void _bodyMethods(JsObject proto, String what) {
    JsPromise run(
      Object? self,
      String method,
      Object? Function(Uint8List bytes) convert,
    ) {
      final promise = vm.newPromise();
      try {
        if (self is JsResponse && self.streamBacked && !self.used) {
          final source = self.stream;
          if (source != null) {
            self.used = true;
            _drain(source, promise, convert);
            return promise;
          }
        }
        final bytes = _consume(self, method, what);
        vm.resolvePromise(promise, convert(bytes));
      } on JsThrow catch (thrown) {
        vm.rejectPromise(promise, thrown.value);
      }
      return promise;
    }

    vm.method(
      proto,
      'text',
      (thisValue, _) => run(
        thisValue,
        'text',
        (bytes) => utf8.decode(bytes, allowMalformed: true),
      ),
    );
    vm.method(
      proto,
      'json',
      (thisValue, _) => run(thisValue, 'json', (bytes) {
        final parse = vm.getProp(vm.globalObject.lookup('JSON'), 'parse');
        return vm.call1(
          parse,
          undefined,
          utf8.decode(bytes, allowMalformed: true),
        );
      }),
    );
    vm.method(
      proto,
      'arrayBuffer',
      (thisValue, _) => run(
        thisValue,
        'arrayBuffer',
        (bytes) => vm.newArrayBuffer(Uint8List.fromList(bytes)),
      ),
    );
    vm.method(
      proto,
      'bytes',
      (thisValue, _) => run(
        thisValue,
        'bytes',
        (bytes) => vm.newUint8Array(Uint8List.fromList(bytes)),
      ),
    );
    vm.method(
      proto,
      'blob',
      (thisValue, _) => run(thisValue, 'blob', (bytes) {
        final type = _contentType(
          thisValue,
        ).split(';').first.trim().toLowerCase();
        return data.newBlob(Uint8List.fromList(bytes), type);
      }),
    );
    vm.method(
      proto,
      'formData',
      (thisValue, _) => run(thisValue, 'formData', (bytes) {
        return data.parseFormData(bytes, _contentType(thisValue));
      }),
    );
    vm.accessor(
      proto,
      'bodyUsed',
      (thisValue, _) => switch (thisValue) {
        final JsRequest request => request.used,
        final JsResponse response => response.used,
        _ => false,
      },
    );
  }

  // ───────────── installation ─────────────

  void install() {
    requestProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    responseProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    _installRequest();
    _installResponse();
    vm.method(
      window.window,
      'fetch',
      (_, args) => fetch(argAt(args, 0), argAt(args, 1)),
      arity: 1,
    );
    window.window.nonEnumerable = {...?window.window.nonEnumerable, 'fetch'};
  }

  JsRequest _requestSelf(Object? value) {
    if (value is JsRequest) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  void _installRequest() {
    vm.defineConstructor(
      'Request',
      requestProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'Request': Please use the 'new' operator.",
      ),
      (args, target) {
        if (args.isEmpty) {
          vm.throwError(
            'TypeError',
            "Failed to construct 'Request': 1 argument required, but only 0 present.",
          );
        }
        final request = requestFrom(args[0], argAt(args, 1));
        request.proto = vm.prototypeFor(target, requestProto);
        return request;
      },
      arity: 1,
    );
    vm.fillOnFirstUse([requestProto], () {
      vm.accessor(
        requestProto,
        'url',
        (thisValue, _) => _requestSelf(thisValue).url,
      );
      vm.accessor(
        requestProto,
        'method',
        (thisValue, _) => _requestSelf(thisValue).method,
      );
      vm.accessor(
        requestProto,
        'headers',
        (thisValue, _) => _requestSelf(thisValue).headers,
      );
      vm.accessor(
        requestProto,
        'signal',
        (thisValue, _) => _requestSelf(thisValue).signal,
      );
      vm.accessor(
        requestProto,
        'credentials',
        (thisValue, _) => _requestSelf(thisValue).credentials,
      );
      vm.accessor(
        requestProto,
        'mode',
        (thisValue, _) => _requestSelf(thisValue).mode,
      );
      vm.accessor(
        requestProto,
        'cache',
        (thisValue, _) => _requestSelf(thisValue).cache,
      );
      vm.accessor(
        requestProto,
        'redirect',
        (thisValue, _) => _requestSelf(thisValue).redirect,
      );
      vm.accessor(
        requestProto,
        'referrer',
        (thisValue, _) => _requestSelf(thisValue).referrer,
      );
      vm.accessor(
        requestProto,
        'referrerPolicy',
        (thisValue, _) => _requestSelf(thisValue).referrerPolicy,
      );
      vm.accessor(
        requestProto,
        'integrity',
        (thisValue, _) => _requestSelf(thisValue).integrity,
      );
      vm.accessor(
        requestProto,
        'keepalive',
        (thisValue, _) => _requestSelf(thisValue).keepalive,
      );
      vm.accessor(requestProto, 'destination', (_, _) => '');
      vm.accessor(requestProto, 'body', (thisValue, _) {
        final body = _requestSelf(thisValue).body;
        if (body == null) return null;
        return streams.fromChunks([vm.newUint8Array(Uint8List.fromList(body))]);
      });
      vm.method(requestProto, 'clone', (thisValue, _) {
        final request = _requestSelf(thisValue);
        if (request.used) {
          vm.throwError(
            'TypeError',
            "Failed to execute 'clone' on 'Request': Request body is already used",
          );
        }
        return requestFrom(request, undefined);
      });
      _bodyMethods(requestProto, 'Request');
      requestProto.put('@@toStringTag', 'Request');
    });
  }

  JsResponse _responseSelf(Object? value) {
    if (value is JsResponse) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  JsResponse _build(Object? body, Object? init, JsObject proto) {
    var status = 200;
    var statusText = '';
    final headers = data.newHeaders();
    if (init is JsObject) {
      final statusValue = vm.getProp(init, 'status');
      if (!identical(statusValue, undefined)) {
        final number = vm.toNumber(statusValue);
        if (number.isNaN || number < 200 || number > 599) {
          vm.throwError(
            'RangeError',
            "Failed to construct 'Response': The status provided ($statusValue) is outside the range [200, 599].",
          );
        }
        status = number.toInt();
      }
      final textValue = vm.getProp(init, 'statusText');
      if (!identical(textValue, undefined)) {
        statusText = vm.toStringValue(textValue);
      }
      final headerValue = vm.getProp(init, 'headers');
      if (!identical(headerValue, undefined)) {
        data.fillHeaders(headers, headerValue);
      }
    }
    final extracted = switch (body) {
      null => null,
      JsReadableStream() => null,
      _ => data.extractBody(body),
    };
    final response = newResponse(
      status,
      statusText,
      headers,
      extracted?.bytes ?? Uint8List(0),
      type: 'default',
      hasBody: extracted != null || body is JsReadableStream,
    );
    if (body is JsReadableStream) {
      response
        ..stream = body
        ..streamBacked = true;
    }
    response.proto = proto;
    final type = extracted?.contentType;
    if (type != null && !headers.contains('content-type')) {
      headers.set('content-type', type);
    }
    return response;
  }

  void _installResponse() {
    final constructor = vm.defineConstructor(
      'Response',
      responseProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'Response': Please use the 'new' operator.",
      ),
      (args, target) => _build(
        argAt(args, 0),
        argAt(args, 1),
        vm.prototypeFor(target, responseProto),
      ),
    );
    vm.fillOnFirstUse([responseProto, constructor], () {
      vm.method(constructor, 'error', (_, _) {
        final response = newResponse(
          0,
          '',
          data.newHeaders(),
          Uint8List(0),
          type: 'error',
          hasBody: false,
        );
        return response;
      });
      vm.method(constructor, 'json', (_, args) {
        final stringify = vm.getProp(
          vm.globalObject.lookup('JSON'),
          'stringify',
        );
        final text = vm.call1(stringify, undefined, argAt(args, 0));
        if (text is! String) {
          vm.throwError(
            'TypeError',
            "Failed to execute 'json' on 'Response': The data is not JSON serializable",
          );
        }
        final response = _build(text, argAt(args, 1), responseProto);
        response.headers.set('content-type', 'application/json');
        return response;
      }, arity: 1);
      vm.method(constructor, 'redirect', (_, args) {
        final status = switch (argAt(args, 1)) {
          final num value => value.toInt(),
          _ => 302,
        };
        if (!const [301, 302, 303, 307, 308].contains(status)) {
          vm.throwError(
            'RangeError',
            "Failed to execute 'redirect' on 'Response': Invalid status code",
          );
        }
        final response = newResponse(
          status,
          '',
          data.newHeaders(),
          Uint8List(0),
          hasBody: false,
        );
        response.headers.set(
          'location',
          resolve(vm.toStringValue(argAt(args, 0))),
        );
        return response;
      }, arity: 1);
      vm.accessor(
        responseProto,
        'status',
        (thisValue, _) => _responseSelf(thisValue).status,
      );
      vm.accessor(responseProto, 'ok', (thisValue, _) {
        final status = _responseSelf(thisValue).status;
        return status >= 200 && status < 300;
      });
      vm.accessor(
        responseProto,
        'statusText',
        (thisValue, _) => _responseSelf(thisValue).statusText,
      );
      vm.accessor(
        responseProto,
        'headers',
        (thisValue, _) => _responseSelf(thisValue).headers,
      );
      vm.accessor(
        responseProto,
        'url',
        (thisValue, _) => _responseSelf(thisValue).url,
      );
      vm.accessor(
        responseProto,
        'redirected',
        (thisValue, _) => _responseSelf(thisValue).redirected,
      );
      vm.accessor(
        responseProto,
        'type',
        (thisValue, _) => _responseSelf(thisValue).type,
      );
      vm.accessor(responseProto, 'body', (thisValue, _) {
        final response = _responseSelf(thisValue);
        if (!response.hasBody) return null;
        return response.stream ??= streams.fromChunks([
          vm.newUint8Array(Uint8List.fromList(response.bytes)),
        ]);
      });
      vm.method(responseProto, 'clone', (thisValue, _) {
        final response = _responseSelf(thisValue);
        if (response.used) {
          vm.throwError(
            'TypeError',
            "Failed to execute 'clone' on 'Response': Response body is already used",
          );
        }
        final copy = newResponse(
          response.status,
          response.statusText,
          data.newHeaders(response.headers.toMap()),
          response.bytes,
          url: response.url,
          type: response.type,
          hasBody: response.hasBody,
        )..redirected = response.redirected;
        return copy;
      });
      _bodyMethods(responseProto, 'Response');
      responseProto.put('@@toStringTag', 'Response');
    });
  }
}
