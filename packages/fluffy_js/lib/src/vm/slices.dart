part of 'interpreter.dart';

/// A run of script that may stop when its time slice ends and carry on
/// from the same instruction later, through [Slices.resumeSuspended].
final class SlicedRun {
  SlicedRun._(
    this.fiber,
    this.stopDepth,
    this.savedSp,
    this.onResult,
    this.onError,
  );

  final Fiber fiber;

  /// The frame depth at which the run is over.
  final int stopDepth;

  /// The stack height the fiber goes back to when the run ends, or -1 to
  /// leave it as the run left it.
  final int savedSp;

  /// Takes the value the run finished with.
  final void Function(Object? result) onResult;

  /// Takes what the run threw; without it the throw goes on to whoever
  /// started or resumed the run.
  final void Function(Object? error)? onError;

  /// The fuel the run had left when its slice ended.
  int fuelLeft = 0;

  /// The run whose call of an async function this one runs the body of,
  /// which gets [promise] once the body awaits or ends.
  SlicedRun? parent;
  JsPromise? promise;
}

/// What the loop returns to a sliced run that called an async function,
/// whose body then runs as the next run of the slice.
final Object _switching = Object();

/// Time-sliced runs of script.
///
/// While [Interpreter.sliceEnd] is set, a run started here with no other
/// run of the interpreter loop on the Dart stack may stop once the clock
/// passes it, at a backward jump or a call, when every frame between it and
/// its start is a frame of the loop, so nothing on the Dart stack has to
/// unwind. It is kept as a [SlicedRun] for [resumeSuspended], and the code
/// that started it carries on as if it had returned: what the run's result
/// was for waits in its continuation. Nothing else may run script until it
/// is resumed and done, which the host makes sure of.
extension Slices on Interpreter {
  /// Fuel the loop counts down between looks at the clock, at most.
  static const int _chunk = 2000;

  /// The least fuel of a chunk.
  static const int _minChunk = 32;

  /// How long a chunk should take: the most a slice runs past its end.
  static const int _chunkMicros = 400;

  /// Whether a run waits to be resumed.
  bool get isSuspended => _suspendedRun != null;

  bool get _canSlice => sliceEnd >= 0 && _runs == 0 && _suspendedRun == null;

  /// Whether a run started now may be stopped by its time slice: a slice
  /// is set and no run of the loop is on the Dart stack.
  bool get canSlice => _canSlice;

  /// Calls [function] like [callFunction] and hands the result to [then],
  /// at once or, when its slice stopped it, once [resumeSuspended] has run
  /// it to the end. A throw goes to [onError] when given, else to the
  /// caller or to the code that resumed it.
  void callThen(
    Object? function,
    Object? thisValue,
    List<Object?> args,
    void Function(Object? result) then, {
    void Function(Object? error)? onError,
  }) {
    // A bound function's target is sliced as a call of it would be: a
    // promise reaction github.com binds ran 120 to 180 ms in one piece.
    if (function is BoundFunction && _canSlice) {
      var target = function.target;
      var receiver = function.boundThis;
      var arguments = [...function.boundArgs, ...args];
      while (target is BoundFunction) {
        arguments = [...target.boundArgs, ...arguments];
        receiver = target.boundThis;
        target = target.target;
      }
      if (target is JsClosure) {
        callThen(target, receiver, arguments, then, onError: onError);
        return;
      }
    }
    if (function is JsClosure && _canSlice) {
      final template = function.template;
      final plain =
          !template.isAsync &&
          !template.isGenerator &&
          template.kind != FunctionKindCode.constructor;
      if (plain) {
        final fiber = mainFiber;
        final stopDepth = fiber.depth;
        final savedSp = fiber.sp;
        _pushEntryFrame(fiber, function, thisValue, args, null);
        _sliceRun(SlicedRun._(fiber, stopDepth, savedSp, then, onError));
        return;
      }
      if (template.isAsync && !template.isGenerator) {
        final promise = newPromise();
        final fiber = Fiber(256)..promise = promise;
        final async = JsClosure(
          function.proto,
          template,
          function.upvalues,
        )..home = function.home;
        _pushEntryFrame(fiber, async, thisValue, args, null);
        _sliceRun(
          SlicedRun._(
            fiber,
            0,
            -1,
            (result) {
              if (!identical(result, _suspended)) {
                resolvePromise(promise, result);
              }
              then(promise);
            },
            (error) {
              rejectPromise(promise, error);
              then(promise);
            },
          ),
        );
        return;
      }
    }
    final Object? result;
    try {
      result = callFunction(function, thisValue, args);
    } on JsThrow catch (thrown) {
      if (onError == null) rethrow;
      onError(thrown.value);
      return;
    }
    then(result);
  }

