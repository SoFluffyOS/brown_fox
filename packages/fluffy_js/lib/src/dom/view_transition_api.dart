import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/string_set.dart';
import 'package:fluffy_js/src/dom/timers.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A `ViewTransition`: the three promises of one `startViewTransition()`.
final class JsViewTransition extends JsObject {
  JsViewTransition(
    super.proto,
    this.root,
    this.update,
    this.types, {
    required this.updateCallbackDone,
    required this.ready,
    required this.finished,
  });

  /// The element the transition is scoped to: the document element for the
  /// document's.
  final int root;
  final JsFunction? update;
  final JsStringSet types;
  final JsPromise updateCallbackDone;
  final JsPromise ready;
  final JsPromise finished;

  /// Promises `waitUntil()` was given that have not settled.
  var waiting = 0;
  var isDone = false;
  var wasCalled = false;
  var isUpdated = false;
  var isReady = false;
  Object? skipReason;

  @override
  String get className => 'ViewTransition';
}

/// `document.startViewTransition()` and `element.startViewTransition()`.
///
/// The page's update callback runs and the three promises settle in the
/// order the platform settles them, a frame apart as the platform does, but
/// no pseudo-element tree is made and nothing is cross-faded: the page just
/// changes. `finished` settles as soon as `ready` has, as when no animation
/// runs on the pseudo-elements.
final class ViewTransitionApi {
  ViewTransitionApi(this.ctx, this.exceptions, this.timers);

  final DomContext ctx;
  final DomExceptionApi exceptions;
  final TimerQueue timers;

  Interpreter get vm => ctx.vm;
  DocumentArena get arena => ctx.arena;

  late final JsObject _proto;
  late final JsObject _typesProto;
  final Map<int, JsViewTransition> _active = {};

  void install() {
    _proto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    _typesProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    for (final (name, proto) in [
      ('ViewTransition', _proto),
      ('ViewTransitionTypeSet', _typesProto),
    ]) {
      vm.defineConstructor(
        name,
        proto,
        (_, _) => vm.throwError(
          'TypeError',
          "Failed to construct '$name': Illegal constructor",
        ),
        (_, _) => vm.throwError(
          'TypeError',
          "Failed to construct '$name': Illegal constructor",
        ),
      );
      proto.put('@@toStringTag', name);
      proto.nonEnumerable = {...?proto.nonEnumerable, '@@toStringTag'};
    }
    installStringSetMembers(vm, _typesProto, 'ViewTransitionTypeSet');
    JsViewTransition self(Object? thisValue) {
      if (thisValue is JsViewTransition) return thisValue;
      vm.throwError('TypeError', 'Illegal invocation');
    }

    vm.accessor(
      _proto,
      'updateCallbackDone',
      (t, _) => self(t).updateCallbackDone,
    );
    vm.accessor(_proto, 'ready', (t, _) => self(t).ready);
    vm.accessor(_proto, 'finished', (t, _) => self(t).finished);
    vm.accessor(_proto, 'types', (t, _) => self(t).types);
    vm.accessor(_proto, 'transitionRoot', (t, _) => ctx.wrap(self(t).root));
    vm.method(_proto, 'skipTransition', (thisValue, _) {
      _skip(
        self(thisValue),
        exceptions.make(
          'AbortError',
          'Transition was skipped. skipTransition() called',
        ),
      );
      return undefined;
    });
    vm.method(_proto, 'waitUntil', (thisValue, args) {
      final transition = self(thisValue);
      if (args.isEmpty) {
        vm.throwError(
          'TypeError',
          "Failed to execute 'waitUntil' on 'ViewTransition': "
              '1 argument required, but only 0 present.',
        );
      }
      transition.waiting++;
      void settled() {
        transition.waiting--;
        _settleFinished(transition);
      }

      vm.promiseThen(
        vm.promiseResolveValue(args.first),
        vm.makeNative('', (_, _) {
          settled();
          return undefined;
        }),
        vm.makeNative('', (_, _) {
          settled();
          return undefined;
        }),
      );
      return undefined;
    }, arity: 1);
    vm.method(ctx.documentProto, 'startViewTransition', (thisValue, args) {
      final node = ctx.unwrap(thisValue);
      if (node != 0) vm.throwError('TypeError', 'Illegal invocation');
      return _start(ctx.documentElement(), argAt(args, 0), 'Document');
    });
    vm.method(ctx.elementProto, 'startViewTransition', (thisValue, args) {
      final node = ctx.unwrap(thisValue);
      if (node == DocumentArena.noNode || !arena.isElement(node)) {
        vm.throwError('TypeError', 'Illegal invocation');
      }
      return _start(node, argAt(args, 0), 'Element');
    });
    vm.accessor(ctx.documentProto, 'activeViewTransition', (_, _) {
      return _active[ctx.documentElement()];
    });
    vm.accessor(ctx.elementProto, 'activeViewTransition', (thisValue, _) {
      final node = ctx.unwrap(thisValue);
      if (node == DocumentArena.noNode) {
        vm.throwError('TypeError', 'Illegal invocation');
      }
      return _active[node];
    });
  }

