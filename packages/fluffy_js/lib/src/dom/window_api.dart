import 'dart:convert';
import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/style_api.dart';
import 'package:fluffy_js/src/dom/timers.dart';
import 'package:fluffy_js/src/dom/url_parts.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A reply to a script's `fetch`.
final class FetchResponse {
  const FetchResponse({
    required this.status,
    required this.body,
    this.statusText = '',
    this.headers = const {},
    this.url = '',
  });

  final int status;
  final String statusText;
  final String body;
  final Map<String, String> headers;
  final String url;
}

/// Resolves `fetch(url, ...)` for the host, for instance from local files.
typedef FetchHandler =
    Future<FetchResponse> Function(
      String url,
      String method,
      String? body,
      Map<String, String> headers,
    );

/// `localStorage` and `sessionStorage`.
final class JsStorage extends JsObject {
  JsStorage(super.proto, this.items, this.onChange);

  final Map<String, String> items;
  final void Function() onChange;

  @override
  String get className => 'Storage';

  @override
  Object? lookup(String key) {
    final own = super.lookup(key);
    if (!identical(own, missing)) return own;
    final value = items[key];
    if (value == null) return missing;
    return value;
  }

  @override
  void put(String key, Object? value) {
    items[key] = switch (value) {
      final String text => text,
      _ => '$value',
    };
    onChange();
  }

  @override
  bool delete(String key) {
    items.remove(key);
    onChange();
    return true;
  }

  @override
  bool hasOwn(String key) => items.containsKey(key);

  @override
  List<String> ownKeys() => items.keys.toList();
}

final class JsUrl extends JsObject {
  JsUrl(super.proto, this.uri);

  Uri uri;

  @override
  String get className => 'URL';
}

final class JsSearchParams extends JsObject {
  JsSearchParams(super.proto, this.pairs);

  final List<(String, String)> pairs;

  @override
  String get className => 'URLSearchParams';

  String serialize() => pairs
      .map(
        (pair) =>
            '${Uri.encodeQueryComponent(pair.$1)}=${Uri.encodeQueryComponent(pair.$2)}',
      )
      .join('&');
}

/// The browser-global objects a page's scripts expect around the DOM.
final class WindowApi {
  WindowApi(this.ctx, this.timers, {required this.clock});

  final DomContext ctx;
  final TimerQueue timers;
  final double Function() clock;

  /// Host hook for `fetch`.
  FetchHandler? fetchHandler;

  /// Runs [action] as its own task, for results arriving from Dart futures.
  void Function(void Function() action)? runLater;

  /// Persisted storage contents the host may load and save.
  final Map<String, String> local = {};
  final Map<String, String> session = {};

  /// Called when `localStorage` changes, so a host can persist it.
  void Function()? onLocalStorageChanged;

  /// Source of `matchMedia` answers.
  MediaEnvironment Function()? mediaEnvironment;

  /// Computed style objects, created by the style API.
  JsObject Function(int node)? computedStyleOf;

  late final JsObject storageProto = JsObject(vm.objectProto)
    ..hidesFromEnumeration = true;
  late final JsObject urlProto = JsObject(vm.objectProto)
    ..hidesFromEnumeration = true;
  late final JsObject paramsProto = JsObject(vm.objectProto)
    ..hidesFromEnumeration = true;

  Interpreter get vm => ctx.vm;
  JsObject get window => vm.globalObject;

  void install() {
    window.put('window', window);
    window.put('self', window);
    window.put('top', window);
    window.put('parent', window);
    window.put('frames', window);
    window.put('document', ctx.wrap(0));
    _viewport();
    _timers();
    _dialogs();
    _location();
    _navigator();
    _storage();
    _performance();
    _media();
    _url();
    _stubs();
    _encoding();
    _fetch();
  }

  Object? _arg(List<Object?> args, int index) => argAt(args, index);

