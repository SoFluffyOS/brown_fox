part of 'interpreter.dart';

/// What a derived constructor that returns without calling `super` throws.
const String _missingSuperCall =
    "Must call super constructor in derived class before accessing 'this'";

/// Result of an `await` that parked the fiber.
final Object _suspended = Object();

extension Calls on Interpreter {
  /// A readable description of [value] for error messages.
  String describe(Object? value) {
    if (value is JsFunction) return 'function ${value.name}';
    if (value is String) return '"$value"';
    if (value is JsArray) return 'array';
    if (value is JsObject) return 'object';
    return toStringValue(value);
  }

  /// Calls [function] with `this` set to [thisValue].
  Object? callFunction(
    Object? function,
    Object? thisValue,
    List<Object?> args,
  ) {
    if (function is NativeFunction) {
      final profile = profiler;
      if (profile == null) return function.call(thisValue, args);
      final watch = Stopwatch()..start();
      try {
        return function.call(thisValue, args);
      } finally {
        profile.record(function.name, watch.elapsedMicroseconds);
      }
    }
    if (function is JsClosure) return _callClosure(function, thisValue, args);
    if (function is BoundFunction) {
      return callFunction(function.target, function.boundThis, [
        ...function.boundArgs,
        ...args,
      ]);
    }
    throwError('TypeError', '${describe(function)} is not a function');
  }

  /// [callFunction] with one argument, without building an argument list when
  /// [function] is script code.
  Object? call1(Object? function, Object? thisValue, Object? a) =>
      _callDirect(function, thisValue, 1, a, undefined, undefined, undefined);

  /// [callFunction] with two arguments.
  Object? call2(Object? function, Object? thisValue, Object? a, Object? b) =>
      _callDirect(function, thisValue, 2, a, b, undefined, undefined);

  /// [callFunction] with three arguments.
  Object? call3(
    Object? function,
    Object? thisValue,
    Object? a,
    Object? b,
    Object? c,
  ) => _callDirect(function, thisValue, 3, a, b, c, undefined);

  /// [callFunction] with four arguments.
  Object? call4(
    Object? function,
    Object? thisValue,
    Object? a,
    Object? b,
    Object? c,
    Object? d,
  ) => _callDirect(function, thisValue, 4, a, b, c, d);

  Object? _callDirect(
    Object? function,
    Object? thisValue,
    int argc,
    Object? a,
    Object? b,
    Object? c,
    Object? d,
  ) {
    if (function is JsClosure) {
      final template = function.template;
      final plain =
          !template.isAsync &&
          !template.isGenerator &&
          template.kind != FunctionKindCode.constructor;
      if (plain && _depth < Interpreter.maxCallDepth) {
        return _runDirect(function, thisValue, argc, a, b, c, d);
      }
    }
    return callFunction(function, thisValue, switch (argc) {
      1 => [a],
      2 => [a, b],
      3 => [a, b, c],
      _ => [a, b, c, d],
    });
  }

  /// Runs script code called from Dart with up to four arguments written
  /// straight onto the stack.
  Object? _runDirect(
    JsClosure closure,
    Object? thisValue,
    int argc,
    Object? a,
    Object? b,
    Object? c,
    Object? d,
  ) {
    final template = closure.template;
    if (template.isPending) _compileLazily(template);
    _depth++;
    try {
      final fiber = mainFiber;
      final stopDepth = fiber.depth;
      final savedSp = fiber.sp;
      fiber.ensure(
        savedSp + argc + template.localCount + template.maxStack + 16,
      );
      final stack = fiber.stack;
      stack[savedSp] = a;
      if (argc > 1) stack[savedSp + 1] = b;
      if (argc > 2) stack[savedSp + 2] = c;
      if (argc > 3) stack[savedSp + 3] = d;
      final frame = fiber.pushFrame(closure, savedSp, savedSp)
        ..exit = FrameExit.entry
        ..thisValue = _boundThis(template, thisValue);
      _initFrame(fiber, frame, argc, null);
      try {
        return _run(fiber, stopDepth);
      } finally {
        fiber.sp = savedSp;
      }
    } finally {
      _depth--;
    }
  }

