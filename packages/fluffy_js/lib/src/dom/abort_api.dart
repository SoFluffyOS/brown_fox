import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// An `AbortSignal`.
final class JsAbortSignal extends JsEventTarget {
  JsAbortSignal(super.proto);

  var aborted = false;
  Object? reason = undefined;

  /// Host callbacks to run when the signal aborts, like cancelling a fetch.
  final List<void Function()> algorithms = [];

  @override
  String get className => 'AbortSignal';
}

/// `AbortController` and `AbortSignal`.
final class AbortApi {
  AbortApi(this.ctx, this.targets, this.exceptions);

  final DomContext ctx;
  final EventTargets targets;
  final DomExceptionApi exceptions;

  late final JsObject signalProto;
  late final JsObject controllerProto;

  Interpreter get vm => ctx.vm;

  JsAbortSignal newSignal() => JsAbortSignal(signalProto);

  /// Aborts [signal] with [reason] and tells its listeners.
  void abort(JsAbortSignal signal, Object? reason) {
    if (signal.aborted) return;
    signal
      ..aborted = true
      ..reason = switch (identical(reason, undefined)) {
        true => exceptions.make(
          'AbortError',
          'signal is aborted without reason',
        ),
        false => reason,
      };
    for (final algorithm in List.of(signal.algorithms)) {
      algorithm();
    }
    signal.algorithms.clear();
    targets.fire(signal, 'abort');
  }

  void install() {
    signalProto = JsObject(targets.proto)..hidesFromEnumeration = true;
    controllerProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    JsAbortSignal self(Object? value) {
      if (value is JsAbortSignal) return value;
      vm.throwError('TypeError', 'Illegal invocation');
    }

    final signalConstructor = vm.defineConstructor(
      'AbortSignal',
      signalProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    vm.accessor(
      signalProto,
      'aborted',
      (thisValue, _) => self(thisValue).aborted,
    );
    vm.accessor(
      signalProto,
      'reason',
      (thisValue, _) => self(thisValue).reason,
    );
    vm.method(signalProto, 'throwIfAborted', (thisValue, _) {
      final signal = self(thisValue);
      if (signal.aborted) throw JsThrow(signal.reason);
      return undefined;
    });
    vm.method(signalConstructor, 'abort', (_, args) {
      final signal = newSignal();
      abort(signal, argAt(args, 0));
      return signal;
    });
    vm.method(signalConstructor, 'timeout', (_, args) {
      final signal = newSignal();
      final delay = vm.toNumber(argAt(args, 0));
      final setTimeout = vm.globalObject.lookup('setTimeout');
      if (setTimeout is JsFunction) {
        final fire = vm.makeNative('', (_, _) {
          abort(
            signal,
            exceptions.make('TimeoutError', 'signal timed out'),
          );
          return undefined;
        });
        vm.callFunction(setTimeout, undefined, [fire, delay]);
      }
      return signal;
    });
    vm.method(signalConstructor, 'any', (_, args) {
      final result = newSignal();
      for (final item in vm.listFrom(argAt(args, 0))) {
        if (item is! JsAbortSignal) continue;
        if (item.aborted) {
          abort(result, item.reason);
          return result;
        }
      }
      for (final item in vm.listFrom(argAt(args, 0))) {
        if (item is! JsAbortSignal) continue;
        item.algorithms.add(() => abort(result, item.reason));
      }
      return result;
    });
    signalConstructor.nonEnumerable = {
      ...?signalConstructor.nonEnumerable,
      'abort',
      'timeout',
      'any',
    };

    vm.defineConstructor(
      'AbortController',
      controllerProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'AbortController': Please use the 'new' operator.",
      ),
      (_, target) {
        final controller = JsObject(vm.prototypeFor(target, controllerProto));
        controller.put('\u0000signal', newSignal());
        controller.nonEnumerable = {'\u0000signal'};
        return controller;
      },
    );
    vm.accessor(controllerProto, 'signal', (thisValue, _) {
      if (thisValue is JsObject) return thisValue.lookup('\u0000signal');
      return undefined;
    });
    vm.method(controllerProto, 'abort', (thisValue, args) {
      if (thisValue is! JsObject) return undefined;
      final signal = thisValue.lookup('\u0000signal');
      if (signal is JsAbortSignal) abort(signal, argAt(args, 0));
      return undefined;
    });
  }
}