  void _viewport() {
    final env = ctx.environment;
    void getter(String name, Object? Function() read) {
      window.put(
        name,
        Accessor(getter: vm.makeNative('get $name', (_, _) => read())),
      );
    }

    getter('innerWidth', () => env.viewportWidth.round());
    getter('innerHeight', () => env.viewportHeight.round());
    getter('outerWidth', () => env.viewportWidth.round());
    getter('outerHeight', () => env.viewportHeight.round());
    getter('scrollY', () => env.scrollY);
    getter('pageYOffset', () => env.scrollY);
    getter('scrollX', () => 0);
    getter('pageXOffset', () => 0);
    window.put('devicePixelRatio', 1);
    vm.method(window, 'scrollTo', (_, args) {
      final first = _arg(args, 0);
      final top = switch (first) {
        final JsObject options => vm.getProp(options, 'top'),
        _ => _arg(args, 1),
      };
      env.scrollTo(vm.toNumber(top).toDouble());
      return undefined;
    });
    vm.method(window, 'scroll', (_, args) {
      final first = _arg(args, 0);
      final top = switch (first) {
        final JsObject options => vm.getProp(options, 'top'),
        _ => _arg(args, 1),
      };
      env.scrollTo(vm.toNumber(top).toDouble());
      return undefined;
    });
    vm.method(window, 'scrollBy', (_, args) {
      final first = _arg(args, 0);
      final top = switch (first) {
        final JsObject options => vm.getProp(options, 'top'),
        _ => _arg(args, 1),
      };
      env.scrollTo(env.scrollY + vm.toNumber(top).toDouble());
      return undefined;
    });
    vm.method(window, 'getComputedStyle', (_, args) {
      final node = ctx.requireNode(_arg(args, 0));
      return computedStyleOf?.call(node) ?? vm.newObject();
    });
    vm.method(window, 'focus', (_, _) => undefined);
    vm.method(window, 'blur', (_, _) => undefined);
    vm.method(window, 'print', (_, _) => undefined);
    vm.method(window, 'close', (_, _) => undefined);
    vm.method(window, 'open', (_, args) {
      final url = _arg(args, 0);
      if (url is String) env.navigate(url);
      return null;
    });
    vm.method(window, 'getSelection', (_, _) => null);
  }

  void _timers() {
    vm.method(window, 'setTimeout', (_, args) {
      final callback = _arg(args, 0);
      return timers.setTimeout(
        callback,
        vm.toNumber(_arg(args, 1)),
        args.skip(2).toList(),
        repeat: false,
      );
    });
    vm.method(window, 'setInterval', (_, args) {
      final callback = _arg(args, 0);
      return timers.setTimeout(
        callback,
        vm.toNumber(_arg(args, 1)),
        args.skip(2).toList(),
        repeat: true,
      );
    });
    vm.method(
      window,
      'setImmediate',
      (_, args) => timers.setTimeout(
        _arg(args, 0),
        0,
        args.skip(1).toList(),
        repeat: false,
      ),
    );
    vm.method(window, 'clearTimeout', (_, args) {
      timers.clear(_arg(args, 0));
      return undefined;
    });
    vm.method(window, 'clearInterval', (_, args) {
      timers.clear(_arg(args, 0));
      return undefined;
    });
    vm.method(
      window,
      'requestAnimationFrame',
      (_, args) => timers.requestFrame(_arg(args, 0)),
    );
    vm.method(window, 'cancelAnimationFrame', (_, args) {
      timers.cancelFrame(_arg(args, 0));
      return undefined;
    });
    vm.method(window, 'requestIdleCallback', (_, args) {
      final callback = _arg(args, 0);
      return timers.setTimeout(callback, 1, const [], repeat: false);
    });
    vm.method(window, 'cancelIdleCallback', (_, args) {
      timers.clear(_arg(args, 0));
      return undefined;
    });
  }

  void _dialogs() {
    final env = ctx.environment;
    vm.method(window, 'alert', (_, args) {
      env.alert(vm.toStringValue(_arg(args, 0)));
      return undefined;
    });
    vm.method(
      window,
      'confirm',
      (_, args) => env.confirm(vm.toStringValue(_arg(args, 0))),
    );
    vm.method(window, 'prompt', (_, args) {
      final defaultValue = switch (_arg(args, 1)) {
        final String text => text,
        _ => '',
      };
      return env.prompt(vm.toStringValue(_arg(args, 0)), defaultValue);
    });
  }

