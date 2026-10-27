import 'dart:convert';

import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/inspect.dart';
import 'package:fluffy_js/src/builtins/realm.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/network_data.dart';
import 'package:fluffy_js/src/dom/network_fetch.dart';
import 'package:fluffy_js/src/dom/worker_clone.dart';
import 'package:fluffy_js/src/lexer/lexer_export.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// The script environment of one worker: its own interpreter with a small
/// global scope, driven by the page's task queue.
final class WorkerScope {
  WorkerScope(this.vm, this.worker, this.name);

  final Interpreter vm;
  final JsWorker worker;
  final String name;
  final Map<String, List<Object?>> listeners = {};
  final Set<int> timers = {};
  var nextTimer = 1;
  var closed = false;
}

/// The page's handle on a worker.
final class JsWorker extends JsEventTarget {
  JsWorker(super.proto);

  WorkerScope? scope;
  var terminated = false;

  @override
  String get className => 'Worker';
}

/// `Worker`: a script that runs beside the page with its own global scope
/// and talks to it through messages. It shares the page's isolate: its tasks
/// run when the page's timers do, and each is bounded by an instruction
/// budget, so a busy loop cannot stall the page.
final class WorkerApi {
  WorkerApi(this.ctx, this.targets, this.fetch, this.data);

  final DomContext ctx;
  final EventTargets targets;
  final FetchApi fetch;
  final NetworkData data;

  late final JsObject workerProto;

  /// Instruction budget of each task a worker runs.
  static const int taskBudget = 6000000;

  Interpreter get vm => ctx.vm;

