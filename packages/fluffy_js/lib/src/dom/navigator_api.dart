import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/clipboard_access.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/window_api.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// `navigator` and the objects hanging off it that pages probe at load:
/// service workers, permissions, storage, locks and the like. Features the
/// preview cannot offer answer the way a browser without the capability
/// does, so a page takes its fallback path.
final class NavigatorApi {
  NavigatorApi(
    this.ctx,
    this.targets,
    this.exceptions, {
    required this.owner,
    required this.runLater,
    required this.clipboardAccess,
  });

  final DomContext ctx;
  final EventTargets targets;
  final DomExceptionApi exceptions;

  /// The window whose user gestures gate the clipboard.
  final WindowApi owner;

  /// Runs what a host answer settles, inside a task of the page.
  final void Function(void Function() action) runLater;

  /// The host's clipboard, read when a call comes in so a host can set it
  /// after the page started. Without one the clipboard takes writes and
  /// answers reads with an empty string, as a page in a harness sees it.
  final ClipboardAccess? Function() clipboardAccess;

  Interpreter get vm => ctx.vm;
  JsObject get window => vm.globalObject;

  Object? _arg(List<Object?> args, int index) => argAt(args, index);

  final Map<String, JsObject> _protos = {};

  JsObject _protoOf(String name, JsObject parent) {
    final known = _protos[name];
    if (known != null) return known;
    final proto = JsObject(parent)..hidesFromEnumeration = true;
    vm.defineConstructor(
      name,
      proto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    _protos[name] = proto;
    return proto;
  }

  /// An object that is also an event target, with its own prototype.
  JsEventTarget _target(String name, {List<String> handlers = const []}) {
    final proto = _protoOf(name, targets.proto);
    for (final handler in handlers) {
      proto.put(handler, null);
    }
    return JsEventTarget(proto);
  }

  JsObject _plain(String name) => JsObject(_protoOf(name, vm.objectProto));

  JsPromise _rejected(String name, String message) {
    final promise = vm.newPromise();
    vm.rejectPromise(promise, exceptions.make(name, message));
    return promise;
  }

  JsPromise _resolved(Object? value) => vm.promiseResolveValue(value);

  /// A promise settled when [answer] completes: with what [value] makes of
  /// it, or rejected with `NotAllowedError` [denied] when it fails or
  /// [refusal] says it is a refusal.
  JsPromise _fromHost<T>(
    Future<T> answer,
    Object? Function(T result) value,
    String denied, {
    bool Function(T result)? refusal,
  }) {
    final promise = vm.newPromise();
    void reject() => runLater(
      () =>
          vm.rejectPromise(promise, exceptions.make('NotAllowedError', denied)),
    );
    answer.then((result) {
      if (refusal != null && refusal(result)) {
        reject();
        return;
      }
      runLater(() => vm.resolvePromise(promise, value(result)));
    }, onError: (Object _) => reject());
    return promise;
  }

  /// A promise settled from a microtask by running [body].
  JsPromise _later(Object? Function() body) {
    final promise = vm.newPromise();
    vm.microtasks.add(() {
      try {
        vm.resolvePromise(promise, body());
      } on JsThrow catch (thrown) {
        vm.rejectPromise(promise, thrown.value);
      }
    });
    return promise;
  }

  void install() {
    final navigatorProto = JsObject(vm.objectProto)
      ..hidesFromEnumeration = true;
    vm.defineConstructor(
      'Navigator',
      navigatorProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    final navigator = JsObject(navigatorProto);
    window.put('navigator', navigator);
    const agent = 'Mozilla/5.0 (X11; Linux x86_64) Lumide/1.0 HtmlPreview';
    for (final (name, value) in <(String, Object?)>[
      ('userAgent', agent),
      ('appVersion', agent.substring('Mozilla/'.length)),
      ('appCodeName', 'Mozilla'),
      ('appName', 'Netscape'),
      ('product', 'Gecko'),
      ('productSub', '20030107'),
      ('vendorSub', ''),
      ('language', 'en-US'),
      ('platform', 'Linux x86_64'),
      ('vendor', 'Lumide'),
      ('onLine', true),
      ('cookieEnabled', true),
      ('hardwareConcurrency', 4),
      ('deviceMemory', 8),
      ('maxTouchPoints', 0),
      ('webdriver', false),
      ('doNotTrack', null),
      ('pdfViewerEnabled', false),
    ]) {
      navigator.put(name, value);
    }
    navigator.put('languages', vm.newArray(['en-US', 'en']));
    navigator.put('plugins', _emptyList('PluginArray', 'refresh'));
    navigator.put('mimeTypes', _emptyList('MimeTypeArray'));
    vm.method(navigator, 'javaEnabled', (_, _) => false);
    vm.method(navigator, 'vibrate', (_, _) => false);
    vm.method(navigator, 'sendBeacon', (_, args) {
      final url = _arg(args, 0);
      return url != null && !identical(url, undefined);
    }, arity: 1);
    navigator.put(
      'userActivation',
      _plain('UserActivation')
        ..put('hasBeenActive', false)
        ..put('isActive', false),
    );
    _clipboard(navigator);
    _userAgentData(navigator, agent);
    _serviceWorker(navigator);
    _connection(navigator);
    _permissions(navigator);
    _storage(navigator);
    _locks(navigator);
    _geolocation(navigator);
    _mediaDevices(navigator);
    _credentials(navigator);
    _mediaSession(navigator);
    _wakeLock(navigator);
    _battery(navigator);
  }

  JsObject _emptyList(String name, [String? extraMethod]) {
    final list = _plain(name)..put('length', 0);
    vm.method(list, 'item', (_, _) => null, arity: 1);
    vm.method(list, 'namedItem', (_, _) => null, arity: 1);
    if (extraMethod != null) {
      vm.method(list, extraMethod, (_, _) => undefined);
    }
    return list;
  }

  void _clipboard(JsObject navigator) {
    final clipboard = _target('Clipboard');
    navigator.put('clipboard', clipboard);
    vm.method(clipboard, 'writeText', (_, args) {
      final text = vm.toStringValue(_arg(args, 0));
      final host = clipboardAccess();
      if (host == null) return _resolved(undefined);
      if (!owner.hasTransientActivation) {
        return _rejected(
          'NotAllowedError',
          "Failed to execute 'writeText' on 'Clipboard': Write permission denied.",
        );
      }
      return _fromHost(
        host.writeText(text),
        (_) => undefined,
        "Failed to execute 'writeText' on 'Clipboard': Write permission denied.",
      );
    }, arity: 1);
    vm.method(clipboard, 'readText', (_, _) {
      final host = clipboardAccess();
      if (host == null) return _resolved('');
      return _fromHost(
        host.readText(userGesture: owner.hasTransientActivation),
        (text) => text,
        "Failed to execute 'readText' on 'Clipboard': Read permission denied.",
        refusal: (text) => text == null,
      );
    });
    vm.method(clipboard, 'write', (_, _) => _resolved(undefined));
    vm.method(clipboard, 'read', (_, _) => _resolved(vm.newArray()));
  }

  void _userAgentData(JsObject navigator, String agent) {
    final data = _plain('NavigatorUAData');
    final brands = vm.newArray([
      vm.newObject()
        ..put('brand', 'Lumide')
        ..put('version', '1'),
    ]);
    data
      ..put('brands', brands)
      ..put('mobile', false)
      ..put('platform', 'Linux');
    navigator.put('userAgentData', data);
    vm.method(data, 'getHighEntropyValues', (_, _) {
      final values = vm.newObject()
        ..put('brands', brands)
        ..put('mobile', false)
        ..put('platform', 'Linux')
        ..put('architecture', 'x86')
        ..put('bitness', '64')
        ..put('model', '')
        ..put('platformVersion', '6.0.0')
        ..put('uaFullVersion', '1.0.0')
        ..put('fullVersionList', brands)
        ..put('wow64', false);
      return _resolved(values);
    }, arity: 1);
    vm.method(data, 'toJSON', (_, _) {
      return vm.newObject()
        ..put('brands', brands)
        ..put('mobile', false)
        ..put('platform', 'Linux');
    });
  }

  void _serviceWorker(JsObject navigator) {
    final container = _target(
      'ServiceWorkerContainer',
      handlers: const ['oncontrollerchange', 'onmessage', 'onmessageerror'],
    );
    navigator.put('serviceWorker', container);
    container.put('controller', null);
    container.put('ready', vm.newPromise());
    vm.method(
      container,
      'register',
      (_, _) => _rejected(
        'SecurityError',
        'Failed to register a ServiceWorker: service workers are not available in this preview.',
      ),
      arity: 1,
    );
    vm.method(
      container,
      'getRegistrations',
      (_, _) => _resolved(vm.newArray()),
    );
    vm.method(
      container,
      'getRegistration',
      (_, _) => _resolved(undefined),
    );
    vm.method(container, 'startMessages', (_, _) => undefined);
  }

  void _connection(JsObject navigator) {
    final connection = _target(
      'NetworkInformation',
      handlers: const ['onchange'],
    );
    connection
      ..put('effectiveType', '4g')
      ..put('rtt', 50)
      ..put('downlink', 10)
      ..put('saveData', false);
    navigator.put('connection', connection);
  }

  void _permissions(JsObject navigator) {
    final permissions = _plain('Permissions');
    navigator.put('permissions', permissions);
    vm.method(permissions, 'query', (_, args) {
      final descriptor = _arg(args, 0);
      if (descriptor is! JsObject) {
        vm.throwError(
          'TypeError',
          "Failed to execute 'query' on 'Permissions': parameter 1 is not of type 'object'.",
        );
      }
      final name = vm.toStringValue(vm.getProp(descriptor, 'name'));
      final status = _target('PermissionStatus', handlers: const ['onchange']);
      status
        ..put('name', name)
        ..put(
          'state',
          switch (name) {
            'clipboard-write' => 'granted',
            _ => 'prompt',
          },
        );
      return _resolved(status);
    }, arity: 1);
  }

  void _storage(JsObject navigator) {
    final storage = _plain('StorageManager');
    navigator.put('storage', storage);
    vm.method(storage, 'estimate', (_, _) {
      return _resolved(
        vm.newObject()
          ..put('quota', 1073741824)
          ..put('usage', 0)
          ..put('usageDetails', vm.newObject()),
      );
    });
    vm.method(storage, 'persisted', (_, _) => _resolved(false));
    vm.method(storage, 'persist', (_, _) => _resolved(false));
  }

  void _locks(JsObject navigator) {
    final locks = _plain('LockManager');
    navigator.put('locks', locks);
    vm.method(locks, 'request', (_, args) {
      final callback = switch (args.length) {
        > 2 => args[2],
        _ => _arg(args, 1),
      };
      if (callback is! JsFunction) {
        vm.throwError(
          'TypeError',
          "Failed to execute 'request' on 'LockManager': The callback provided as parameter 2 is not a function.",
        );
      }
      final lock = _plain('Lock')
        ..put('name', vm.toStringValue(_arg(args, 0)))
        ..put('mode', 'exclusive');
      return _later(() => vm.call1(callback, undefined, lock));
    }, arity: 2);
    vm.method(locks, 'query', (_, _) {
      return _resolved(
        vm.newObject()
          ..put('held', vm.newArray())
          ..put('pending', vm.newArray()),
      );
    });
  }

  void _geolocation(JsObject navigator) {
    final geolocation = _plain('Geolocation');
    navigator.put('geolocation', geolocation);
    var watchId = 0;
    void deny(Object? failure) {
      if (failure is! JsFunction) return;
      vm.microtasks.add(() {
        final error = _plain('GeolocationPositionError')
          ..put('code', 1)
          ..put('message', 'User denied Geolocation')
          ..put('PERMISSION_DENIED', 1)
          ..put('POSITION_UNAVAILABLE', 2)
          ..put('TIMEOUT', 3);
        vm.call1(failure, undefined, error);
      });
    }

    vm.method(geolocation, 'getCurrentPosition', (_, args) {
      deny(_arg(args, 1));
      return undefined;
    }, arity: 1);
    vm.method(geolocation, 'watchPosition', (_, args) {
      deny(_arg(args, 1));
      return ++watchId;
    }, arity: 1);
    vm.method(geolocation, 'clearWatch', (_, _) => undefined, arity: 1);
  }

  void _mediaDevices(JsObject navigator) {
    final devices = _target(
      'MediaDevices',
      handlers: const ['ondevicechange'],
    );
    navigator.put('mediaDevices', devices);
    vm.method(devices, 'enumerateDevices', (_, _) => _resolved(vm.newArray()));
    vm.method(
      devices,
      'getSupportedConstraints',
      (_, _) => vm.newObject(),
    );
    for (final name in const ['getUserMedia', 'getDisplayMedia']) {
      vm.method(
        devices,
        name,
        (_, _) => _rejected('NotAllowedError', 'Permission denied'),
      );
    }
  }

  void _credentials(JsObject navigator) {
    final credentials = _plain('CredentialsContainer');
    navigator.put('credentials', credentials);
    vm.method(credentials, 'get', (_, _) => _resolved(null));
    vm.method(credentials, 'create', (_, _) => _resolved(null));
    vm.method(credentials, 'store', (_, _) => _resolved(undefined));
    vm.method(
      credentials,
      'preventSilentAccess',
      (_, _) => _resolved(undefined),
    );
  }

  void _mediaSession(JsObject navigator) {
    final session = _plain('MediaSession')
      ..put('metadata', null)
      ..put('playbackState', 'none');
    navigator.put('mediaSession', session);
    for (final name in const [
      'setActionHandler',
      'setPositionState',
      'setCameraActive',
      'setMicrophoneActive',
    ]) {
      vm.method(session, name, (_, _) => undefined);
    }
  }

  void _wakeLock(JsObject navigator) {
    final wakeLock = _plain('WakeLock');
    navigator.put('wakeLock', wakeLock);
    vm.method(
      wakeLock,
      'request',
      (_, _) =>
          _rejected('NotAllowedError', 'Wake Lock permission request denied'),
    );
  }

  void _battery(JsObject navigator) {
    final battery = _target(
      'BatteryManager',
      handlers: const [
        'onchargingchange',
        'onchargingtimechange',
        'ondischargingtimechange',
        'onlevelchange',
      ],
    );
    battery
      ..put('charging', true)
      ..put('chargingTime', 0)
      ..put('dischargingTime', double.infinity)
      ..put('level', 1);
    vm.method(navigator, 'getBattery', (_, _) => _resolved(battery));
  }
}
