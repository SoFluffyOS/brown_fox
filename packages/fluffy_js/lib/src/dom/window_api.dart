import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/scroll_behavior.dart';
import 'package:fluffy_js/src/dom/timers.dart';
import 'package:fluffy_js/src/dom/window_features.dart';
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
    this.bodyBytes,
  });

  final int status;
  final String statusText;

  /// The body as text, used when [bodyBytes] is absent.
  final String body;
  final Map<String, String> headers;
  final String url;

  /// The exact bytes of the body, for images and other binary files.
  final Uint8List? bodyBytes;
}

/// Resolves `fetch(url, ...)` for the host, for instance from local files.
typedef FetchHandler =
    Future<FetchResponse> Function(
      String url,
      String method,
      String? body,
      Map<String, String> headers,
    );

/// Like [FetchHandler] but answers at once, for synchronous
/// `XMLHttpRequest`; `null` when the host cannot.
typedef FetchSyncHandler =
    FetchResponse? Function(
      String url,
      String method,
      String? body,
      Map<String, String> headers,
    );

/// `localStorage` and `sessionStorage`.
final class JsStorage extends JsObject {
  JsStorage(super.proto, this.items, this.onChange) {
    propShape = Shape.exotic;
  }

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

/// A `MediaQueryList` from `matchMedia`.
final class JsMediaQueryList extends JsEventTarget {
  JsMediaQueryList(super.proto, this.media);

  final String media;
  var matches = false;

  @override
  String get className => 'MediaQueryList';
}

/// The browser-global objects a page's scripts expect around the DOM.
final class WindowApi {
  WindowApi(this.ctx, this.timers, this.targets, {required this.clock});

  final DomContext ctx;
  final TimerQueue timers;
  final EventTargets targets;
  final double Function() clock;

  /// Host hook for `fetch`.
  FetchHandler? fetchHandler;

  /// Host hook for synchronous requests.
  FetchSyncHandler? fetchSyncHandler;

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
  JsObject Function(int node, String pseudo)? computedStyleOf;

  late final JsObject storageProto = JsObject(vm.objectProto)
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
    _storage();
    _media();
    _stubs();
    _encoding();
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
    getter('scrollX', () => env.scrollX);
    getter('pageXOffset', () => env.scrollX);
    getter('devicePixelRatio', () => ctx.devicePixelRatio);
    // `scrollTo(x, y)` or `scrollTo({left, top, behavior})`; a missing
    // coordinate keeps the current one.
    void scrollViewport(List<Object?> args, {required bool relative}) {
      final first = _arg(args, 0);
      final (left, top, behavior) = switch (first) {
        final JsObject options => (
          vm.getProp(options, 'left'),
          vm.getProp(options, 'top'),
          vm.getProp(options, 'behavior'),
        ),
        _ => (first, _arg(args, 1), undefined),
      };
      double target(Object? value, double current) {
        final number = vm.toNumber(value).toDouble();
        final base = switch (relative) {
          true => current,
          false => 0.0,
        };
        return switch (number.isNaN) {
          true => current,
          false => base + number,
        };
      }

      final across = target(left, env.scrollX);
      if (across != env.scrollX) env.scrollAcrossTo(across);
      env.scrollTo(
        target(top, env.scrollY),
        smooth: ctx.scrollsSmoothly(behavior, -1),
      );
    }