  /// Runs [source] as a script in the global scope, in a slice when one
  /// may stop it, and hands its value to [then].
  void runScriptThen(
    String source, {
    void Function(Object? result) then = _ignore,
    bool lazy = true,
  }) {
    final template = compile(source, lazy: lazy);
    callThen(
      JsClosure(functionProto, template, JsClosure.noUpvalues),
      globalObject,
      const [],
      then,
    );
  }

  /// [resumeGenerator] for `next(undefined)` on a generator that is not
  /// running, its result handed to [then]; the generator's step may be
  /// sliced. A throw goes to [onError] when given, else on.
  void resumeGeneratorThen(
    JsGenerator generator,
    void Function(Object? result) then, {
    void Function(Object? error)? onError,
  }) {
    if (!_canSlice || generator.state != 1) {
      final Object? result;
      try {
        result = resumeGenerator(generator, undefined, 0);
      } on JsThrow catch (thrown) {
        if (onError == null) rethrow;
        onError(thrown.value);
        return;
      }
      then(result);
      return;
    }
    final fiber = generator.fiber;
    generator.state = 2;
    fiber.ensure(fiber.sp + 2);
    fiber.stack[fiber.sp++] = undefined;
    _runThen(
      fiber,
      0,
      (result) {
        if (identical(result, _suspended)) {
          generator.state = 1;
          then(_iterResult(fiber.yielded, done: false));
          return;
        }
        generator.state = 3;
        then(_iterResult(result, done: true));
      },
      onError: (error) {
        generator.state = 3;
        if (error is GeneratorReturn) {
          then(_iterResult(error.value, done: true));
          return;
        }
        if (onError == null) throw JsThrow(error);
        onError(error);
      },
    );
  }

  /// Runs [fiber] until it falls back to [stopDepth], in a slice when one
  /// may stop here, and hands what it finished with to [onResult].
  void _runThen(
    Fiber fiber,
    int stopDepth,
    void Function(Object? result) onResult, {
    void Function(Object? error)? onError,
  }) {
    final run = SlicedRun._(fiber, stopDepth, -1, onResult, onError);
    if (_canSlice) {
      _sliceRun(run);
      return;
    }
    final Object? result;
    try {
      result = _run(fiber, stopDepth);
    } on JsThrow catch (thrown) {
      if (onError == null) rethrow;
      onError(thrown.value);
      return;
    }
    onResult(result);
  }

  /// Carries on with the run its slice stopped, in a new slice; it may stop
  /// again. What it finishes with goes to its continuation, which may start
  /// and stop another run.
  void resumeSuspended() {
    final run = _suspendedRun;
    if (run == null) return;
    _suspendedRun = null;
    fuel = run.fuelLeft;
    _sliceRun(run);
  }

  /// Forgets the run its slice stopped, as for a page that goes away.
  void dropSuspended() {
    final run = _suspendedRun;
    if (run == null) return;
    _suspendedRun = null;
    _dropRun(run);
  }

  void _sliceRun(SlicedRun start) {
    var run = start;
    while (true) {
      _slicedFiber = run.fiber;
      _sliceRunStart = Interpreter.sliceClock.elapsedMicroseconds;
      _chunkAt = _sliceRunStart;
      if (fuel > _chunkFuel) {
        _fuelReserve = fuel - _chunkFuel;
        fuel = _chunkFuel;
      }
      _depth++;
      Object? result;
      Object? error;
      var failed = false;
      try {
        result = _run(run.fiber, run.stopDepth);
      } on ScriptSuspended {
        _endSlice();
        suspensions++;
        run.fuelLeft = fuel;
        _suspendedRun = run;
        return;
      } on JsThrow catch (thrown) {
        failed = true;
        error = thrown.value;
      } on Object {
        _endSlice();
        _dropRun(run);
        rethrow;
      }
      _endSlice();
      if (!failed && identical(result, _switching)) {
        // The run called an async function: its body runs first, in a
        // run of its own whose promise the caller gets.
        final child = _calledAsync;
        _calledAsync = null;
        if (child != null) {
          child.parent = run;
          run = child;
          continue;
        }
      }
      if (run.savedSp >= 0) run.fiber.sp = run.savedSp;
      final parent = run.parent;
      if (parent != null) {
        if (run.promise case final promise?) {
          if (failed) {
            rejectPromise(promise, error);
          } else if (!identical(result, _suspended)) {
            resolvePromise(promise, result);
          }
          final caller = parent.fiber;
          caller.ensure(caller.sp + 2);
          caller.stack[caller.sp++] = promise;
        }
        run = parent;
        continue;
      }
      if (failed) {
        final onError = run.onError;
        if (onError == null) throw JsThrow(error);
        onError(error);
        return;
      }
      run.onResult(result);
      return;
    }
  }