  /// Calls [function] as a constructor, `new function(...args)`.
  Object? construct(
    Object? function,
    List<Object?> args, [
    JsObject? newTarget,
  ]) {
    if (function is NativeFunction) {
      final native = function.construct;
      if (native == null) {
        throwError('TypeError', '${function.name} is not a constructor');
      }
      return native(args, newTarget ?? function);
    }
    if (function is BoundFunction) {
      return construct(function.target, [
        ...function.boundArgs,
        ...args,
      ], newTarget);
    }
    if (function is! JsClosure || !function.isConstructor) {
      throwError('TypeError', '${describe(function)} is not a constructor');
    }
    final target = newTarget ?? function;
    JsObject? instance;
    if (!function.isDerived) {
      final prototype = getProp(target, 'prototype');
      instance = JsObject(switch (prototype) {
        final JsObject proto => proto,
        _ => objectProto,
      });
      _runFieldInitializers(function, instance);
    }
    final result = _callClosure(
      function,
      instance,
      args,
      newTarget: target,
      isConstruct: true,
    );
    if (result is JsObject) return result;
    if (instance != null) return instance;
    throwError('ReferenceError', _missingSuperCall);
  }

  void _runFieldInitializers(JsClosure owner, JsObject instance) {
    final fields = owner.fields;
    if (fields == null) return;
    for (final (key, initializer) in fields) {
      final value = switch (initializer) {
        final JsClosure closure => callFunction(closure, instance, const []),
        null => undefined,
      };
      instance.put(key, value);
    }
  }

  Object? _callClosure(
    JsClosure closure,
    Object? thisValue,
    List<Object?> args, {
    JsObject? newTarget,
    bool isConstruct = false,
  }) {
    final template = closure.template;
    if (template.isAsync && template.isGenerator) {
      return _callAsyncGenerator(closure, thisValue, args);
    }
    if (template.isAsync) return _callAsync(closure, thisValue, args);
    if (template.isGenerator) return _callGenerator(closure, thisValue, args);
    if (template.kind == FunctionKindCode.constructor && !isConstruct) {
      throwError(
        'TypeError',
        "Class constructor ${closure.name} cannot be invoked without 'new'",
      );
    }
    if (_depth >= Interpreter.maxCallDepth) {
      _depth = 0;
      throwError('RangeError', 'Maximum call stack size exceeded');
    }
    _depth++;
    try {
      final fiber = mainFiber;
      final stopDepth = fiber.depth;
      final savedSp = fiber.sp;
      final frame = _pushEntryFrame(fiber, closure, thisValue, args, newTarget);
      frame.isConstruct = isConstruct;
      try {
        final result = _run(fiber, stopDepth);
        if (isConstruct && result is! JsObject) return frame.thisValue;
        return result;
      } finally {
        fiber.sp = savedSp;
      }
    } finally {
      _depth--;
    }
  }

  /// Produces the code of a function whose body was left unparsed. A syntax
  /// error that only shows now reaches the script as a `SyntaxError`.
  void _compileLazily(FunctionTemplate template) {
    try {
      template.ensureCompiled();
    } on JsSyntaxError catch (error) {
      throwError('SyntaxError', error.message);
    }
    // A compile costs far more than its fuel says: a sliced run looks at
    // the clock at its next chance.
    _lookAtClockSoon();
  }

  Frame _pushEntryFrame(
    Fiber fiber,
    JsClosure closure,
    Object? thisValue,
    List<Object?> args,
    JsObject? newTarget,
  ) {
    final template = closure.template;
    if (template.isPending) _compileLazily(template);
    final base = fiber.sp;
    fiber.ensure(
      base + args.length + template.localCount + template.maxStack + 16,
    );
    final stack = fiber.stack;
    final count = args.length;
    for (var index = 0; index < count; index++) {
      stack[base + index] = args[index];
    }
    final frame = fiber.pushFrame(closure, base, base)
      ..exit = FrameExit.entry
      ..newTarget = newTarget
      ..thisValue = _boundThis(template, thisValue);
    _initFrame(fiber, frame, count, args);
    return frame;
  }