    for (final name in const ['scrollTo', 'scroll']) {
      vm.method(window, name, (_, args) {
        scrollViewport(args, relative: false);
        return ctx.scrollDone();
      });
    }
    vm.method(window, 'scrollBy', (_, args) {
      scrollViewport(args, relative: true);
      return ctx.scrollDone();
    });
    vm.method(window, 'getComputedStyle', (_, args) {
      final node = ctx.requireNode(_arg(args, 0));
      final pseudo = switch (_arg(args, 1)) {
        final String text => text,
        _ => '',
      };
      return computedStyleOf?.call(node, pseudo) ?? vm.newObject();
    });
    vm.method(window, 'focus', (_, _) => undefined);
    vm.method(window, 'blur', (_, _) => undefined);
    vm.method(window, 'print', (_, _) => undefined);
    vm.method(window, 'close', (_, _) => undefined);
    vm.method(window, 'open', (_, args) {
      final address = switch (_arg(args, 0)) {
        null => '',
        final Object value when identical(value, undefined) => '',
        final Object value => vm.toStringValue(value),
      };
      if (address.isEmpty) return null;
      final target = switch (_arg(args, 1)) {
        final String name when name.isNotEmpty => name.toLowerCase(),
        _ => '_blank',
      };
      final features = switch (_arg(args, 2)) {
        final String text => WindowFeatures.parse(text),
        _ => const WindowFeatures(),
      };
      final inPlace =
          target == '_self' || target == '_top' || target == '_parent';
      if (inPlace) {
        env.navigate(address, noReferrer: features.noReferrer);
        return null;
      }
      // Browsers open a new window only for a user's gesture, once each.
      if (!_consumeActivation()) return null;
      env.navigate(address, newTab: true, noReferrer: features.noReferrer);
      return null;
    });
  }

  /// When the user last pressed a key, button or the screen, in document
  /// time, unless a popup used that gesture up.
  double? _activatedAt;

  /// How long a gesture lets the page open a window, as in Chrome.
  static const _activationMs = 5000;

  /// The user pressed a key, a button or the screen just now.
  void noteActivation() => _activatedAt = ctx.now?.call() ?? 0;

  /// Whether the user pressed a key, a button or the screen within the last
  /// few seconds, as the gesture `navigator.clipboard.writeText` needs. Unlike
  /// opening a window it leaves the gesture for the next use.
  bool get hasTransientActivation {
    final at = _activatedAt;
    if (at == null) return false;
    return (ctx.now?.call() ?? 0) - at <= _activationMs;
  }

  bool _consumeActivation() {
    final at = _activatedAt;
    final now = ctx.now?.call() ?? 0;
    if (at == null || now - at > _activationMs) return false;
    _activatedAt = null;
    return true;
  }

  /// The handler of `setTimeout` or `setInterval`: a function, or the text
  /// of anything else, which runs as script when the timer fires.
  Object? _handler(Object? callback) => switch (callback) {
    final JsFunction function => function,
    final other => vm.toStringValue(other),
  };

  /// Sets a timer for [callback], or none, answering 0 as browsers do, for
  /// a string the page's policy does not let compile.
  Object? _setTimer(
    Object? callback,
    List<Object?> args, {
    required bool repeat,
  }) {
    final handler = _handler(callback);
    final refused =
        handler is String && vm.refusesStringCompile?.call() != null;
    if (refused) return 0;
    return timers.setTimeout(
      handler,
      vm.toNumber(_arg(args, 1)),
      args.skip(2).toList(),
      repeat: repeat,
      clamp: true,
    );
  }