  void _location() {
    final location = vm.newObject();
    window.put('location', location);
    ctx.document.put('location', location);
    Uri uri() => Uri.tryParse(ctx.baseUrl) ?? Uri.parse('about:blank');
    void field(
      String name,
      String Function(Uri) read, {
      void Function(String)? write,
    }) {
      vm.accessor(
        location,
        name,
        (_, _) => read(uri()),
        write == null
            ? null
            : (_, args) {
                write(vm.toStringValue(_arg(args, 0)));
                return undefined;
              },
      );
    }

    field('href', UrlParts.href, write: ctx.environment.navigate);
    field('origin', UrlParts.origin);
    field('protocol', UrlParts.protocol);
    field('host', UrlParts.host);
    field('hostname', (value) => value.host);
    field('port', UrlParts.port);
    field('pathname', UrlParts.pathname);
    field('search', UrlParts.search);
    field(
      'hash',
      (value) => value.hasFragment ? '#${value.fragment}' : '',
      write: (fragment) {
        ctx.baseUrl = uri()
            .replace(
              fragment: fragment.startsWith('#')
                  ? fragment.substring(1)
                  : fragment,
            )
            .toString();
      },
    );
    vm.method(location, 'assign', (_, args) {
      ctx.environment.navigate(vm.toStringValue(_arg(args, 0)));
      return undefined;
    });
    vm.method(location, 'replace', (_, args) {
      ctx.environment.navigate(vm.toStringValue(_arg(args, 0)));
      return undefined;
    });
    vm.method(location, 'reload', (_, _) {
      ctx.environment.navigate(ctx.baseUrl);
      return undefined;
    });
    vm.method(location, 'toString', (_, _) => ctx.baseUrl);
    final history = vm.newObject();
    window.put('history', history);
    final entries = <Object?>[];
    vm.method(history, 'pushState', (_, args) {
      entries.add(_arg(args, 0));
      final url = _arg(args, 2);
      if (url is String) ctx.baseUrl = uri().resolve(url).toString();
      return undefined;
    });
    vm.method(history, 'replaceState', (_, args) {
      final url = _arg(args, 2);
      if (url is String) ctx.baseUrl = uri().resolve(url).toString();
      return undefined;
    });
    vm.method(history, 'back', (_, _) => undefined);
    vm.method(history, 'forward', (_, _) => undefined);
    vm.method(history, 'go', (_, _) => undefined);
    vm.accessor(history, 'length', (_, _) => entries.length + 1);
    vm.accessor(
      history,
      'state',
      (_, _) => entries.isEmpty ? null : entries.last,
    );
  }

  void _navigator() {
    final navigator = vm.newObject();
    window.put('navigator', navigator);
    navigator.put(
      'userAgent',
      'Mozilla/5.0 (X11; Linux x86_64) Lumide/1.0 HtmlPreview',
    );
    navigator.put('language', 'en-US');
    navigator.put('languages', vm.newArray(['en-US', 'en']));
    navigator.put('platform', 'Linux x86_64');
    navigator.put('vendor', 'Lumide');
    navigator.put('onLine', true);
    navigator.put('cookieEnabled', true);
    navigator.put('hardwareConcurrency', 4);
    navigator.put('maxTouchPoints', 0);
    final clipboard = vm.newObject();
    navigator.put('clipboard', clipboard);
    vm.method(
      clipboard,
      'writeText',
      (_, _) => vm.promiseResolveValue(undefined),
    );
    vm.method(clipboard, 'readText', (_, _) => vm.promiseResolveValue(''));
    final screen = vm.newObject();
    window.put('screen', screen);
    vm.accessor(
      screen,
      'width',
      (_, _) => ctx.environment.viewportWidth.round(),
    );
    vm.accessor(
      screen,
      'height',
      (_, _) => ctx.environment.viewportHeight.round(),
    );
    vm.accessor(
      screen,
      'availWidth',
      (_, _) => ctx.environment.viewportWidth.round(),
    );
    vm.accessor(
      screen,
      'availHeight',
      (_, _) => ctx.environment.viewportHeight.round(),
    );
    screen.put('colorDepth', 24);
  }

