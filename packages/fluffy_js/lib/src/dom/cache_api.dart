import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/network_data.dart';
import 'package:fluffy_js/src/dom/network_fetch.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// One request and response a [JsCache] holds.
final class CacheEntry {
  CacheEntry(this.request, this.response);

  final JsRequest request;
  final JsResponse response;
}

/// A named `Cache`. Everything lives in memory for the life of the page.
final class JsCache extends JsObject {
  JsCache(super.proto, this.name);

  final String name;
  final List<CacheEntry> entries = [];

  @override
  String get className => 'Cache';
}

/// `caches` and `Cache`: the Cache API over in-memory storage.
final class CacheApi {
  CacheApi(this.ctx, this.fetch, this.data);

  final DomContext ctx;
  final FetchApi fetch;
  final NetworkData data;

  late final JsObject storageProto;
  late final JsObject cacheProto;
  final Map<String, JsCache> _caches = {};

  Interpreter get vm => ctx.vm;

  void install() {
    storageProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    cacheProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    for (final (name, proto) in [
      ('CacheStorage', storageProto),
      ('Cache', cacheProto),
    ]) {
      vm.defineConstructor(
        name,
        proto,
        (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
        (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      );
      proto.put('@@toStringTag', name);
      proto.nonEnumerable = {...?proto.nonEnumerable, '@@toStringTag'};
    }
    vm
      ..fillOnFirstUse([storageProto], _installStorage)
      ..fillOnFirstUse([cacheProto], _installCache);
    vm.globalObject.put('caches', JsObject(storageProto));
  }

  // ───────────── helpers ─────────────

  JsPromise _resolved(Object? value) {
    final promise = vm.newPromise();
    vm.resolvePromise(promise, value);
    return promise;
  }

  JsPromise _rejected(Object? reason) {
    final promise = vm.newPromise();
    vm.rejectPromise(promise, reason);
    return promise;
  }

  /// Runs [body] and wraps its result in a promise, turning a thrown error
  /// into a rejection.
  JsPromise _settle(Object? Function() body) {
    try {
      return _resolved(body());
    } on JsThrow catch (thrown) {
      return _rejected(thrown.value);
    }
  }

  JsCache _cache(Object? value) {
    if (value is JsCache) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  String _withoutFragment(String url) {
    final hash = url.indexOf('#');
    return switch (hash < 0) {
      true => url,
      false => url.substring(0, hash),
    };
  }

  String _withoutSearch(String url) {
    final bare = _withoutFragment(url);
    final query = bare.indexOf('?');
    return switch (query < 0) {
      true => bare,
      false => bare.substring(0, query),
    };
  }

  bool _flag(Object? options, String name) => switch (options) {
    final JsObject object => vm.toBoolean(vm.getProp(object, name)),
    _ => false,
  };

  /// Whether [entry] answers [request] under the lookup [options].
  bool _matches(CacheEntry entry, JsRequest request, Object? options) {
    final ignoreSearch = _flag(options, 'ignoreSearch');
    final ignoreMethod = _flag(options, 'ignoreMethod');
    if (!ignoreMethod && request.method != 'GET' && request.method != 'HEAD') {
      return false;
    }
    final stored = entry.request.url;
    final wanted = request.url;
    return switch (ignoreSearch) {
      true => _withoutSearch(stored) == _withoutSearch(wanted),
      false => _withoutFragment(stored) == _withoutFragment(wanted),
    };
  }

  JsResponse _copy(JsResponse response) => fetch.newResponse(
    response.status,
    response.statusText,
    data.newHeaders(response.headers.toMap()),
    response.bytes,
    url: response.url,
    type: response.type,
    hasBody: response.hasBody,
  )..redirected = response.redirected;

  List<CacheEntry> _find(JsCache cache, Object? input, Object? options) {
    if (input == null || identical(input, undefined)) {
      return List.of(cache.entries);
    }
    final request = fetch.requestFrom(input, undefined);
    return [
      for (final entry in cache.entries)
        if (_matches(entry, request, options)) entry,
    ];
  }

  // ───────────── caches ─────────────

  void _installStorage() {
    vm.method(storageProto, 'open', (_, args) {
      final name = vm.toStringValue(argAt(args, 0));
      final cache = _caches.putIfAbsent(name, () => JsCache(cacheProto, name));
      return _resolved(cache);
    }, arity: 1);
    vm.method(
      storageProto,
      'has',
      (_, args) =>
          _resolved(_caches.containsKey(vm.toStringValue(argAt(args, 0)))),
      arity: 1,
    );
    vm.method(
      storageProto,
      'delete',
      (_, args) => _resolved(
        _caches.remove(vm.toStringValue(argAt(args, 0))) != null,
      ),
      arity: 1,
    );
    vm.method(
      storageProto,
      'keys',
      (_, _) => _resolved(vm.newArray([..._caches.keys])),
    );
    vm.method(storageProto, 'match', (_, args) {
      final options = argAt(args, 1);
      final wanted = switch (options) {
        final JsObject object => vm.getProp(object, 'cacheName'),
        _ => undefined,
      };
      return _settle(() {
        for (final cache in _caches.values) {
          if (!identical(wanted, undefined) &&
              cache.name != vm.toStringValue(wanted)) {
            continue;
          }
          final found = _find(cache, argAt(args, 0), options);
          if (found.isNotEmpty) return _copy(found.first.response);
        }
        return undefined;
      });
    }, arity: 1);
  }

  // ───────────── cache ─────────────

  void _installCache() {
    vm.method(cacheProto, 'put', (thisValue, args) {
      final cache = _cache(thisValue);
      return _settle(() {
        _store(cache, argAt(args, 0), argAt(args, 1));
        return undefined;
      });
    }, arity: 2);
    vm.method(cacheProto, 'add', (thisValue, args) {
      final cache = _cache(thisValue);
      return _fetchAndStore(cache, [argAt(args, 0)]);
    }, arity: 1);
    vm.method(cacheProto, 'addAll', (thisValue, args) {
      final cache = _cache(thisValue);
      final requests = vm.listFrom(argAt(args, 0));
      return _fetchAndStore(cache, requests);
    }, arity: 1);
    vm.method(cacheProto, 'match', (thisValue, args) {
      final cache = _cache(thisValue);
      return _settle(() {
        final found = _find(cache, argAt(args, 0), argAt(args, 1));
        if (found.isEmpty) return undefined;
        return _copy(found.first.response);
      });
    }, arity: 1);
    vm.method(cacheProto, 'matchAll', (thisValue, args) {
      final cache = _cache(thisValue);
      return _settle(
        () => vm.newArray([
          for (final entry in _find(cache, argAt(args, 0), argAt(args, 1)))
            _copy(entry.response),
        ]),
      );
    });
    vm.method(cacheProto, 'delete', (thisValue, args) {
      final cache = _cache(thisValue);
      return _settle(() {
        final found = _find(cache, argAt(args, 0), argAt(args, 1));
        found.forEach(cache.entries.remove);
        return found.isNotEmpty;
      });
    }, arity: 1);
    vm.method(cacheProto, 'keys', (thisValue, args) {
      final cache = _cache(thisValue);
      return _settle(
        () => vm.newArray([
          for (final entry in _find(cache, argAt(args, 0), argAt(args, 1)))
            entry.request,
        ]),
      );
    });
  }

  void _store(JsCache cache, Object? input, Object? response) {
    final request = fetch.requestFrom(input, undefined);
    if (response is! JsResponse) {
      vm.throwError(
        'TypeError',
        "Failed to execute 'put' on 'Cache': parameter 2 is not of type 'Response'.",
      );
    }
    if (request.method != 'GET') {
      vm.throwError(
        'TypeError',
        "Failed to execute 'put' on 'Cache': Request method '${request.method}' is unsupported",
      );
    }
    if (response.status == 206) {
      vm.throwError(
        'TypeError',
        "Failed to execute 'put' on 'Cache': Partial response (status code 206) is unsupported",
      );
    }
    if (response.used) {
      vm.throwError(
        'TypeError',
        "Failed to execute 'put' on 'Cache': Response body is already used",
      );
    }
    final stored = _copy(response);
    cache.entries.removeWhere(
      (entry) =>
          _withoutFragment(entry.request.url) == _withoutFragment(request.url),
    );
    cache.entries.add(CacheEntry(request, stored));
  }

  /// Fetches each of [inputs] and stores the answers once all have arrived.
  JsPromise _fetchAndStore(JsCache cache, List<Object?> inputs) {
    final result = vm.newPromise();
    final pending = <(JsRequest, JsResponse)>[];
    var remaining = inputs.length;
    if (remaining == 0) {
      vm.resolvePromise(result, undefined);
      return result;
    }
    var failed = false;
    void fail(Object? reason) {
      if (failed) return;
      failed = true;
      vm.rejectPromise(result, reason);
    }

    for (final input in inputs) {
      final JsRequest request;
      try {
        request = fetch.requestFrom(input, undefined);
      } on JsThrow catch (thrown) {
        fail(thrown.value);
        continue;
      }
      vm.promiseThen(
        fetch.fetch(request, undefined),
        vm.makeNative('', (_, values) {
          final response = argAt(values, 0);
          final accepted =
              response is JsResponse &&
              response.status >= 200 &&
              response.status <= 299;
          if (!accepted) {
            fail(
              vm.makeError(
                'TypeError',
                "Failed to execute 'addAll' on 'Cache': Request failed",
              ),
            );
            return undefined;
          }
          pending.add((request, response));
          remaining--;
          if (remaining == 0 && !failed) {
            for (final (stored, answer) in pending) {
              cache.entries.removeWhere(
                (entry) =>
                    _withoutFragment(entry.request.url) ==
                    _withoutFragment(stored.url),
              );
              cache.entries.add(CacheEntry(stored, _copy(answer)));
            }
            vm.resolvePromise(result, undefined);
          }
          return undefined;
        }),
        vm.makeNative('', (_, reasons) {
          fail(argAt(reasons, 0));
          return undefined;
        }),
      );
    }
    return result;
  }
}