  /// Unwinds [run] and the runs that wait for it, after a throw no script
  /// handler may see, such as the end of the fuel.
  void _dropRun(SlicedRun run) {
    for (SlicedRun? cursor = run; cursor != null; cursor = cursor.parent) {
      _discardFrames(cursor.fiber, cursor.stopDepth);
      if (cursor.savedSp >= 0) cursor.fiber.sp = cursor.savedSp;
    }
  }

  /// Starts the body of the async [function] that the sliced run called
  /// with [args], in a fiber of its own, as [_callAsync] does; the loop
  /// returns [_switching] and the run goes on in it.
  void _startAsyncCall(
    JsClosure function,
    Object? thisValue,
    List<Object?> args,
  ) {
    final promise = newPromise();
    final fiber = Fiber(256)..promise = promise;
    final async = JsClosure(
      function.proto,
      function.template,
      function.upvalues,
    )..home = function.home;
    _pushEntryFrame(fiber, async, thisValue, args, null);
    _calledAsync = SlicedRun._(fiber, 0, -1, _ignore, null)..promise = promise;
  }

  /// Whether a call of [function] from [fiber] can run its async body as
  /// a run of the slice instead of nested on the Dart stack.
  @pragma('vm:prefer-inline')
  bool _switchesToAsync(JsClosure function, Fiber fiber) {
    final template = function.template;
    return template.isAsync &&
        !template.isGenerator &&
        template.kind != FunctionKindCode.constructor &&
        identical(fiber, _slicedFiber) &&
        _runs == 1;
  }

  void _endSlice() {
    _depth--;
    _slicedFiber = null;
    fuel += _fuelReserve;
    _fuelReserve = 0;
  }

  /// Makes the next backward jump or call of a sliced run look at the
  /// clock, after work that took longer than the fuel it counts for. The
  /// fuel of the chunk goes back to the reserve.
  void _lookAtClockSoon() {
    if (_slicedFiber == null || fuel <= 0) return;
    _fuelReserve += fuel;
    fuel = 0;
  }

  /// [fuel] fell below zero at a point where the run may stop: refuels
  /// from the reserve, or throws [FuelExhausted] when none is left, and
  /// says whether the slice is over for this run.
  @pragma('vm:never-inline')
  bool _fuelOut(Fiber fiber) {
    final now = Interpreter.sliceClock.elapsedMicroseconds;
    _sizeChunk(now);
    _refuel();
    final over =
        identical(fiber, _slicedFiber) && _runs == 1 && now >= sliceEnd;
    if (!over) return false;
    // The host may let the run go on while nothing waits for the turn.
    return !(sliceGoesOn?.call() ?? false);
  }

  /// Whether a sliced run that is about to compile a function body on its
  /// first call stops first: the compile takes several milliseconds and
  /// cannot be cut, so one that would start late in the slice starts the
  /// next one, unless nothing waits for the turn.
  @pragma('vm:never-inline')
  bool _stopsBeforeCompile(Fiber fiber) {
    if (!identical(fiber, _slicedFiber) || _runs != 1 || sliceEnd < 0) {
      return false;
    }
    final now = Interpreter.sliceClock.elapsedMicroseconds;
    // A run just resumed compiles, so every slice makes progress.
    final late =
        now >= sliceEnd - _compileMargin &&
        now - _sliceRunStart >= _compileMargin;
    if (!late) return false;
    return !(sliceGoesOn?.call() ?? false);
  }

  /// How much of a slice must be left for a compile to start in it.
  static const int _compileMargin = 3000;

  /// Sizes the next chunk by how long the one ending at [now] took, so
  /// the clock is looked at about every [_chunkMicros] whatever the script
  /// does between two backward jumps or calls.
  void _sizeChunk(int now) {
    final spent = now - _chunkAt;
    _chunkAt = now;
    if (spent > _chunkMicros) {
      _chunkFuel = math.max(_minChunk, _chunkFuel * _chunkMicros ~/ spent);
      return;
    }
    final quick = spent * 4 < _chunkMicros;
    if (quick && _chunkFuel < _chunk) {
      _chunkFuel = math.min(_chunk, _chunkFuel * 2);
    }
  }

  /// [fuel] fell below zero: takes the next chunk of the reserve, or throws
  /// [FuelExhausted] when the budget is spent.
  @pragma('vm:never-inline')
  void _refuel() {
    final reserve = _fuelReserve;
    if (reserve <= 0) throw const FuelExhausted();
    final take = switch (reserve < _chunkFuel) {
      true => reserve,
      false => _chunkFuel,
    };
    _fuelReserve = reserve - take;
    fuel += take;
  }
}