  Object? _boundThis(FunctionTemplate template, Object? thisValue) {
    if (template.kind != FunctionKindCode.normal || template.strict) {
      return thisValue;
    }
    if (thisValue == null || identical(thisValue, undefined)) {
      return globalObject;
    }
    if (thisValue is JsObject) return thisValue;
    // A sloppy function sees a primitive receiver as its wrapper object.
    return toObject(thisValue);
  }

  /// Lays out the locals of a new frame whose [argc] arguments already sit at
  /// its base, and moves the stack top past them.
  void _initFrame(Fiber fiber, Frame frame, int argc, List<Object?>? original) {
    final template = frame.closure.template;
    final base = frame.base;
    final stack = fiber.stack;
    final params = template.paramCount;
    if (template.plainEntry) {
      var slot =
          base +
          switch (argc < params) {
            true => argc,
            false => params,
          };
      final end = base + template.localCount;
      fiber.sp = end;
      while (slot < end) {
        stack[slot++] = undefined;
      }
      return;
    }
    if (template.usesArguments) {
      frame.arguments = switch (original) {
        null => stack.sublist(base, base + argc),
        _ => List<Object?>.of(original),
      };
    }
    List<Object?>? extras;
    if (template.restIndex >= 0 && argc > params) {
      extras = stack.sublist(base + params, base + argc);
    }
    final from = switch (argc < params) {
      true => base + argc,
      false => base + params,
    };
    final end = base + template.localCount;
    for (var index = from; index < end; index++) {
      stack[index] = undefined;
    }
    if (template.restIndex >= 0) {
      stack[base + template.restIndex] = newArray(extras ?? <Object?>[]);
    }
    fiber.sp = end;
  }

  /// Runs [fiber] until the frame stack falls back to [stopDepth], returning
  /// the value of the frame that finished, or [_suspended].
  Object? _run(Fiber fiber, int stopDepth) {
    if (_reactionsWaiting) _runWaitingReactions();
    _runs++;
    try {
      return _runLoop(fiber, stopDepth);
    } finally {
      _runs--;
    }
  }

  Object? _runLoop(Fiber fiber, int stopDepth) {
    while (true) {
      try {
        return _exec(fiber, stopDepth);
      } on JsThrow catch (thrown) {
        if (_unwind(fiber, thrown.value, stopDepth)) continue;
        _discardFrames(fiber, stopDepth);
        rethrow;
      } on FuelExhausted {
        _discardFrames(fiber, stopDepth);
        rethrow;
      } on BudgetExceeded {
        // The document would outgrow its allowance: the task ends, as it
        // does when it runs out of fuel, and no handler of the script runs.
        _discardFrames(fiber, stopDepth);
        rethrow;
      } on ScriptLimit catch (limit) {
        final wrapped = makeError(limit.type, limit.message);
        if (_unwind(fiber, wrapped, stopDepth)) continue;
        _discardFrames(fiber, stopDepth);
        throw JsThrow(wrapped);
      } on RangeError catch (error) {
        final wrapped = makeError('RangeError', error.toString());
        if (_unwind(fiber, wrapped, stopDepth)) continue;
        _discardFrames(fiber, stopDepth);
        throw JsThrow(wrapped);
      } on StackOverflowError {
        final wrapped = makeError(
          'RangeError',
          'Maximum call stack size exceeded',
        );
        if (_unwind(fiber, wrapped, stopDepth)) continue;
        _discardFrames(fiber, stopDepth);
        throw JsThrow(wrapped);
      }
    }
  }

  void _discardFrames(Fiber fiber, int stopDepth) {
    if (fiber.depth > stopDepth) fiber.depth = stopDepth;
    var reactions = false;
    while (fiber.handlers.isNotEmpty &&
        fiber.handlers.last.frameDepth > stopDepth) {
      final handler = fiber.handlers.removeLast();
      final floor = handler.catchIp;
      if (floor == _reactionFloor || floor == _upgradeFloor) reactions = true;
    }
    if (reactions) reactionQueue?.reactionsDropped();
  }