  /// What `startViewTransition()` was given: the update callback and the
  /// types, or a `TypeError` as Chrome words it.
  (JsFunction?, List<String>) _options(Object? argument, String owner) {
    final where = "Failed to execute 'startViewTransition' on '$owner'";
    switch (argument) {
      case null || JsUndefined():
        return (null, const []);
      case final JsFunction callback:
        return (callback, const []);
      case final JsObject options:
        final update = vm.getProp(options, 'update');
        final JsFunction? callback;
        switch (update) {
          case null || JsUndefined():
            callback = null;
          case final JsFunction function:
            callback = function;
          default:
            vm.throwError(
              'TypeError',
              "$where: Failed to read the 'update' property from "
                  "'ViewTransitionOptions': The given value is not a function.",
            );
        }
        final listed = vm.getProp(options, 'types');
        switch (listed) {
          case null || JsUndefined():
            return (callback, const []);
          case final JsObject sequence:
            return (
              callback,
              [
                for (final item in vm.listFrom(sequence))
                  vm.toStringValue(item),
              ],
            );
          default:
            vm.throwError(
              'TypeError',
              "$where: Failed to read the 'types' property from "
                  "'ViewTransitionOptions': The provided value cannot be "
                  'converted to a sequence.',
            );
        }
      default:
        vm.throwError('TypeError', '$where: Overload resolution failed.');
    }
  }

  JsViewTransition _start(int root, Object? argument, String owner) {
    final (update, types) = _options(argument, owner);
    final transition = JsViewTransition(
      _proto,
      root,
      update,
      JsStringSet(_typesProto, {...types}, 'ViewTransitionTypeSet'),
      updateCallbackDone: vm.newPromise(),
      // The platform marks it handled: a transition that is skipped does not
      // report a rejection nobody asked for.
      ready: vm.newPromise()..handled = true,
      finished: vm.newPromise(),
    );
    if (_active[root] case final previous?) {
      _skip(
        previous,
        exceptions.make(
          'AbortError',
          'Transition was skipped. New ViewTransition started',
        ),
      );
    }
    _active[root] = transition;
    if (!ctx.visible) {
      _skip(
        transition,
        exceptions.make(
          'InvalidStateError',
          'Transition was aborted because of invalid state',
        ),
      );
      return transition;
    }
    _onFrame(() => _update(transition));
    return transition;
  }

  /// Runs [action] at the next frame.
  void _onFrame(void Function() action) {
    timers.requestFrame(
      vm.makeNative('', (_, _) {
        action();
        return undefined;
      }),
    );
  }

  /// Runs [action] as a task of its own.
  void _later(void Function() action) => ctx.schedule?.call(action, 0);

  void _update(JsViewTransition transition) {
    if (transition.isDone) return;
    _callUpdate(
      transition,
      then: () {
        if (transition.isDone) return;
        _onFrame(() => _animate(transition));
      },
    );
  }

  /// Calls the update callback, and settles `updateCallbackDone` with what
  /// it did; a callback that fails skips the transition.
  void _callUpdate(JsViewTransition transition, {void Function()? then}) {
    if (transition.wasCalled) return;
    transition.wasCalled = true;
    void done(Object? result) {
      final promise = vm.promiseResolveValue(result);
      vm.promiseThen(
        promise,
        vm.makeNative('', (_, _) {
          transition.isUpdated = true;
          vm.resolvePromise(transition.updateCallbackDone, undefined);
          _settleFinished(transition);
          then?.call();
          return undefined;
        }),
        vm.makeNative('', (_, args) {
          _rejected(transition, argAt(args, 0));
          return undefined;
        }),
      );
    }

    switch (transition.update) {
      case final JsFunction callback:
        vm.callThen(
          callback,
          undefined,
          const [],
          done,
          onError: (error) => _rejected(transition, error),
        );
      case null:
        done(undefined);
    }
  }

  void _rejected(JsViewTransition transition, Object? reason) {
    transition.isUpdated = true;
    vm.rejectPromise(transition.updateCallbackDone, reason);
    _skip(transition, reason);
    _settleFinished(transition);
  }

  /// The frame after the update: the new state is shown, which settles
  /// `ready`, and no animation keeps `finished` waiting.
  void _animate(JsViewTransition transition) {
    if (transition.isDone) return;
    transition.isReady = true;
    vm.resolvePromise(transition.ready, undefined);
    transition.isDone = true;
    _clear(transition);
    _settleFinished(transition);
  }

  void _skip(JsViewTransition transition, Object? reason) {
    if (transition.isDone) {
      return;
    }
    transition.isDone = true;
    transition.skipReason = reason;
    _clear(transition);
    if (!transition.wasCalled) _later(() => _callUpdate(transition));
    if (!transition.isReady) vm.rejectPromise(transition.ready, reason);
    _settleFinished(transition);
  }

  void _clear(JsViewTransition transition) {
    if (identical(_active[transition.root], transition)) {
      _active.remove(transition.root);
    }
  }

  /// `finished` follows `updateCallbackDone` once the transition is over.
  void _settleFinished(JsViewTransition transition) {
    if (!transition.isDone || !transition.isUpdated) return;
    if (transition.finished.state != 0 || transition.waiting > 0) return;
    final done = transition.updateCallbackDone;
    if (done.state == 2) {
      done.handled = true;
      vm.rejectPromise(transition.finished, done.value);
      return;
    }
    vm.resolvePromise(transition.finished, undefined);
  }
}