  void _storage() {
    for (final name in const [
      'getItem',
      'setItem',
      'removeItem',
      'clear',
      'key',
    ]) {
      storageProto.nonEnumerable = {...?storageProto.nonEnumerable, name};
    }
    JsStorage self(Object? value) => value as JsStorage;
    vm.method(
      storageProto,
      'getItem',
      (thisValue, args) =>
          self(thisValue).items[vm.toStringValue(_arg(args, 0))],
      arity: 1,
    );
    vm.method(storageProto, 'setItem', (thisValue, args) {
      self(
        thisValue,
      ).put(vm.toStringValue(_arg(args, 0)), vm.toStringValue(_arg(args, 1)));
      return undefined;
    }, arity: 2);
    vm.method(storageProto, 'removeItem', (thisValue, args) {
      self(thisValue).delete(vm.toStringValue(_arg(args, 0)));
      return undefined;
    }, arity: 1);
    vm.method(storageProto, 'clear', (thisValue, _) {
      self(thisValue).items.clear();
      self(thisValue).onChange();
      return undefined;
    });
    vm.method(storageProto, 'key', (thisValue, args) {
      final keys = self(thisValue).items.keys.toList();
      final index = vm.toInteger(_arg(args, 0));
      if (index < 0 || index >= keys.length) return null;
      return keys[index];
    }, arity: 1);
    vm.accessor(
      storageProto,
      'length',
      (thisValue, _) => self(thisValue).items.length,
    );
    window.put(
      'localStorage',
      JsStorage(storageProto, local, () => onLocalStorageChanged?.call()),
    );
    window.put('sessionStorage', JsStorage(storageProto, session, () {}));
  }

  void _performance() {
    final performance = vm.newObject();
    window.put('performance', performance);
    vm.method(performance, 'now', (_, _) => clock());
    vm.method(performance, 'mark', (_, _) => undefined);
    vm.method(performance, 'measure', (_, _) => undefined);
    vm.method(performance, 'getEntriesByName', (_, _) => vm.newArray());
    vm.method(performance, 'getEntriesByType', (_, _) => vm.newArray());
    performance.put(
      'timeOrigin',
      DateTime.now().millisecondsSinceEpoch.toDouble(),
    );
  }

  void _media() {
    vm.method(window, 'matchMedia', (_, args) {
      final query = vm.toStringValue(_arg(args, 0));
      final result = vm.newObject();
      vm.accessor(result, 'matches', (_, _) {
        final environment =
            mediaEnvironment?.call() ??
            MediaEnvironment(
              width: ctx.environment.viewportWidth,
              height: ctx.environment.viewportHeight,
            );
        return MediaCondition.parse(query).matches(environment);
      });
      result.put('media', query);
      for (final name in const [
        'addListener',
        'removeListener',
        'addEventListener',
        'removeEventListener',
      ]) {
        vm.method(result, name, (_, _) => undefined);
      }
      return result;
    }, arity: 1);
  }

  void _url() {
    JsUrl self(Object? value) => value as JsUrl;
    JsUrl build(List<Object?> args, JsObject target) {
      final text = vm.toStringValue(_arg(args, 0));
      final base = _arg(args, 1);
      Uri? parsed;
      if (base is String || base is JsUrl) {
        final baseUri = switch (base) {
          final JsUrl url => url.uri,
          _ => Uri.tryParse(vm.toStringValue(base)),
        };
        parsed = baseUri?.resolve(text);
      } else {
        parsed = Uri.tryParse(text);
      }
      final hasBase = base is String || base is JsUrl;
      if (parsed == null || (!parsed.hasScheme && !hasBase)) {
        vm.throwError('TypeError', "Failed to construct 'URL': Invalid URL");
      }
      return JsUrl(vm.prototypeFor(target, urlProto), parsed);
    }

    vm.defineConstructor(
      'URL',
      urlProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'URL': Please use the 'new' operator.",
      ),
      build,
      arity: 1,
    );
    void field(String name, String Function(Uri) read) {
      vm.accessor(
        urlProto,
        name,
        (thisValue, _) => read(self(thisValue).uri),
        (thisValue, args) {
          final url = self(thisValue);
          final value = vm.toStringValue(_arg(args, 0));
          switch (name) {
            case 'href':
              final parsed = Uri.tryParse(value);
              if (parsed == null || !parsed.hasScheme) {
                vm.throwError('TypeError', 'Invalid URL');
              }
              url.uri = parsed;
            case 'origin':
              break;
            default:
              final updated = UrlParts.withPart(url.uri, name, value);
              if (updated != null) url.uri = updated;
          }
          return undefined;
        },
      );
    }