  bool _unwind(Fiber fiber, Object? exception, int stopDepth) {
    final returning = exception is GeneratorReturn;
    while (true) {
      if (fiber.handlers.isEmpty) return false;
      final handler = fiber.handlers.last;
      if (handler.frameDepth <= stopDepth) return false;
      fiber.handlers.removeLast();
      final floor = handler.catchIp;
      if (floor == _reactionFloor || floor == _upgradeFloor) {
        _reactionThrew(fiber, handler, exception);
        return true;
      }
      // A generator's `return` passes over `catch` blocks.
      if (returning && !handler.isFinally) continue;
      if (fiber.depth > handler.frameDepth) fiber.depth = handler.frameDepth;
      fiber.sp = handler.sp;
      fiber.ensure(fiber.sp + 4);
      fiber.stack[fiber.sp++] = exception;
      fiber.top.ip = handler.catchIp;
      return true;
    }
  }

  // ───────────── classes ─────────────

  JsClosure _makeClass(
    JsClosure constructor,
    JsFunction? parent,
    bool hasSuper,
  ) {
    JsObject? parentProto = objectProto;
    if (hasSuper) {
      if (parent == null) {
        parentProto = null;
      } else {
        final proto = getProp(parent, 'prototype');
        if (proto is! JsObject) {
          throwError(
            'TypeError',
            'Class extends value does not have a valid prototype property',
          );
        }
        parentProto = proto;
        constructor.proto = parent;
      }
    }
    final prototype = JsObject(parentProto)..hidesFromEnumeration = true;
    constructor.put('prototype', prototype);
    constructor.nonEnumerable = prototypeHiddenKeys;
    prototype.put('constructor', constructor);
    constructor.home = prototype;
    constructor.isDerived = hasSuper;
    constructor.parentClass = parent;
    constructor.fields = [];
    return constructor;
  }

  void _defineMethod(
    JsObject classObject,
    String key,
    Object? function,
    int flags,
  ) {
    if (flags & MethodFlags.staticBlock != 0) {
      if (function is JsClosure) callFunction(function, classObject, const []);
      return;
    }
    final isStatic = flags & MethodFlags.isStatic != 0;
    final target = switch (isStatic) {
      true => classObject,
      false => switch (classObject.lookup('prototype')) {
        final JsObject proto => proto,
        _ => classObject,
      },
    };
    if (flags & MethodFlags.field != 0) {
      if (isStatic) {
        final value = switch (function) {
          final JsClosure closure => callFunction(
            closure,
            classObject,
            const [],
          ),
          _ => function,
        };
        classObject.put(key, value);
        return;
      }
      if (classObject is JsClosure) {
        final initializer = switch (function) {
          final JsClosure closure => closure,
          _ => null,
        };
        classObject.fields?.add((key, initializer));
      }
      return;
    }
    if (function is JsClosure) function.home = target;
    if (flags & (MethodFlags.getter | MethodFlags.setter) != 0) {
      final existing = target.rawGet(key);
      final accessor = switch (existing) {
        final Accessor current when current is! RopeProperty => current,
        _ => Accessor(),
      };
      if (function is JsFunction) {
        switch (flags & MethodFlags.getter != 0) {
          case true:
            accessor.getter = function;
          case false:
            accessor.setter = function;
        }
      }
      target.put(key, accessor);
      target.nonEnumerable = {...?target.nonEnumerable, key};
      return;
    }
    target.put(key, function);
    // Class methods are not enumerable, unlike fields.
    target.nonEnumerable = {...?target.nonEnumerable, key};
  }

  // ───────────── generators ─────────────

  Object? _callGenerator(
    JsClosure closure,
    Object? thisValue,
    List<Object?> args,
  ) {
    final fiber = Fiber(256);
    final body = JsClosure(closure.proto, closure.template, closure.upvalues)
      ..home = closure.home;
    _pushEntryFrame(fiber, body, thisValue, args, null);
    final own = closure.lookup('prototype');
    return JsGenerator(switch (own) {
      final JsObject found => found,
      _ => generatorProto,
    }, fiber);
  }

  JsObject _iterResult(Object? value, {required bool done}) {
    final result = newObject();
    result.put('value', value);
    result.put('done', done);
    return result;
  }

