import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_js/src/builtins/binary.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/network_data.dart';
import 'package:fluffy_js/src/dom/network_fetch.dart';
import 'package:fluffy_js/src/dom/window_api.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// An `XMLHttpRequest`.
final class JsXhr extends JsEventTarget {
  JsXhr(super.proto, this.upload);

  final JsEventTarget upload;
  var readyState = 0;
  var status = 0;
  var statusText = '';
  var method = 'GET';
  var url = '';
  var async = true;
  var responseType = '';
  var timeout = 0;
  var withCredentials = false;
  var responseUrl = '';
  String? mimeOverride;
  final List<(String, String)> requestHeaders = [];
  JsHeaders? responseHeaders;
  Uint8List responseBytes = Uint8List(0);
  var sent = false;
  var generation = 0;

  @override
  String get className => 'XMLHttpRequest';
}

/// `XMLHttpRequest` and `FileReader`.
final class XhrApi {
  XhrApi(
    this.ctx,
    this.window,
    this.targets,
    this.data,
    this.fetch,
    this.exceptions,
  );

  final DomContext ctx;
  final WindowApi window;
  final EventTargets targets;
  final NetworkData data;
  final FetchApi fetch;
  final DomExceptionApi exceptions;

  late final JsObject xhrProto;
  late final JsObject uploadProto;
  late final JsObject readerProto;

  Interpreter get vm => ctx.vm;