    field('href', UrlParts.href);
    field('origin', UrlParts.origin);
    field('protocol', UrlParts.protocol);
    field('host', UrlParts.host);
    field('hostname', (uri) => uri.host);
    field('port', UrlParts.port);
    field('pathname', UrlParts.pathname);
    field('search', UrlParts.search);
    field('hash', UrlParts.hash);
    field('username', UrlParts.username);
    field('password', UrlParts.password);
    vm.accessor(
      urlProto,
      'searchParams',
      (thisValue, _) =>
          JsSearchParams(paramsProto, _pairs(self(thisValue).uri.query)),
    );
    vm.method(
      urlProto,
      'toString',
      (thisValue, _) => UrlParts.href(self(thisValue).uri),
    );
    vm.method(
      urlProto,
      'toJSON',
      (thisValue, _) => UrlParts.href(self(thisValue).uri),
    );
    final urlConstructor = vm.globalObject.lookup('URL');
    if (urlConstructor is JsObject) {
      vm.method(urlConstructor, 'canParse', (_, args) {
        try {
          build(args, urlProto);
          return true;
        } on JsThrow {
          return false;
        }
      }, arity: 1);
      var blobCounter = 0;
      vm.method(urlConstructor, 'createObjectURL', (_, _) {
        blobCounter++;
        return 'blob:${ctx.baseUrl}/$blobCounter';
      }, arity: 1);
      vm.method(urlConstructor, 'revokeObjectURL', (_, _) => undefined);
    }