  /// Runs a generator to its next `yield`. [mode] is 0 for `next`, 1 for
  /// `throw` and 2 for `return`.
  Object? resumeGenerator(JsGenerator generator, Object? value, int mode) {
    if (generator.state == 2) {
      throwError('TypeError', 'Generator is already running');
    }
    if (generator.state == 3 || (generator.state == 0 && mode != 0)) {
      generator.state = 3;
      if (mode == 1) throw JsThrow(value);
      return _iterResult(switch (mode == 2) {
        true => value,
        false => undefined,
      }, done: true);
    }
    final fiber = generator.fiber;
    final started = generator.state == 1;
    generator.state = 2;
    try {
      if (started) {
        switch (mode) {
          case 0:
            fiber.ensure(fiber.sp + 2);
            fiber.stack[fiber.sp++] = value;
          case 1:
            if (!_unwind(fiber, value, 0)) {
              generator.state = 3;
              throw JsThrow(value);
            }
          default:
            if (!_unwind(fiber, GeneratorReturn(value), 0)) {
              generator.state = 3;
              _discardFrames(fiber, 0);
              return _iterResult(value, done: true);
            }
        }
      }
      final result = _run(fiber, 0);
      if (identical(result, _suspended)) {
        generator.state = 1;
        return _iterResult(fiber.yielded, done: false);
      }
      generator.state = 3;
      return _iterResult(result, done: true);
    } on JsThrow catch (thrown) {
      generator.state = 3;
      final returned = thrown.value;
      if (returned is GeneratorReturn) {
        return _iterResult(returned.value, done: true);
      }
      rethrow;
    }
  }

  // ───────────── async functions ─────────────

  JsPromise newPromise() => JsPromise(promiseProto);

  Object? _callAsync(JsClosure closure, Object? thisValue, List<Object?> args) {
    final promise = newPromise();
    final fiber = Fiber(256)..promise = promise;
    final async = JsClosure(closure.proto, closure.template, closure.upvalues)
      ..home = closure.home;
    _pushEntryFrame(fiber, async, thisValue, args, null);
    _drive(fiber, promise, null, resume: false, isThrow: false);
    return promise;
  }

  void _drive(
    Fiber fiber,
    JsPromise promise,
    Object? value, {
    required bool resume,
    required bool isThrow,
  }) {
    try {
      if (resume && isThrow) {
        if (!_unwind(fiber, value, 0)) {
          rejectPromise(promise, value);
          return;
        }
      }
      if (resume && !isThrow) {
        fiber.ensure(fiber.sp + 2);
        fiber.stack[fiber.sp++] = value;
      }
    } on JsThrow catch (thrown) {
      rejectPromise(promise, thrown.value);
      return;
    }
    _runThen(
      fiber,
      0,
      (result) {
        if (identical(result, _suspended)) return;
        resolvePromise(promise, result);
      },
      onError: (error) => rejectPromise(promise, error),
    );
  }

  /// Parks the running async fiber on [value].
  Object? _await(Fiber fiber, Object? value) {
    final generator = fiber.asyncGenerator;
    if (generator != null) {
      final awaited = promiseResolveValue(value);
      _subscribe(
        awaited,
        (result) => _stepAsyncGenerator(generator, result, isThrow: false),
        (reason) => _stepAsyncGenerator(generator, reason, isThrow: true),
      );
      return _suspended;
    }
    final promise = fiber.promise;
    if (promise == null) {
      throwError('SyntaxError', 'await is only valid in async functions');
    }
    final awaited = promiseResolveValue(value);
    _subscribe(
      awaited,
      (result) => _drive(fiber, promise, result, resume: true, isThrow: false),
      (reason) => _drive(fiber, promise, reason, resume: true, isThrow: true),
    );
    return _suspended;
  }

  // ───────────── async generators ─────────────

  Object? _callAsyncGenerator(
    JsClosure closure,
    Object? thisValue,
    List<Object?> args,
  ) {
    final fiber = Fiber(256);
    final body = JsClosure(closure.proto, closure.template, closure.upvalues)
      ..home = closure.home;
    _pushEntryFrame(fiber, body, thisValue, args, null);
    final own = closure.lookup('prototype');
    final generator = JsAsyncGenerator(switch (own) {
      final JsObject found => found,
      _ => asyncGeneratorProto,
    }, fiber);
    fiber.asyncGenerator = generator;
    return generator;
  }

