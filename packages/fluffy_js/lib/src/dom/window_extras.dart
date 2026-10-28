import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/timers.dart';
import 'package:fluffy_js/src/dom/url_parts.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// Smaller window globals: `screen`, `visualViewport`, `scheduler`,
/// `Notification` and the plain properties of the window itself.
final class WindowExtras {
  WindowExtras(this.ctx, this.targets, this.exceptions, this.timers);

  final DomContext ctx;
  final EventTargets targets;
  final DomExceptionApi exceptions;
  final TimerQueue timers;

  Interpreter get vm => ctx.vm;
  JsObject get window => vm.globalObject;
  DomEnvironment get _environment => ctx.environment;

  Object? _arg(List<Object?> args, int index) => argAt(args, index);

  JsObject _proto(String name, {JsObject? parent}) {
    final proto = JsObject(parent ?? vm.objectProto)
      ..hidesFromEnumeration = true;
    vm.defineConstructor(
      name,
      proto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    return proto;
  }

  void install() {
    _screen();
    _visualViewport();
    _scheduler();
    _notification();
    _properties();
  }

  void _screen() {
    final screen = JsEventTarget(_proto('Screen', parent: targets.proto));
    window.put('screen', screen);
    void size(String name, Object? Function() read) {
      vm.accessor(screen, name, (_, _) => read());
    }

    size('width', () => _environment.viewportWidth.round());
    size('height', () => _environment.viewportHeight.round());
    size('availWidth', () => _environment.viewportWidth.round());
    size('availHeight', () => _environment.viewportHeight.round());
    size('availLeft', () => 0);
    size('availTop', () => 0);
    screen
      ..put('colorDepth', 24)
      ..put('pixelDepth', 24)
      ..put('isExtended', false)
      ..put('onchange', null);
    final orientation = JsEventTarget(
      _proto('ScreenOrientation', parent: targets.proto),
    );
    orientation
      ..put('angle', 0)
      ..put('onchange', null);
    vm.accessor(orientation, 'type', (_, _) {
      final landscape =
          _environment.viewportWidth >= _environment.viewportHeight;
      return switch (landscape) {
        true => 'landscape-primary',
        false => 'portrait-primary',
      };
    });
    vm.method(
      orientation,
      'lock',
      (_, _) => _rejected(
        'NotSupportedError',
        'screen.orientation.lock() is not available on this device.',
      ),
    );
    vm.method(orientation, 'unlock', (_, _) => undefined);
    screen.put('orientation', orientation);
  }

  JsPromise _rejected(String name, String message) {
    final promise = vm.newPromise();
    vm.rejectPromise(promise, exceptions.make(name, message));
    return promise;
  }

  void _visualViewport() {
    final viewport = JsEventTarget(
      _proto('VisualViewport', parent: targets.proto),
    );
    window.put('visualViewport', viewport);
    void value(String name, Object? Function() read) {
      vm.accessor(viewport, name, (_, _) => read());
    }

    value('width', () => _environment.viewportWidth);
    value('height', () => _environment.viewportHeight);
    value('offsetLeft', () => 0);
    value('offsetTop', () => 0);
    value('pageLeft', () => 0);
    value('pageTop', () => _environment.scrollY);
    value('scale', () => 1);
    viewport
      ..put('onresize', null)
      ..put('onscroll', null)
      ..put('onscrollend', null);
  }

  void _scheduler() {
    final scheduler = JsObject(_proto('Scheduler'));
    window.put('scheduler', scheduler);
    JsPromise after(num delay, Object? Function() body) {
      final promise = vm.newPromise();
      timers.setTimeout(
        vm.makeNative('', (_, _) {
          try {
            vm.resolvePromise(promise, body());
          } on JsThrow catch (thrown) {
            vm.rejectPromise(promise, thrown.value);
          }
          return undefined;
        }),
        delay,
        const [],
        repeat: false,
      );
      return promise;
    }

    vm.method(scheduler, 'postTask', (_, args) {
      final callback = _arg(args, 0);
      if (callback is! JsFunction) {
        vm.throwError(
          'TypeError',
          "Failed to execute 'postTask' on 'Scheduler': parameter 1 is not of type 'Function'.",
        );
      }
      final options = _arg(args, 1);
      final delay = switch (options) {
        final JsObject bag => switch (vm.getProp(bag, 'delay')) {
          final num milliseconds => milliseconds,
          _ => 0,
        },
        _ => 0,
      };
      return after(delay, () => vm.callFunction(callback, undefined, const []));
    }, arity: 1);
    vm.method(scheduler, 'yield', (_, _) => after(0, () => undefined));
  }

  void _notification() {
    final proto = JsObject(targets.proto)..hidesFromEnumeration = true;
    final constructor = vm.defineConstructor(
      'Notification',
      proto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'Notification': Please use the 'new' operator, this DOM object constructor cannot be called as a function.",
      ),
      (args, target) {
        final notification = JsEventTarget(vm.prototypeFor(target, proto));
        notification
          ..put('title', vm.toStringValue(_arg(args, 0)))
          ..put('onclick', null)
          ..put('onclose', null)
          ..put('onerror', null)
          ..put('onshow', null);
        return notification;
      },
      arity: 1,
    );
    constructor
      ..put('permission', 'denied')
      ..put('maxActions', 2);
    vm.method(
      constructor,
      'requestPermission',
      (_, args) {
        final callback = _arg(args, 0);
        if (callback is JsFunction) {
          vm.call1(callback, undefined, 'denied');
        }
        return vm.promiseResolveValue('denied');
      },
    );
    vm.method(proto, 'close', (_, _) => undefined);
  }

  void _properties() {
    Uri uri() => Uri.tryParse(ctx.baseUrl) ?? Uri.parse('about:blank');
    vm.accessor(
      window,
      'isSecureContext',
      (_, _) => isSecureContext(ctx.baseUrl),
    );
    window
      ..put('crossOriginIsolated', false)
      ..put('closed', false)
      ..put('opener', null)
      ..put('frameElement', null)
      ..put('length', 0)
      ..put('name', '');
    vm.accessor(window, 'origin', (_, _) => UrlParts.origin(uri()));
  }
}

/// Whether a page loaded from [baseUrl] is a secure context: served over
/// https or from a file, or from the machine itself.
bool isSecureContext(String baseUrl) {
  final uri = Uri.tryParse(baseUrl) ?? Uri.parse('about:blank');
  return uri.scheme == 'https' ||
      uri.scheme == 'file' ||
      uri.host == 'localhost' ||
      uri.host == '127.0.0.1';
}