    JsSearchParams params(Object? value) => value as JsSearchParams;
    vm.defineConstructor(
      'URLSearchParams',
      paramsProto,
      (_, _) => vm.throwError('TypeError', "Please use the 'new' operator."),
      (args, target) {
        final init = _arg(args, 0);
        final pairs = <(String, String)>[];
        if (init is String) {
          pairs.addAll(_pairs(init.startsWith('?') ? init.substring(1) : init));
        } else if (init is JsArray) {
          for (final pair in init.list) {
            pairs.add((
              vm.toStringValue(vm.getElem(pair, 0)),
              vm.toStringValue(vm.getElem(pair, 1)),
            ));
          }
        } else if (init is JsObject) {
          for (final key in init.ownKeys()) {
            pairs.add((key, vm.toStringValue(vm.getProp(init, key))));
          }
        }
        return JsSearchParams(vm.prototypeFor(target, paramsProto), pairs);
      },
    );
    vm.method(paramsProto, 'get', (thisValue, args) {
      final key = vm.toStringValue(_arg(args, 0));
      for (final pair in params(thisValue).pairs) {
        if (pair.$1 == key) return pair.$2;
      }
      return null;
    }, arity: 1);
    vm.method(paramsProto, 'getAll', (thisValue, args) {
      final key = vm.toStringValue(_arg(args, 0));
      return vm.newArray([
        for (final pair in params(thisValue).pairs)
          if (pair.$1 == key) pair.$2,
      ]);
    }, arity: 1);
    vm.method(
      paramsProto,
      'has',
      (thisValue, args) => params(
        thisValue,
      ).pairs.any((pair) => pair.$1 == vm.toStringValue(_arg(args, 0))),
      arity: 1,
    );
    vm.method(paramsProto, 'set', (thisValue, args) {
      final list = params(thisValue).pairs;
      final key = vm.toStringValue(_arg(args, 0));
      final index = list.indexWhere((pair) => pair.$1 == key);
      list.removeWhere((pair) => pair.$1 == key);
      final entry = (key, vm.toStringValue(_arg(args, 1)));
      list.insert(
        index < 0 ? list.length : math.min(index, list.length),
        entry,
      );
      return undefined;
    }, arity: 2);
    vm.method(paramsProto, 'append', (thisValue, args) {
      params(thisValue).pairs.add((
        vm.toStringValue(_arg(args, 0)),
        vm.toStringValue(_arg(args, 1)),
      ));
      return undefined;
    }, arity: 2);
    vm.method(paramsProto, 'delete', (thisValue, args) {
      params(
        thisValue,
      ).pairs.removeWhere((pair) => pair.$1 == vm.toStringValue(_arg(args, 0)));
      return undefined;
    }, arity: 1);
    vm.method(
      paramsProto,
      'toString',
      (thisValue, _) => params(thisValue).serialize(),
    );
    vm.method(paramsProto, 'forEach', (thisValue, args) {
      for (final pair in List.of(params(thisValue).pairs)) {
        vm.callFunction(_arg(args, 0), undefined, [
          pair.$2,
          pair.$1,
          thisValue,
        ]);
      }
      return undefined;
    }, arity: 1);
    vm.method(
      paramsProto,
      'entries',
      (thisValue, _) => vm.newArray([
        for (final pair in params(thisValue).pairs)
          vm.newArray([pair.$1, pair.$2]),
      ]),
    );
    vm.method(
      paramsProto,
      'keys',
      (thisValue, _) =>
          vm.newArray([for (final pair in params(thisValue).pairs) pair.$1]),
    );
    vm.method(
      paramsProto,
      'values',
      (thisValue, _) =>
          vm.newArray([for (final pair in params(thisValue).pairs) pair.$2]),
    );
  }

  List<(String, String)> _pairs(String query) {
    final pairs = <(String, String)>[];
    if (query.isEmpty) return pairs;
    for (final part in query.split('&')) {
      if (part.isEmpty) continue;
      final equals = part.indexOf('=');
      final key = equals < 0 ? part : part.substring(0, equals);
      final value = equals < 0 ? '' : part.substring(equals + 1);
      pairs.add((
        Uri.decodeQueryComponent(key),
        Uri.decodeQueryComponent(value),
      ));
    }
    return pairs;
  }

  void _stubs() {
    for (final name in const ['PerformanceObserver']) {
      final proto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
      for (final method in const [
        'observe',
        'unobserve',
        'disconnect',
        'takeRecords',
      ]) {
        vm.method(proto, method, (_, _) => undefined);
      }
      vm.defineConstructor(
        name,
        proto,
        (_, _) => vm.throwError('TypeError', "Please use the 'new' operator."),
        (_, target) => JsObject(vm.prototypeFor(target, proto)),
      );
    }
    final custom = vm.newObject();
    window.put('customElements', custom);
    vm.method(custom, 'define', (_, _) => undefined);
    vm.method(custom, 'get', (_, _) => undefined);
    vm.method(
      custom,
      'whenDefined',
      (_, _) => vm.promiseResolveValue(undefined),
    );
    final css = vm.newObject();
    window.put('CSS', css);
    vm.method(css, 'supports', (_, args) {
      if (args.length == 2) {
        return isCssProperty(kebabCase(vm.toStringValue(_arg(args, 0))));
      }
      return true;
    });
    vm.method(
      css,
      'escape',
      (_, args) => vm
          .toStringValue(_arg(args, 0))
          .replaceAllMapped(RegExp(r'[^\w-]'), (match) => '\\${match[0]}'),
    );
    final crypto = vm.newObject();
    window.put('crypto', crypto);
    final random = math.Random.secure();
    vm.method(crypto, 'randomUUID', (_, _) {
      String hex(int count) => List.generate(
        count,
        (_) => random.nextInt(16).toRadixString(16),
      ).join();
      return '${hex(8)}-${hex(4)}-4${hex(3)}-${(8 + random.nextInt(4)).toRadixString(16)}${hex(3)}-${hex(12)}';
    });
    vm.method(crypto, 'getRandomValues', (_, args) {
      final target = _arg(args, 0);
      if (target is JsArray) {
        for (var index = 0; index < target.list.length; index++) {
          target.list[index] = random.nextInt(0x7FFFFFFF);
        }
      }
      return target;
    });
    final imageProto = ctx.tagProtos[Atoms.img] ?? ctx.htmlElementProto;
    vm.defineConstructor(
      'Image',
      imageProto,
      (_, _) => vm.throwError('TypeError', "Please use the 'new' operator."),
      (args, _) {
        final node = ctx.arena.createElement(Atoms.img);
        if (args.isNotEmpty) {
          ctx.arena.setAttribute(node, Atoms.width, vm.toStringValue(args[0]));
        }
        if (args.length > 1) {
          ctx.arena.setAttribute(node, Atoms.height, vm.toStringValue(args[1]));
        }
        return ctx.wrap(node);
      },
    );
    imageProto.put('constructor', vm.globalObject.lookup('HTMLImageElement'));
    final abortProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'AbortController',
      abortProto,
      (_, _) => vm.throwError('TypeError', "Please use the 'new' operator."),
      (_, target) {
        final controller = JsObject(vm.prototypeFor(target, abortProto));
        final signal = vm.newObject()..put('aborted', false);
        controller.put('signal', signal);
        vm.method(controller, 'abort', (_, _) {
          signal.put('aborted', true);
          return undefined;
        });
        return controller;
      },
    );
  }

  void _encoding() {
    vm.method(window, 'btoa', (_, args) {
      final text = vm.toStringValue(_arg(args, 0));
      for (final unit in text.codeUnits) {
        if (unit > 0xFF) {
          vm.throwError(
            'InvalidCharacterError',
            'The string to be encoded contains characters outside of the Latin1 range.',
          );
        }
      }
      return base64.encode(text.codeUnits);
    }, arity: 1);
    vm.method(window, 'atob', (_, args) {
      try {
        return String.fromCharCodes(
          base64.decode(
            base64.normalize(
              vm.toStringValue(_arg(args, 0)).replaceAll(RegExp(r'\s'), ''),
            ),
          ),
        );
      } on FormatException {
        vm.throwError(
          'InvalidCharacterError',
          'The string to be decoded is not correctly encoded.',
        );
      }
    }, arity: 1);
  }

  void _fetch() {
    final responseProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    final headersProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    JsHostObject self(Object? value) => value as JsHostObject;
    FetchResponse data(Object? value) => self(value).data as FetchResponse;
    vm.method(
      responseProto,
      'text',
      (thisValue, _) => vm.promiseResolveValue(data(thisValue).body),
    );
    vm.method(responseProto, 'json', (thisValue, _) {
      final promise = vm.newPromise();
      try {
        final parse = vm.getProp(vm.globalObject.lookup('JSON'), 'parse');
        vm.resolvePromise(
          promise,
          vm.callFunction(parse, undefined, [data(thisValue).body]),
        );
      } on JsThrow catch (thrown) {
        vm.rejectPromise(promise, thrown.value);
      }
      return promise;
    });
    vm.method(responseProto, 'clone', (thisValue, _) => thisValue);
    vm.accessor(
      responseProto,
      'ok',
      (thisValue, _) =>
          data(thisValue).status >= 200 && data(thisValue).status < 300,
    );
    vm.accessor(
      responseProto,
      'status',
      (thisValue, _) => data(thisValue).status,
    );
    vm.accessor(
      responseProto,
      'statusText',
      (thisValue, _) => data(thisValue).statusText,
    );
    vm.accessor(responseProto, 'url', (thisValue, _) => data(thisValue).url);
    vm.accessor(
      responseProto,
      'headers',
      (thisValue, _) =>
          JsHostObject(headersProto, data(thisValue).headers, kind: 'Headers'),
    );
    vm.method(
      headersProto,
      'get',
      (thisValue, args) =>
          (self(thisValue).data as Map<String, String>)[vm
              .toStringValue(_arg(args, 0))
              .toLowerCase()],
    );
    vm.method(
      headersProto,
      'has',
      (thisValue, args) => (self(thisValue).data as Map<String, String>)
          .containsKey(vm.toStringValue(_arg(args, 0)).toLowerCase()),
    );

    vm.method(window, 'fetch', (_, args) {
      final promise = vm.newPromise();
      final handler = fetchHandler;
      final target = _arg(args, 0);
      final url = switch (target) {
        final JsUrl parsed => parsed.uri.toString(),
        _ => vm.toStringValue(target),
      };
      if (handler == null) {
        vm.rejectPromise(promise, vm.makeError('TypeError', 'Failed to fetch'));
        return promise;
      }
      final options = _arg(args, 1);
      var method = 'GET';
      String? body;
      final headers = <String, String>{};
      if (options is JsObject) {
        final methodValue = vm.getProp(options, 'method');
        if (methodValue is String) method = methodValue.toUpperCase();
        final bodyValue = vm.getProp(options, 'body');
        if (bodyValue is String) body = bodyValue;
        final headerValue = vm.getProp(options, 'headers');
        if (headerValue is JsObject) {
          for (final key in headerValue.ownKeys()) {
            headers[key.toLowerCase()] = vm.toStringValue(
              vm.getProp(headerValue, key),
            );
          }
        }
      }
      final resolved =
          Uri.tryParse(ctx.baseUrl)?.resolve(url).toString() ?? url;
      handler(resolved, method, body, headers).then(
        (response) {
          runLater?.call(
            () => vm.resolvePromise(
              promise,
              JsHostObject(responseProto, response, kind: 'Response'),
            ),
          );
        },
        onError: (Object error) {
          runLater?.call(
            () => vm.rejectPromise(
              promise,
              vm.makeError('TypeError', 'Failed to fetch'),
            ),
          );
        },
      );
      return promise;
    }, arity: 1);
  }
}