  /// `next`, `throw` or `return` on an async generator: queues the call and
  /// answers with a promise.
  JsPromise asyncGeneratorEnqueue(
    JsAsyncGenerator generator,
    int mode,
    Object? value,
  ) {
    final promise = newPromise();
    generator.queue.add(AsyncGeneratorRequest(mode, value, promise));
    if (generator.state != 2) _drainAsyncGenerator(generator);
    return promise;
  }

  void _drainAsyncGenerator(JsAsyncGenerator generator) {
    while (generator.queue.isNotEmpty && generator.state != 2) {
      final request = generator.queue.first;
      final finished =
          generator.state == 3 || (generator.state == 0 && request.mode != 0);
      if (finished) {
        generator.state = 3;
        generator.queue.removeFirst();
        switch (request.mode) {
          case 0:
            resolvePromise(request.promise, _iterResult(undefined, done: true));
          case 1:
            rejectPromise(request.promise, request.value);
          default:
            _subscribe(
              promiseResolveValue(request.value),
              (result) => resolvePromise(
                request.promise,
                _iterResult(result, done: true),
              ),
              (reason) => rejectPromise(request.promise, reason),
            );
        }
        continue;
      }
      final started = generator.state == 1;
      generator.state = 2;
      if (!started) {
        _runAsyncGenerator(generator);
        continue;
      }
      switch (request.mode) {
        case 0:
          _stepAsyncGenerator(generator, request.value, isThrow: false);
        case 1:
          _stepAsyncGenerator(generator, request.value, isThrow: true);
        default:
          _subscribe(
            promiseResolveValue(request.value),
            (result) {
              if (!_unwind(generator.fiber, GeneratorReturn(result), 0)) {
                _discardFrames(generator.fiber, 0);
                _completeAsyncGenerator(generator, result);
                return;
              }
              _runAsyncGenerator(generator);
            },
            (reason) => _stepAsyncGenerator(generator, reason, isThrow: true),
          );
      }
    }
  }

  /// Resumes a suspended body with [value] (or a throw of it).
  void _stepAsyncGenerator(
    JsAsyncGenerator generator,
    Object? value, {
    required bool isThrow,
  }) {
    final fiber = generator.fiber;
    try {
      if (isThrow) {
        if (!_unwind(fiber, value, 0)) {
          _failAsyncGenerator(generator, value);
          return;
        }
      } else {
        fiber.ensure(fiber.sp + 2);
        fiber.stack[fiber.sp++] = value;
      }
    } on JsThrow catch (thrown) {
      _failAsyncGenerator(generator, thrown.value);
      return;
    }
    _runAsyncGenerator(generator);
  }

  /// Runs the body to its next `await`, `yield` or end.
  void _runAsyncGenerator(JsAsyncGenerator generator) {
    final fiber = generator.fiber;
    fiber.yielding = false;
    try {
      final result = _run(fiber, 0);
      if (!identical(result, _suspended)) {
        _subscribe(
          promiseResolveValue(result),
          (value) => _completeAsyncGenerator(generator, value),
          (reason) => _failAsyncGenerator(generator, reason),
        );
        return;
      }
      if (!fiber.yielding) return;
      fiber.yielding = false;
      final yielded = fiber.yielded;
      fiber.yielded = null;
      _subscribe(
        promiseResolveValue(yielded),
        (value) {
          generator.state = 1;
          final request = generator.queue.removeFirst();
          resolvePromise(request.promise, _iterResult(value, done: false));
          _drainAsyncGenerator(generator);
        },
        (reason) => _stepAsyncGenerator(generator, reason, isThrow: true),
      );
    } on JsThrow catch (thrown) {
      final returned = thrown.value;
      if (returned is GeneratorReturn) {
        _completeAsyncGenerator(generator, returned.value);
        return;
      }
      _failAsyncGenerator(generator, thrown.value);
    }
  }

  void _completeAsyncGenerator(JsAsyncGenerator generator, Object? value) {
    generator.state = 3;
    if (generator.queue.isNotEmpty) {
      final request = generator.queue.removeFirst();
      resolvePromise(request.promise, _iterResult(value, done: true));
    }
    _drainAsyncGenerator(generator);
  }