  void _timers() {
    vm.method(
      window,
      'setTimeout',
      (_, args) => _setTimer(_arg(args, 0), args, repeat: false),
    );
    vm.method(
      window,
      'setInterval',
      (_, args) => _setTimer(_arg(args, 0), args, repeat: true),
    );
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
    vm.method(window, 'clearImmediate', (_, args) {
      timers.clear(_arg(args, 0));
      return undefined;
    });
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
    final deadlineProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'IdleDeadline',
      deadlineProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    vm.method(window, 'requestIdleCallback', (_, args) {
      final callback = _arg(args, 0);
      if (callback is! JsFunction) {
        vm.throwError(
          'TypeError',
          "Failed to execute 'requestIdleCallback' on 'Window': The callback provided as parameter 1 is not a function.",
        );
      }
      final options = _arg(args, 1);
      final timeout = switch (options) {
        final JsObject bag => switch (vm.getProp(bag, 'timeout')) {
          final num milliseconds => milliseconds,
          _ => null,
        },
        _ => null,
      };
      final runner = vm.makeNative('', (_, _) {
        // Real time, so a loop that polls timeRemaining() ends even though
        // the page clock stands still inside one callback.
        final started = Stopwatch()..start();
        final deadline = JsObject(deadlineProto);
        vm.method(
          deadline,
          'timeRemaining',
          (_, _) => math.max(0, 50 - started.elapsedMicroseconds / 1000),
        );
        deadline.put('didTimeout', false);
        return vm.call1(callback, window, deadline);
      });
      return timers.setTimeout(
        runner,
        switch (timeout) {
          final num milliseconds => math.min(milliseconds, 1),
          null => 1,
        },
        const [],
        repeat: false,
      );
    }, arity: 1);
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

  void _media() {
    vm.method(window, 'matchMedia', (_, args) {
      final query = vm.toStringValue(_arg(args, 0));
      final list = JsMediaQueryList(_mediaProto, query);
      _evaluate(list);
      _mediaLists.add(WeakReference(list));
      return list;
    }, arity: 1);
    vm.defineConstructor(
      'MediaQueryList',
      _mediaProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    JsMediaQueryList self(Object? value) {
      if (value is JsMediaQueryList) return value;
      vm.throwError('TypeError', 'Illegal invocation');
    }

    vm.accessor(_mediaProto, 'media', (thisValue, _) => self(thisValue).media);
    vm.accessor(_mediaProto, 'matches', (thisValue, _) {
      final list = self(thisValue);
      _evaluate(list);
      return list.matches;
    });
    vm.method(_mediaProto, 'addListener', (thisValue, args) {
      final add = vm.getProp(thisValue, 'addEventListener');
      if (add is JsFunction) {
        vm.call2(add, thisValue, 'change', _arg(args, 0));
      }
      return undefined;
    }, arity: 1);
    vm.method(_mediaProto, 'removeListener', (thisValue, args) {
      final remove = vm.getProp(thisValue, 'removeEventListener');
      if (remove is JsFunction) {
        vm.call2(remove, thisValue, 'change', _arg(args, 0));
      }
      return undefined;
    }, arity: 1);
  }

  late final JsObject _mediaProto = JsObject(targets.proto)
    ..hidesFromEnumeration = true
    ..put('onchange', null);
  final List<WeakReference<JsMediaQueryList>> _mediaLists = [];

  void _evaluate(JsMediaQueryList list) {
    final environment =
        mediaEnvironment?.call() ??
        MediaEnvironment(
          width: ctx.environment.viewportWidth,
          height: ctx.environment.viewportHeight,
        );
    list.matches = MediaCondition.parse(list.media).matches(environment);
  }

  /// Re-evaluates every `matchMedia` result and fires `change` where one
  /// differs from what scripts last saw.
  void checkMediaQueries() {
    if (_mediaLists.isEmpty) return;
    _mediaLists.removeWhere((reference) => reference.target == null);
    for (final reference in List.of(_mediaLists)) {
      final list = reference.target;
      if (list == null) continue;
      final before = list.matches;
      _evaluate(list);
      if (list.matches == before) continue;
      targets.fire(
        list,
        'change',
        eventClass: 'MediaQueryListEvent',
        properties: {'matches': list.matches, 'media': list.media},
      );
    }
  }

  void _stubs() {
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
    ({int width, int height, bool complete}) state(Object? thisValue) {
      final node = ctx.requireNode(thisValue);
      return ctx.environment.imageState(node);
    }

    vm.accessor(imageProto, 'naturalWidth', (thisValue, _) {
      return state(thisValue).width;
    });
    vm.accessor(imageProto, 'naturalHeight', (thisValue, _) {
      return state(thisValue).height;
    });
    vm.accessor(imageProto, 'complete', (thisValue, _) {
      final node = ctx.requireNode(thisValue);
      final source = ctx.arena.attribute(node, Atoms.srcAttr)?.trim() ?? '';
      return source.isEmpty || state(thisValue).complete;
    });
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
}