  JsXhr _self(Object? value) {
    if (value is JsXhr) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  void _state(JsXhr xhr, int state) {
    xhr.readyState = state;
    targets.fire(xhr, 'readystatechange');
  }

  void _progress(JsEventTarget target, String type, int loaded, int total) {
    targets.fire(
      target,
      type,
      eventClass: 'ProgressEvent',
      properties: {
        'lengthComputable': total > 0,
        'loaded': loaded,
        'total': total,
      },
    );
  }

  void _fail(JsXhr xhr, String type) {
    xhr
      ..status = 0
      ..statusText = ''
      ..responseBytes = Uint8List(0);
    _state(xhr, 4);
    _progress(xhr, type, 0, 0);
    _progress(xhr.upload, type, 0, 0);
    _progress(xhr, 'loadend', 0, 0);
    _progress(xhr.upload, 'loadend', 0, 0);
  }

  void _complete(JsXhr xhr, JsResponse response) {
    xhr
      ..status = response.status
      ..statusText = response.statusText
      ..responseHeaders = response.headers
      ..responseBytes = response.bytes
      ..responseUrl = response.url;
    _state(xhr, 2);
    _state(xhr, 3);
    _progress(xhr, 'progress', response.bytes.length, response.bytes.length);
    _state(xhr, 4);
    _progress(xhr, 'load', response.bytes.length, response.bytes.length);
    _progress(xhr, 'loadend', response.bytes.length, response.bytes.length);
  }

  void _send(JsXhr xhr, Object? body) {
    if (xhr.readyState != 1 || xhr.sent) {
      vm.throwError(
        'InvalidStateError',
        "Failed to execute 'send' on 'XMLHttpRequest': The object's state must be OPENED.",
      );
    }
    xhr.sent = true;
    final extracted = switch (xhr.method) {
      'GET' || 'HEAD' => null,
      _ => data.extractBody(body),
    };
    final headers = <String, String>{
      for (final header in xhr.requestHeaders)
        header.$1.toLowerCase(): header.$2,
    };
    final type = extracted?.contentType;
    if (type != null && !headers.containsKey('content-type')) {
      headers['content-type'] = type;
    }
    final url = fetch.resolve(xhr.url);
    final payload = switch (extracted) {
      null => null,
      final value => utf8.decode(value.bytes, allowMalformed: true),
    };
    _progress(xhr, 'loadstart', 0, 0);
    final generation = ++xhr.generation;
    if (xhr.timeout > 0) {
      ctx.schedule?.call(() {
        final stale =
            xhr.generation != generation ||
            xhr.readyState == 4 ||
            xhr.readyState == 0;
        if (stale) return;
        xhr.generation++;
        _fail(xhr, 'timeout');
      }, xhr.timeout);
    }

    final local = fetch.local(url);
    if (local != null) {
      if (!xhr.async) {
        _complete(xhr, local);
        return;
      }
      ctx.schedule?.call(() {
        if (xhr.generation == generation) _complete(xhr, local);
      }, 0);
      return;
    }
    if (!xhr.async) {
      final sync = window.fetchSyncHandler;
      final response = sync?.call(url, xhr.method, payload, headers);
      if (response == null) {
        _fail(xhr, 'error');
        throw JsThrow(
          exceptions.make(
            'NetworkError',
            "Failed to execute 'send' on 'XMLHttpRequest': Failed to load '$url'.",
          ),
        );
      }
      _complete(xhr, fetch.fromHost(response, url));
      return;
    }
    final handler = window.fetchHandler;
    if (handler == null) {
      ctx.schedule?.call(() {
        if (xhr.generation == generation) _fail(xhr, 'error');
      }, 0);
      return;
    }
    handler(url, xhr.method, payload, headers).then(
      (response) {
        window.runLater?.call(() {
          if (xhr.generation != generation) return;
          _complete(xhr, fetch.fromHost(response, url));
        });
      },
      onError: (Object error) {
        window.runLater?.call(() {
          if (xhr.generation != generation) return;
          _fail(xhr, 'error');
        });
      },
    );
  }

  Object? _response(JsXhr xhr) {
    if (xhr.readyState != 4) {
      return switch (xhr.responseType) {
        '' || 'text' => '',
        _ => null,
      };
    }
    final text = utf8.decode(xhr.responseBytes, allowMalformed: true);
    switch (xhr.responseType) {
      case '' || 'text':
        return text;
      case 'json':
        try {
          final parse = vm.getProp(vm.globalObject.lookup('JSON'), 'parse');
          return vm.call1(parse, undefined, text);
        } on JsThrow {
          return null;
        }
      case 'arraybuffer':
        return vm.newArrayBuffer(Uint8List.fromList(xhr.responseBytes));
      case 'blob':
        final type = (xhr.responseHeaders?.get('content-type') ?? '')
            .split(';')
            .first
            .trim();
        return data.newBlob(Uint8List.fromList(xhr.responseBytes), type);
      case 'document':
        final parser = vm.globalObject.lookup('DOMParser');
        if (parser is JsObject) {
          final instance = vm.construct(parser, const []);
          final parse = vm.getProp(instance, 'parseFromString');
          if (parse is JsFunction) {
            return vm.call2(parse, instance, text, 'text/html');
          }
        }
        return null;
    }
    return null;
  }

  void install() {
    _installXhr();
    _installFileReader();
  }

  void _installXhr() {
    uploadProto = JsObject(targets.proto)..hidesFromEnumeration = true;
    xhrProto = JsObject(targets.proto)..hidesFromEnumeration = true;
    final constructor = vm.defineConstructor(
      'XMLHttpRequest',
      xhrProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'XMLHttpRequest': Please use the 'new' operator.",
      ),
      (_, target) => JsXhr(
        vm.prototypeFor(target, xhrProto),
        JsEventTarget(uploadProto),
      ),
    );
    const states = {
      'UNSENT': 0,
      'OPENED': 1,
      'HEADERS_RECEIVED': 2,
      'LOADING': 3,
      'DONE': 4,
    };
    states.forEach((name, value) {
      constructor.put(name, value);
      xhrProto.put(name, value);
    });
    vm.defineConstructor(
      'XMLHttpRequestUpload',
      uploadProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    vm.defineConstructor(
      'XMLHttpRequestEventTarget',
      JsObject(targets.proto)..hidesFromEnumeration = true,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    vm.fillOnFirstUse([xhrProto], () {
      vm.accessor(
        xhrProto,
        'readyState',
        (thisValue, _) => _self(thisValue).readyState,
      );
      vm.accessor(
        xhrProto,
        'status',
        (thisValue, _) => _self(thisValue).status,
      );
      vm.accessor(
        xhrProto,
        'statusText',
        (thisValue, _) => _self(thisValue).statusText,
      );
      vm.accessor(
        xhrProto,
        'responseURL',
        (thisValue, _) => _self(thisValue).responseUrl,
      );
      vm.accessor(
        xhrProto,
        'upload',
        (thisValue, _) => _self(thisValue).upload,
      );
      vm.accessor(xhrProto, 'responseXML', (thisValue, _) {
        final xhr = _self(thisValue);
        if (xhr.readyState != 4) return null;
        final type = xhr.responseHeaders?.get('content-type') ?? '';
        if (!type.contains('xml') && !type.contains('html')) return null;
        final parser = vm.globalObject.lookup('DOMParser');
        if (parser is! JsObject) return null;
        final instance = vm.construct(parser, const []);
        final parse = vm.getProp(instance, 'parseFromString');
        if (parse is! JsFunction) return null;
        return vm.call2(
          parse,
          instance,
          utf8.decode(xhr.responseBytes, allowMalformed: true),
          'text/html',
        );
      });
      vm.accessor(xhrProto, 'responseText', (thisValue, _) {
        final xhr = _self(thisValue);
        if (xhr.responseType != '' && xhr.responseType != 'text') {
          vm.throwError(
            'InvalidStateError',
            "Failed to read the 'responseText' property from 'XMLHttpRequest': The value is only accessible if the object's 'responseType' is '' or 'text'.",
          );
        }
        return _response(xhr);
      });
      vm.accessor(
        xhrProto,
        'response',
        (thisValue, _) => _response(_self(thisValue)),
      );
      vm.accessor(
        xhrProto,
        'responseType',
        (thisValue, _) => _self(thisValue).responseType,
        (thisValue, args) {
          final value = vm.toStringValue(argAt(args, 0));
          if (const [
            '',
            'arraybuffer',
            'blob',
            'document',
            'json',
            'text',
          ].contains(value)) {
            _self(thisValue).responseType = value;
          }
          return undefined;
        },
      );
      vm.accessor(
        xhrProto,
        'timeout',
        (thisValue, _) => _self(thisValue).timeout,
        (thisValue, args) {
          _self(thisValue).timeout = vm.toNumber(argAt(args, 0)).toInt();
          return undefined;
        },
      );
      vm.accessor(
        xhrProto,
        'withCredentials',
        (thisValue, _) => _self(thisValue).withCredentials,
        (thisValue, args) {
          _self(thisValue).withCredentials = vm.toBoolean(argAt(args, 0));
          return undefined;
        },
      );
      vm.method(xhrProto, 'open', (thisValue, args) {
        final xhr = _self(thisValue);
        if (args.length < 2) {
          vm.throwError(
            'TypeError',
            "Failed to execute 'open' on 'XMLHttpRequest': 2 arguments required, but only ${args.length} present.",
          );
        }
        xhr
          ..method = vm.toStringValue(args[0]).toUpperCase()
          ..url = vm.toStringValue(args[1])
          ..async = args.length < 3 || vm.toBoolean(args[2])
          ..requestHeaders.clear()
          ..sent = false
          ..status = 0
          ..statusText = ''
          ..responseBytes = Uint8List(0)
          ..responseHeaders = null;
        xhr.generation++;
        _state(xhr, 1);
        return undefined;
      }, arity: 2);
      vm.method(xhrProto, 'setRequestHeader', (thisValue, args) {
        final xhr = _self(thisValue);
        if (xhr.readyState != 1 || xhr.sent) {
          vm.throwError(
            'InvalidStateError',
            "Failed to execute 'setRequestHeader' on 'XMLHttpRequest': The object's state must be OPENED.",
          );
        }
        xhr.requestHeaders.add((
          vm.toStringValue(argAt(args, 0)),
          vm.toStringValue(argAt(args, 1)),
        ));
        return undefined;
      }, arity: 2);
      vm.method(xhrProto, 'send', (thisValue, args) {
        _send(_self(thisValue), argAt(args, 0));
        return undefined;
      });
      vm.method(xhrProto, 'abort', (thisValue, _) {
        final xhr = _self(thisValue);
        xhr.generation++;
        if (xhr.readyState == 1 && xhr.sent ||
            xhr.readyState == 2 ||
            xhr.readyState == 3) {
          _state(xhr, 4);
          _progress(xhr, 'abort', 0, 0);
          _progress(xhr, 'loadend', 0, 0);
        }
        xhr.readyState = 0;
        return undefined;
      });
      vm.method(xhrProto, 'getResponseHeader', (thisValue, args) {
        final xhr = _self(thisValue);
        if (xhr.readyState < 2) return null;
        return xhr.responseHeaders?.get(vm.toStringValue(argAt(args, 0)));
      }, arity: 1);
      vm.method(xhrProto, 'getAllResponseHeaders', (thisValue, _) {
        final xhr = _self(thisValue);
        final headers = xhr.responseHeaders;
        if (xhr.readyState < 2 || headers == null) return '';
        return headers
            .sorted()
            .map((entry) => '${entry.$1}: ${entry.$2}\r\n')
            .join();
      });
      vm.method(xhrProto, 'overrideMimeType', (thisValue, args) {
        _self(thisValue).mimeOverride = vm.toStringValue(argAt(args, 0));
        return undefined;
      }, arity: 1);
      xhrProto.put('@@toStringTag', 'XMLHttpRequest');
    });
  }

  // ───────────── FileReader ─────────────

  void _installFileReader() {
    readerProto = JsObject(targets.proto)..hidesFromEnumeration = true;
    final constructor = vm.defineConstructor(
      'FileReader',
      readerProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'FileReader': Please use the 'new' operator.",
      ),
      (_, target) {
        final reader = JsEventTarget(vm.prototypeFor(target, readerProto));
        reader
          ..put('\u0000state', 0)
          ..put('\u0000result', null)
          ..put('\u0000error', null)
          ..put('\u0000job', 0)
          ..nonEnumerable = {
            '\u0000state',
            '\u0000result',
            '\u0000error',
            '\u0000job',
          };
        return reader;
      },
    );
    const states = {'EMPTY': 0, 'LOADING': 1, 'DONE': 2};
    states.forEach((name, value) {
      constructor.put(name, value);
      readerProto.put(name, value);
    });
    vm.fillOnFirstUse([readerProto], () {
      JsEventTarget self(Object? value) {
        if (value is JsEventTarget) return value;
        vm.throwError('TypeError', 'Illegal invocation');
      }

      vm.accessor(
        readerProto,
        'readyState',
        (thisValue, _) => self(thisValue).lookup('\u0000state'),
      );
      vm.accessor(
        readerProto,
        'result',
        (thisValue, _) => self(thisValue).lookup('\u0000result'),
      );
      vm.accessor(
        readerProto,
        'error',
        (thisValue, _) => self(thisValue).lookup('\u0000error'),
      );

      void read(
        Object? thisValue,
        List<Object?> args,
        Object? Function(Uint8List bytes, String type) convert,
      ) {
        final reader = self(thisValue);
        final blob = argAt(args, 0);
        if (blob is! JsBlob) {
          vm.throwError(
            'TypeError',
            "Failed to execute 'read' on 'FileReader': parameter 1 is not of type 'Blob'.",
          );
        }
        if (reader.lookup('\u0000state') == 1) {
          vm.throwError(
            'InvalidStateError',
            "Failed to execute 'read' on 'FileReader': The object is already busy reading Blobs.",
          );
        }
        final job = (reader.lookup('\u0000job') as num) + 1;
        reader
          ..put('\u0000job', job)
          ..put('\u0000state', 1)
          ..put('\u0000result', null);
        final size = blob.bytes.length;
        ctx.schedule?.call(() {
          if (reader.lookup('\u0000job') != job) return;
          _progress(reader, 'loadstart', 0, size);
          ctx.schedule?.call(() {
            if (reader.lookup('\u0000job') != job) return;
            reader
              ..put('\u0000result', convert(blob.bytes, blob.type))
              ..put('\u0000state', 2);
            _progress(reader, 'progress', size, size);
            _progress(reader, 'load', size, size);
            _progress(reader, 'loadend', size, size);
          }, 0);
        }, 0);
      }

      vm.method(readerProto, 'readAsText', (thisValue, args) {
        read(
          thisValue,
          args,
          (bytes, _) => utf8.decode(bytes, allowMalformed: true),
        );
        return undefined;
      }, arity: 1);
      vm.method(readerProto, 'readAsArrayBuffer', (thisValue, args) {
        read(
          thisValue,
          args,
          (bytes, _) => vm.newArrayBuffer(Uint8List.fromList(bytes)),
        );
        return undefined;
      }, arity: 1);
      vm.method(readerProto, 'readAsBinaryString', (thisValue, args) {
        read(thisValue, args, (bytes, _) => latin1.decode(bytes));
        return undefined;
      }, arity: 1);
      vm.method(readerProto, 'readAsDataURL', (thisValue, args) {
        read(thisValue, args, (bytes, type) {
          final mime = switch (type.isEmpty) {
            true => 'application/octet-stream',
            false => type,
          };
          return 'data:$mime;base64,${base64.encode(bytes)}';
        });
        return undefined;
      }, arity: 1);
      vm.method(readerProto, 'abort', (thisValue, _) {
        final reader = self(thisValue);
        if (reader.lookup('\u0000state') != 1) return undefined;
        reader
          ..put('\u0000job', (reader.lookup('\u0000job') as num) + 1)
          ..put('\u0000state', 2)
          ..put('\u0000result', null);
        _progress(reader, 'abort', 0, 0);
        _progress(reader, 'loadend', 0, 0);
        return undefined;
      });
      readerProto.put('@@toStringTag', 'FileReader');
    });
  }
}