  void _failAsyncGenerator(JsAsyncGenerator generator, Object? reason) {
    generator.state = 3;
    if (generator.queue.isNotEmpty) {
      final request = generator.queue.removeFirst();
      rejectPromise(request.promise, reason);
    }
    _drainAsyncGenerator(generator);
  }

  // ───────────── promises ─────────────

  JsPromise promiseResolveValue(Object? value) {
    if (value is JsPromise) return value;
    final promise = newPromise();
    resolvePromise(promise, value);
    return promise;
  }

  void resolvePromise(JsPromise promise, Object? value) {
    if (promise.state != 0) return;
    if (identical(value, promise)) {
      rejectPromise(
        promise,
        makeError('TypeError', 'Chaining cycle detected for promise'),
      );
      return;
    }
    if (value is JsObject) {
      Object? then;
      try {
        then = getProp(value, 'then');
      } on JsThrow catch (thrown) {
        rejectPromise(promise, thrown.value);
        return;
      }
      if (then is JsFunction) {
        microtasks.add(() {
          var called = false;
          final resolve = makeNative('resolve', (_, args) {
            if (called) return undefined;
            called = true;
            resolvePromise(promise, switch (args.isEmpty) {
              true => undefined,
              false => args.first,
            });
            return undefined;
          });
          final reject = makeNative('reject', (_, args) {
            if (called) return undefined;
            called = true;
            rejectPromise(promise, switch (args.isEmpty) {
              true => undefined,
              false => args.first,
            });
            return undefined;
          });
          callThen(
            then,
            value,
            [resolve, reject],
            _ignore,
            onError: (error) {
              if (called) return;
              called = true;
              rejectPromise(promise, error);
            },
          );
        });
        return;
      }
    }
    promise.state = 1;
    promise.value = value;
    final reactions = List<void Function()>.of(promise.onFulfilled);
    promise.onFulfilled.clear();
    promise.onRejected.clear();
    microtasks.addAll(reactions);
  }

  void rejectPromise(JsPromise promise, Object? reason) {
    if (promise.state != 0) return;
    promise.state = 2;
    promise.value = reason;
    final reactions = List<void Function()>.of(promise.onRejected);
    promise.onFulfilled.clear();
    promise.onRejected.clear();
    microtasks.addAll(reactions);
    if (reactions.isEmpty && !promise.handled) {
      microtasks.add(() {
        if (!promise.handled) onUnhandledRejection?.call(reason);
      });
    }
  }

  void _subscribe(
    JsPromise promise,
    void Function(Object? value) onValue,
    void Function(Object? reason) onReason,
  ) {
    promise.handled = true;
    switch (promise.state) {
      case 0:
        promise.onFulfilled.add(() => onValue(promise.value));
        promise.onRejected.add(() => onReason(promise.value));
      case 1:
        microtasks.add(() => onValue(promise.value));
      default:
        microtasks.add(() => onReason(promise.value));
    }
  }

  /// `promise.then(onFulfilled, onRejected)` returning the derived promise.
  JsPromise promiseThen(
    JsPromise promise,
    Object? onFulfilled,
    Object? onRejected,
  ) {
    final derived = newPromise();
    _subscribe(
      promise,
      (value) {
        if (onFulfilled is! JsFunction) {
          resolvePromise(derived, value);
          return;
        }
        _react(onFulfilled, value, derived);
      },
      (reason) {
        if (onRejected is! JsFunction) {
          rejectPromise(derived, reason);
          return;
        }
        _react(onRejected, reason, derived);
      },
    );
    return derived;
  }

  /// Runs a promise reaction [handler] on [argument] and settles [derived]
  /// with what it gives, in a slice when one may stop it.
  void _react(JsFunction handler, Object? argument, JsPromise derived) {
    if (!_canSlice) {
      try {
        resolvePromise(derived, call1(handler, undefined, argument));
      } on JsThrow catch (thrown) {
        rejectPromise(derived, thrown.value);
      }
      return;
    }
    callThen(
      handler,
      undefined,
      [argument],
      (result) => resolvePromise(derived, result),
      onError: (error) => rejectPromise(derived, error),
    );
  }
}

void _ignore(Object? _) {}