  void install() {
    workerProto = JsObject(targets.proto)..hidesFromEnumeration = true;
    final constructor = vm.defineConstructor(
      'Worker',
      workerProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'Worker': Please use the 'new' operator, this DOM object constructor cannot be called as a function.",
      ),
      _construct,
      arity: 1,
    );
    vm.fillOnFirstUse([workerProto, constructor], () {
      constructor.nonEnumerable = {...?constructor.nonEnumerable, 'prototype'};
      workerProto.put('@@toStringTag', 'Worker');
      workerProto.nonEnumerable = {
        ...?workerProto.nonEnumerable,
        '@@toStringTag',
      };
      JsWorker self(Object? value) {
        if (value is JsWorker) return value;
        vm.throwError('TypeError', 'Illegal invocation');
      }

      vm.method(workerProto, 'postMessage', (thisValue, args) {
        final worker = self(thisValue);
        final message = RealmClone(vm, _scopeVm(worker)).copy(argAt(args, 0));
        ctx.schedule?.call(() => _deliverToWorker(worker, message), 0);
        return undefined;
      }, arity: 1);
      vm.method(workerProto, 'terminate', (thisValue, _) {
        _terminate(self(thisValue));
        return undefined;
      });
    });
  }

  /// The interpreter a message to [worker] is copied into; messages sent
  /// before the worker starts wait in the task queue, so a fresh one stands
  /// in until then.
  Interpreter _scopeVm(JsWorker worker) => worker.scope?.vm ?? vm;

  Object? _construct(List<Object?> args, JsObject target) {
    if (args.isEmpty) {
      vm.throwError(
        'TypeError',
        "Failed to construct 'Worker': 1 argument required, but only 0 present.",
      );
    }
    final url = vm.toStringValue(args[0]);
    final options = argAt(args, 1);
    final name = switch (options) {
      final JsObject object => switch (vm.getProp(object, 'name')) {
        final String text => text,
        _ => '',
      },
      _ => '',
    };
    final worker = JsWorker(vm.prototypeFor(target, workerProto));
    final source = _load(url);
    ctx.schedule?.call(() {
      if (worker.terminated) return;
      if (source == null) {
        _failOnPage(worker, 'Failed to load worker script "$url"');
        return;
      }
      _start(worker, source, url, name);
    }, 0);
    return worker;
  }

  /// The text of the worker script at [url], or `null` when it cannot be read.
  String? _load(String url) {
    final local = fetch.local(url);
    if (local != null) return utf8.decode(local.bytes, allowMalformed: true);
    return ctx.loadScript?.call(url);
  }

  // ───────────── page side ─────────────

  void _terminate(JsWorker worker) {
    worker.terminated = true;
    worker.scope?.closed = true;
    worker.scope?.timers.clear();
  }

  void _failOnPage(JsWorker worker, String message) {
    targets.fire(
      worker,
      'error',
      eventClass: 'ErrorEvent',
      cancelable: true,
      properties: {'message': message, 'filename': '', 'lineno': 0, 'colno': 0},
    );
  }

  void _toPage(JsWorker worker, Object? message) {
    if (worker.terminated) return;
    targets.fire(
      worker,
      'message',
      eventClass: 'MessageEvent',
      properties: {
        'data': message,
        'origin': '',
        'lastEventId': '',
        'source': null,
        'ports': vm.newArray(),
      },
    );
  }

  // ───────────── worker side ─────────────

  void _start(JsWorker worker, String source, String url, String name) {
    final inner = Interpreter()..installBuiltins();
    final scope = WorkerScope(inner, worker, name);
    worker.scope = scope;
    inner.onConsole = (level, text) => vm.onConsole?.call(level, text);
    inner.onUnhandledRejection = (reason) =>
        _failInWorker(scope, inner.toStringValue(reason));
    if (vm.refusesStringCompile != null) {
      inner.refusesStringCompile = () => _workerRefusal(scope);
    }
    _installScope(scope, url);
    _run(scope, () => inner.runScript(source));
  }

  /// The refusal of the page's policy to compile a string, which a worker
  /// of the page follows; a violation it raises reaches the worker.
  String? _workerRefusal(WorkerScope scope) {
    final judge = vm.refusesStringCompile;
    if (judge == null) return null;
    final before = ctx.violationSink;
    ctx.violationSink = (fields) => _violationInWorker(scope, fields);
    try {
      return judge();
    } finally {
      ctx.violationSink = before;
    }
  }

  void _violationInWorker(WorkerScope scope, Map<String, Object?> fields) {
    ctx.schedule?.call(() {
      _run(scope, () {
        final inner = scope.vm;
        final event = inner.newObject()..put('type', 'securitypolicyviolation');
        fields.forEach(event.put);
        event
          ..put('target', inner.globalObject)
          ..put('currentTarget', inner.globalObject);
        final handler = inner.globalObject.lookup('onsecuritypolicyviolation');
        if (handler is JsFunction) {
          inner.call1(handler, inner.globalObject, event);
        }
        final listeners = scope.listeners['securitypolicyviolation'];
        for (final listener in List.of(listeners ?? const [])) {
          _invoke(inner, listener, event);
        }
      });
    }, 0);
  }

  /// Runs [body] as one task of [scope] under the instruction budget,
  /// reporting what it throws as an `error` event on the page's worker.
  void _run(WorkerScope scope, void Function() body) {
    if (scope.closed) return;
    final inner = scope.vm;
    final saved = inner.fuel;
    inner.fuel = taskBudget;
    try {
      body();
      inner.runMicrotasks();
    } on JsThrow catch (thrown) {
      _failInWorker(scope, _describe(inner, thrown.value));
    } on JsSyntaxError catch (error) {
      _failInWorker(scope, 'SyntaxError: ${error.message}');
    } on FuelExhausted {
      _failInWorker(scope, 'Script stopped: it ran too long without yielding.');
    } finally {
      inner.fuel = saved;
    }
  }

  String _describe(Interpreter inner, Object? value) {
    if (value is JsErrorObject) {
      final message = inner.getProp(value, 'message');
      final name = inner.getProp(value, 'name');
      return '${inner.toStringValue(name)}: ${inner.toStringValue(message)}';
    }
    return inner.inspect(value, top: false);
  }

  void _failInWorker(WorkerScope scope, String message) {
    final worker = scope.worker;
    ctx.schedule?.call(() {
      if (worker.terminated) return;
      final handled = !targets.fire(
        worker,
        'error',
        eventClass: 'ErrorEvent',
        cancelable: true,
        atomic: true,
        properties: {
          'message': 'Uncaught $message',
          'filename': '',
          'lineno': 0,
          'colno': 0,
        },
      );
      if (!handled) vm.onConsole?.call('error', 'Uncaught $message');
    }, 0);
  }

  void _deliverToWorker(JsWorker worker, Object? message) {
    final scope = worker.scope;
    if (scope == null) {
      // The worker has not started: try again after it has.
      if (!worker.terminated) {
        ctx.schedule?.call(() => _deliverToWorker(worker, message), 0);
      }
      return;
    }
    final inner = scope.vm;
    // The copy made at send time went into the page's interpreter; bring it
    // across once more now that the worker's exists.
    final received = switch (identical(scope.vm, vm)) {
      true => message,
      false => RealmClone(vm, inner).copy(message),
    };
    _run(scope, () {
      final event = inner.newObject()
        ..put('type', 'message')
        ..put('data', received)
        ..put('origin', '')
        ..put('lastEventId', '')
        ..put('source', null)
        ..put('target', inner.globalObject)
        ..put('currentTarget', inner.globalObject)
        ..put('ports', inner.newArray());
      final handler = inner.globalObject.lookup('onmessage');
      if (handler is JsFunction) {
        inner.call1(handler, inner.globalObject, event);
      }
      for (final listener in List.of(scope.listeners['message'] ?? const [])) {
        _invoke(inner, listener, event);
      }
    });
  }

  void _invoke(Interpreter inner, Object? listener, JsObject event) {
    switch (listener) {
      case final JsFunction function:
        inner.call1(function, inner.globalObject, event);
      case final JsObject object:
        final handle = inner.getProp(object, 'handleEvent');
        if (handle is JsFunction) inner.call1(handle, object, event);
    }
  }

  void _installScope(WorkerScope scope, String url) {
    final inner = scope.vm;
    final global = inner.globalObject;
    global
      ..put('self', global)
      ..put('name', scope.name);
    final location = inner.newObject()
      ..put('href', url)
      ..put('origin', 'null')
      ..put('pathname', url)
      ..put('search', '')
      ..put('hash', '');
    global.put('location', location);
    final navigator = inner.newObject()
      ..put('userAgent', 'fluffy')
      ..put('language', 'en-US')
      ..put('hardwareConcurrency', 1)
      ..put('onLine', true);
    global.put('navigator', navigator);
    final performance = inner.newObject();
    inner.method(
      performance,
      'now',
      (_, _) => ctx.now?.call() ?? 0,
    );
    global.put('performance', performance);
    inner.method(global, 'postMessage', (_, args) {
      if (scope.closed) return undefined;
      final message = RealmClone(inner, vm).copy(argAt(args, 0));
      ctx.schedule?.call(() => _toPage(scope.worker, message), 0);
      return undefined;
    }, arity: 1);
    inner.method(global, 'close', (_, _) {
      scope.closed = true;
      scope.timers.clear();
      return undefined;
    });
    inner.method(global, 'addEventListener', (_, args) {
      final callback = argAt(args, 1);
      if (callback is! JsObject) return undefined;
      final list = scope.listeners.putIfAbsent(
        inner.toStringValue(argAt(args, 0)),
        () => [],
      );
      if (!list.any((known) => identical(known, callback))) list.add(callback);
      return undefined;
    }, arity: 2);
    inner.method(global, 'removeEventListener', (_, args) {
      scope.listeners[inner.toStringValue(argAt(args, 0))]?.removeWhere(
        (known) => identical(known, argAt(args, 1)),
      );
      return undefined;
    }, arity: 2);
    inner.method(global, 'importScripts', (_, args) {
      for (final argument in args) {
        final target = inner.toStringValue(argument);
        final text = _load(target);
        if (text == null) {
          inner.throwError('NetworkError', 'Failed to load "$target"');
        }
        inner.runScript(text);
      }
      return undefined;
    });
    _installTimers(scope);
    global.nonEnumerable = {
      ...?global.nonEnumerable,
      'self',
      'postMessage',
      'close',
      'addEventListener',
      'removeEventListener',
      'importScripts',
      'setTimeout',
      'setInterval',
      'clearTimeout',
      'clearInterval',
    };
  }

  void _installTimers(WorkerScope scope) {
    final inner = scope.vm;
    final global = inner.globalObject;
    int start(List<Object?> args, {required bool repeat}) {
      final handler = argAt(args, 0);
      final isText = handler is! JsFunction;
      if (isText && inner.refusesStringCompile?.call() != null) return 0;
      final callback = switch (isText) {
        true => inner.toStringValue(handler),
        false => handler,
      };
      final delay = switch (argAt(args, 1)) {
        final num value when value > 0 => value.toInt(),
        _ => 0,
      };
      final extra = args.length > 2 ? args.sublist(2) : const <Object?>[];
      final id = scope.nextTimer++;
      scope.timers.add(id);
      void fire() {
        if (scope.closed || !scope.timers.contains(id)) return;
        if (!repeat) scope.timers.remove(id);
        _run(scope, () {
          switch (callback) {
            case final JsFunction function:
              inner.callFunction(function, inner.globalObject, extra);
            case final String text:
              inner.runScript(text);
          }
        });
        if (repeat && scope.timers.contains(id)) {
          ctx.schedule?.call(fire, delay < 1 ? 1 : delay);
        }
      }

      ctx.schedule?.call(fire, delay);
      return id;
    }

    inner.method(
      global,
      'setTimeout',
      (_, args) => start(args, repeat: false),
      arity: 2,
    );
    inner.method(
      global,
      'setInterval',
      (_, args) => start(args, repeat: true),
      arity: 2,
    );
    for (final name in const ['clearTimeout', 'clearInterval']) {
      inner.method(global, name, (_, args) {
        final id = argAt(args, 0);
        if (id is int) scope.timers.remove(id);
        return undefined;
      }, arity: 1);
    }
  }
}
