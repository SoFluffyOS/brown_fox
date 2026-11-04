import 'dart:collection';
import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart' show BudgetExceeded, PageLimits;
import 'package:fluffy_js/src/ast/ast.dart';
import 'package:fluffy_js/src/builtins/bigint.dart';
import 'package:fluffy_js/src/builtins/regexp.dart';
import 'package:fluffy_js/src/builtins/typed_arrays.dart';
import 'package:fluffy_js/src/compiler/compiler.dart';
import 'package:fluffy_js/src/compiler/opcodes.dart';
import 'package:fluffy_js/src/lexer/lexer_export.dart';
import 'package:fluffy_js/src/parser/parser_export.dart';
import 'package:fluffy_js/src/vm/code_cache.dart';
import 'package:fluffy_js/src/vm/collection_keys.dart';
import 'package:fluffy_js/src/vm/function_template.dart';
import 'package:fluffy_js/src/vm/global_object.dart';
import 'package:fluffy_js/src/vm/live_cursor.dart';
import 'package:fluffy_js/src/vm/module_code.dart';
import 'package:fluffy_js/src/vm/property_cache.dart';
import 'package:fluffy_js/src/vm/rope.dart';
import 'package:fluffy_js/src/vm/values.dart';

part 'array_loops.dart';
part 'calls.dart';
part 'conversions.dart';
part 'exec.dart';
part 'frame_entries.dart';
part 'property_ops.dart';
part 'property_sites.dart';
part 'reactions.dart';
part 'rope_ops.dart';
part 'slices.dart';

/// Time and call counts per native function, for finding what is slow. Set
/// [Interpreter.profiler] to collect them.
final class VmProfiler {
  final Map<String, int> micros = {};
  final Map<String, int> calls = {};
  final Map<String, int> ticks = {};

  void tick(String where) => ticks[where] = (ticks[where] ?? 0) + 1;

  void record(String name, int elapsed) {
    micros[name] = (micros[name] ?? 0) + elapsed;
    calls[name] = (calls[name] ?? 0) + 1;
  }

  /// The busiest loops and calls of script code.
  List<String> hot([int count = 12]) {
    final places = ticks.keys.toList()
      ..sort((a, b) => ticks[b]!.compareTo(ticks[a]!));
    return [for (final place in places.take(count)) '$place: ${ticks[place]}'];
  }

  /// The slowest [count] natives as readable lines.
  List<String> top([int count = 15]) {
    final names = micros.keys.toList()
      ..sort((a, b) => micros[b]!.compareTo(micros[a]!));
    return [
      for (final name in names.take(count))
        '$name: ${micros[name]! ~/ 1000} ms in ${calls[name]} calls',
    ];
  }
}

/// One activation of a JavaScript function. Frames are reused: a [Fiber]
/// keeps the ones it has built and hands them out again, so a call allocates
/// nothing for its frame.
final class Frame {
  Frame(this.closure) : base = 0, returnSp = 0;

  JsClosure closure;

  /// Stack index of local slot 0.
  int base;

  /// Where the result is stored when the frame returns.
  int returnSp;

  int ip = 0;
  Object? thisValue;
  JsObject? newTarget;
  List<Object?>? arguments;

  /// What happens when the frame finishes: a [FrameExit].
  int exit = FrameExit.resume;

  /// The built-in whose callback this frame runs, when [exit] is
  /// [FrameExit.arrayLoop].
  CallbackLoop? loop;

  /// The value an assignment yields once its setter frame returns, when
  /// [exit] is [FrameExit.setterKeep].
  Object? pending;

  /// Whether it runs under `new`, which fixes up the result.
  bool isConstruct = false;
}

final class _Handler {
  const _Handler(
    this.frameDepth,
    this.catchIp,
    this.sp, {
    this.isFinally = false,
  });

  /// Whether this guards a `finally` block, which a generator's `return`
  /// must still run while it skips `catch` blocks.
  final bool isFinally;

  final int frameDepth;
  final int catchIp;
  final int sp;
}

/// An execution context with its own operand stack. Scripts and event
/// handlers share the main fiber; each `async` call gets one of its own so it
/// can suspend at `await`.
final class Fiber {
  Fiber([int capacity = 1024])
    : stack = List<Object?>.filled(capacity, undefined);

  List<Object?> stack;
  var sp = 0;

  /// The frames built so far; the first [depth] are active calls.
  final List<Frame> frames = [];

  /// How many calls are active.
  var depth = 0;
  final List<_Handler> handlers = [];

  /// The innermost active call.
  Frame get top => frames[depth - 1];

  /// Starts a call of [closure] whose locals begin at [base], in a recycled
  /// frame.
  @pragma('vm:prefer-inline')
  Frame pushFrame(JsClosure closure, int base, int returnSp) {
    assert(!closure.template.isPending, 'a frame for uncompiled code');
    if (depth == frames.length) {
      frames.add(Frame(closure));
    }
    final frame = frames[depth++];
    frame
      ..closure = closure
      ..base = base
      ..returnSp = returnSp
      ..ip = 0
      ..newTarget = null
      ..arguments = null
      ..exit = FrameExit.resume
      ..isConstruct = false;
    return frame;
  }

  /// The promise an async function settles, for suspended fibers.
  JsPromise? promise;

  /// The value a generator fiber last yielded.
  Object? yielded;

  /// Whether the last suspension was a `yield`, not an `await`.
  var yielding = false;

  /// The async generator this fiber runs, when it is one.
  JsAsyncGenerator? asyncGenerator;

  @pragma('vm:prefer-inline')
  void ensure(int needed) {
    if (needed <= stack.length) return;
    _grow(needed);
  }

  void _grow(int needed) {
    var next = stack.length * 2;
    while (next < needed) {
      next *= 2;
    }
    final grown = List<Object?>.filled(next, undefined);
    for (var index = 0; index < sp; index++) {
      grown[index] = stack[index];
    }
    stack = grown;
  }
}

/// What unwinds a generator's stack for `return(value)`: it runs the
/// `finally` blocks and no `catch` block sees it.
final class GeneratorReturn {
  const GeneratorReturn(this.value);

  final Object? value;
}

/// A generator object: a suspended fiber that runs a step at a time.
final class JsGenerator extends JsObject {
  JsGenerator(super.proto, this.fiber);

  final Fiber fiber;

  /// 0 not started, 1 suspended at a yield, 2 running, 3 finished.
  var state = 0;

  @override
  String get className => 'Generator';
}

/// One call of `next`, `throw` or `return` waiting on an async generator.
final class AsyncGeneratorRequest {
  AsyncGeneratorRequest(this.mode, this.value, this.promise);

  /// 0 `next`, 1 `throw`, 2 `return`.
  final int mode;
  final Object? value;
  final JsPromise promise;
}

/// An async generator object: a fiber that can both `await` and `yield`,
/// answering a queue of requests one at a time.
final class JsAsyncGenerator extends JsObject {
  JsAsyncGenerator(super.proto, this.fiber);

  final Fiber fiber;
  final Queue<AsyncGeneratorRequest> queue = Queue();

  /// 0 not started, 1 suspended at a yield, 2 running, 3 finished.
  var state = 0;

  @override
  String get className => 'AsyncGenerator';
}

/// A promise: pending, fulfilled or rejected, with reactions to run.
final class JsPromise extends JsObject {
  JsPromise(super.proto);

  /// 0 pending, 1 fulfilled, 2 rejected.
  var state = 0;
  Object? value;
  var handled = false;
  final List<void Function()> onFulfilled = [];
  final List<void Function()> onRejected = [];

  @override
  String get className => 'Promise';
}

/// The JavaScript virtual machine: realm objects, fibers, and the operations
/// the instruction loop and built-ins share.
final class Interpreter {
  /// Milliseconds since the epoch as `Date` reads them: the wall clock,
  /// unless a host runs the page on a clock of its own.
  double Function() epochNow = _wallEpoch;

  static double _wallEpoch() =>
      DateTime.now().millisecondsSinceEpoch.toDouble();

  Interpreter() {
    objectProto = JsObject()..hidesFromEnumeration = true;
    functionProto = JsObject(objectProto)..hidesFromEnumeration = true;
    arrayProto = JsObject(objectProto)..hidesFromEnumeration = true;
    stringProto = JsObject(objectProto)..hidesFromEnumeration = true;
    numberProto = JsObject(objectProto)..hidesFromEnumeration = true;
    booleanProto = JsObject(objectProto)..hidesFromEnumeration = true;
    errorProto = JsObject(objectProto)..hidesFromEnumeration = true;
    promiseProto = JsObject(objectProto)..hidesFromEnumeration = true;
    regExpProto = JsObject(objectProto)..hidesFromEnumeration = true;
    generatorProto = JsObject(objectProto)..hidesFromEnumeration = true;
    asyncGeneratorProto = JsObject(objectProto)..hidesFromEnumeration = true;
    asyncFunctionProto = JsObject(functionProto)..hidesFromEnumeration = true;
    generatorFunctionProto = JsObject(functionProto)
      ..hidesFromEnumeration = true;
    asyncGeneratorFunctionProto = JsObject(functionProto)
      ..hidesFromEnumeration = true;
    symbolProto = JsObject(objectProto)..hidesFromEnumeration = true;
    bigintProto = JsObject(objectProto)..hidesFromEnumeration = true;
    globalObject = JsGlobalObject(objectProto);
  }

  /// The latest successful regular expression match, for `RegExp.$1`.
  Match? lastRegExpMatch;

  late final JsObject objectProto;
  late final JsObject functionProto;
  late final JsObject arrayProto;

  /// `Array.prototype.values`, which every `arguments` object iterates with.
  Object? _argumentsIterator;

  /// The shape of a fresh `arguments` object: `@@iterator`, then `callee`.
  Shape? _argumentsShape;
  late final JsObject stringProto;
  late final JsObject numberProto;
  late final JsObject booleanProto;
  late final JsObject errorProto;
  late final JsObject promiseProto;
  late final JsObject regExpProto;
  late final JsObject generatorProto;
  late final JsObject asyncGeneratorProto;

  /// Prototypes of async, generator and async generator functions.
  late final JsObject asyncFunctionProto;
  late final JsObject generatorFunctionProto;
  late final JsObject asyncGeneratorFunctionProto;

  /// `%IteratorPrototype%`, which the iterator helpers hang from.
  late JsObject iteratorProto;
  late final JsObject symbolProto;
  late final JsObject bigintProto;
  late final JsGlobalObject globalObject;

  final Map<String, JsObject> errorProtos = {};

  /// Every symbol by the key its properties are stored under.
  final Map<String, JsSymbol> symbolsByKey = {};
  var _symbolCounter = 0;

  /// A new unique symbol, or the one registered under [key].
  JsSymbol symbolFor(String? description, {String? key}) {
    final storedKey = key ?? '@@${description ?? ''}#${++_symbolCounter}';
    return symbolsByKey.putIfAbsent(
      storedKey,
      () => JsSymbol(description, storedKey),
    );
  }

  final Fiber mainFiber = Fiber();

  /// Instructions left before the script is stopped.
  int fuel = 5000000;

  /// Units of allocation left to the task running now; the host sets it as
  /// each task starts. An array slot, four characters of a string and eight
  /// bytes of a buffer count one unit each. Fuel bounds what each
  /// instruction allocates on its own; this bounds what one instruction can
  /// make of the rest, as `Array(n)` or a string that doubles does.
  int allocationLeft = PageLimits.scriptAllocationUnits;

  /// The most characters a string may hold.
  int maxStringLength = PageLimits.stringLength;

  /// Spends [units] of the task's allocation, or stops the script once it
  /// is spent. It stays spent for the rest of the task, so a script that
  /// catches the error cannot go on allocating.
  void charge(int units) {
    allocationLeft -= units;
    if (allocationLeft < 0) throw _outOfMemory;
  }

  static const ScriptLimit _outOfMemory = ScriptLimit(
    'RangeError',
    'Out of memory',
  );

  /// Refuses a string of [length] characters past [maxStringLength] and
  /// charges the task for the [added] characters the join made new, so a loop
  /// that appends a little at a time costs what it builds, not what it
  /// copies.
  void chargeString(int length, int added) {
    if (length > maxStringLength) {
      throw const ScriptLimit('RangeError', 'Invalid string length');
    }
    charge(added >> 2);
  }

  /// Strings shorter than this cost nothing to concatenate and are not
  /// counted.
  static const int shortString = 1024;

  /// Fuel a sliced run keeps back from [fuel], so the loop counts it down
  /// a chunk at a time and looks at the clock between chunks.
  int _fuelReserve = 0;

  /// The fuel of the next chunk of a sliced run, which shrinks when chunks
  /// take long: a chunk of calls into the DOM, such as custom elements
  /// building their shadow trees, took 2 to 3 ms where a loop's took tens
  /// of microseconds, and a slice ran 20 ms past its end.
  int _chunkFuel = 256;

  /// When the chunk running now started, on [sliceClock].
  int _chunkAt = 0;

  /// Runs of the interpreter loop on the Dart stack, of any fiber.
  int _runs = 0;

  /// Where the DOM keeps reactions the interpreter runs as frames.
  ReactionQueue? reactionQueue;

  /// The `Array` constructor and the items `Array.from` takes from a
  /// source, which the array built-ins install, for `Array.from` with a
  /// mapper run in the loop.
  JsFunction? arrayConstructor;
  List<Object?> Function(Object? source)? arrayFromItems;

  /// The frame depth, fiber and runs at the built-in call in progress from
  /// a place in the loop that looks for deferred reactions after it, or -1.
  int _nativeSite = -1;
  Fiber? _nativeFiber;
  int _nativeRuns = 0;

  /// Whether reactions wait for the built-in call in progress to return.
  bool _reactionsWaiting = false;

  /// The fiber of the sliced run in progress, which alone may stop.
  Fiber? _slicedFiber;

  /// When the sliced run in progress started or resumed, on [sliceClock].
  int _sliceRunStart = 0;

  /// The run its slice stopped, waiting for [resumeSuspended].
  SlicedRun? _suspendedRun;

  /// The run of an async function's body the sliced run just called.
  SlicedRun? _calledAsync;

  /// When the time slice of script ends, in microseconds of [sliceClock],
  /// or -1 when script runs until it is done.
  int sliceEnd = -1;

  /// How many times a time slice stopped a run, for tests and profiling.
  int suspensions = 0;

  /// Asked when a sliced run passes [sliceEnd]: `true`, after moving
  /// [sliceEnd] on, lets it go on instead of stopping.
  bool Function()? sliceGoesOn;

  /// The clock [sliceEnd] is read on.
  static final Stopwatch sliceClock = Stopwatch()..start();

  /// Collects native call timings when set.
  VmProfiler? profiler;

  /// Callbacks run after the current task, in order.
  final Queue<void Function()> microtasks = Queue();

  /// Receives `console.*` output as `(level, text)`.
  void Function(String level, String text)? onConsole;

  /// Describes host objects (DOM nodes) for `console.log`.
  String? Function(JsObject object)? hostInspector;

  /// Asked before `eval`, the `Function` constructors or a string timer
  /// handler compile text as script: the message of the `EvalError` that
  /// refuses it, as a Content-Security-Policy without `'unsafe-eval'` does,
  /// or `null` to compile. Unset, every string compiles.
  String? Function()? refusesStringCompile;

  /// Throws the `EvalError` of [refusesStringCompile], when it refuses.
  void ensureStringCompiles() {
    if (refusesStringCompile?.call() case final message?) {
      throwError('EvalError', message);
    }
  }

  /// Receives promise rejections nobody handled.
  void Function(Object? reason)? onUnhandledRejection;

  int _depth = 0;

  /// Calls from Dart back into script, each of which nests the interpreter
  /// loop on the Dart stack.
  static const int maxCallDepth = 400;

  /// Calls the interpreter loop runs as frames of its own, off the Dart
  /// stack: about as deep as V8 lets a simple function recurse.
  static const int maxFrameDepth = 12000;

  /// Whether the interpreter loop asserts, before every instruction, that it
  /// stays in the code and in the operand stack room its frame was given.
  /// Only asserts run it; the test harnesses turn it on, so a compiler bug
  /// fails a test, while other debug runs (the benchmarks run with asserts)
  /// skip a check that costs about a tenth of their script time.
  static bool checkFrames = false;

  // ───────────── running code ─────────────

  /// Function bodies shorter than this many characters are parsed when the
  /// script is, not when the function is first called.
  int lazyBodyThreshold = defaultLazyBodyThreshold;

  /// Compiles [source] as a script. With [lazy], large function bodies are
  /// parsed and compiled when first called, so a syntax error inside one
  /// surfaces then rather than here.
  FunctionTemplate compile(String source, {bool lazy = true}) {
    scriptChars += source.length;
    final cache = codeCache;
    if (cache == null) return _compileScript(source, lazy, lazyBodyThreshold);
    final mode = switch (lazy) {
      true => CodeMode.script,
      false => CodeMode.eagerScript,
    };
    final key = CodeKey.of(source, mode, lazyBodyThreshold);
    if (cache.lookup(key) case CachedCode(
      source: final kept,
      script: final template?,
    ) when kept == source) {
      return template.toRealmCopy();
    }
    final threshold = lazyBodyThreshold;
    FunctionTemplate build() => _compileScript(source, lazy, threshold);
    if (cache.restore(key, source, build) case CachedCode(
      script: final template?,
    )) {
      return template.toRealmCopy();
    }
    final template = build();
    cache.store(key, CachedCode.script(source, template));
    return template.toRealmCopy();
  }

  static FunctionTemplate _compileScript(
    String source,
    bool lazy,
    int threshold,
  ) {
    final program = Parser(
      source,
      lazy: lazy,
      lazyThreshold: threshold,
    ).parseProgram();
    return Compiler(source).compileProgram(program);
  }

  /// Keeps compiled scripts and parsed modules for the next run of the same
  /// source, in this interpreter or another. `null` compiles every time.
  ScriptCodeCache? codeCache = MemoryCodeCache.shared;

  /// Property reads and writes at sites of script code that their caches
  /// did not answer, so the lookup ran in full: what seeding the caches of
  /// code read from the cache saves.
  int propertyMisses = 0;

  /// `arguments` objects made so far. A function that reads only
  /// `arguments.length` and `arguments[i]` makes none.
  int argumentsObjects = 0;

  /// Characters of script and module source this interpreter compiled or
  /// took from the code cache: how much code a page holds, for a host that
  /// estimates what keeping the page costs.
  int scriptChars = 0;

  /// Parses [source] as an ES module.
  ModuleUnit parseModule(String source) {
    scriptChars += source.length;
    final cache = codeCache;
    if (cache == null) return _parseModule(source, lazyBodyThreshold);
    final key = CodeKey.of(source, CodeMode.module, lazyBodyThreshold);
    if (cache.lookup(key) case CachedCode(
      source: final kept,
      module: final unit?,
    ) when kept == source) {
      return unit;
    }
    final threshold = lazyBodyThreshold;
    FunctionTemplate rebuild() =>
        compileModuleWrapper(_parseModule(source, threshold), source);
    if (cache.restore(key, source, rebuild) case CachedCode(
      module: final unit?,
    )) {
      return unit;
    }
    final unit = _parseModule(source, threshold);
    cache.store(key, CachedCode.module(source, unit));
    return unit;
  }

  static ModuleUnit _parseModule(String source, int threshold) =>
      Parser(source, lazy: true, lazyThreshold: threshold).parseModule();

  /// The module's wrapper function, ready to call with its four helpers.
  JsClosure instantiateModule(ModuleUnit unit, String source) {
    final compiled = moduleCode[unit] ??= compileModuleWrapper(unit, source);
    // A unit from the cache may run in several realms; each gets caches of
    // its own.
    final template = compiled.toRealmCopy();
    callFunction(
      JsClosure(functionProto, template, JsClosure.noUpvalues),
      globalObject,
      const [],
    );
    final made = globalObject.lookup('*module');
    globalObject.delete('*module');
    if (made is JsClosure) return made;
    throwError('TypeError', 'Could not create the module function');
  }

  /// Runs [source] as a script in the global scope and returns its value.
  Object? runScript(String source, {bool lazy = true}) {
    final template = compile(source, lazy: lazy);
    final closure = JsClosure(functionProto, template, JsClosure.noUpvalues);
    return callFunction(closure, globalObject, const []);
  }

  /// Runs [source] in the global scope like an indirect `eval`, returning the
  /// value of its last expression statement.
  Object? evalSource(String source) {
    final program = Parser(source).parseProgram();
    final template = Compiler(source).compileProgram(program, completion: true);
    return callFunction(
      JsClosure(functionProto, template, JsClosure.noUpvalues),
      globalObject,
      const [],
    );
  }

  /// Runs [source] for a direct `eval`. [scope] is the hidden argument the
  /// call site builds: the variable names, the caller's `this` and one cell per
  /// name, which the code then shares with the caller.
  Object? evalWithScope(String source, List<Object?> scope) {
    final names = scope.first as List<String>;
    final program = Parser(source).parseProgram();
    final template = Compiler(
      source,
    ).compileProgram(program, completion: true, outer: names);
    final upvalues = List<Cell>.of([
      for (final capture in template.captures)
        scope[2 + capture.captureIndex] as Cell,
    ], growable: false);
    return callFunction(
      JsClosure(functionProto, template, upvalues),
      scope[1],
      const [],
    );
  }

  /// Runs queued microtasks until none are left.
  void runMicrotasks() {
    var guard = 0;
    // A reaction its slice stopped holds the rest until it is done.
    while (microtasks.isNotEmpty && guard < 100000 && _suspendedRun == null) {
      final task = microtasks.removeFirst();
      task();
      guard++;
    }
  }

  // ───────────── object factories ─────────────

  JsObject newObject() => JsObject(objectProto);

  JsArray newArray([List<Object?>? items]) {
    if (items != null && items.length >= shortArray) charge(items.length);
    return JsArray(arrayProto, items);
  }

  /// Arrays shorter than this are not counted: a loop of `slice` or `map`
  /// over a few elements makes many and keeps few, and fuel bounds it.
  static const int shortArray = 256;

  /// A built-in function. [call1] is an optional form for exactly one
  /// argument, which must give the same result as [call].
  NativeFunction makeNative(
    String name,
    NativeCall call, {
    int arity = 0,
    NativeConstruct? construct,
    NativeCall1? call1,
  }) => NativeFunction(
    functionProto,
    name,
    call,
    arity: arity,
    construct: construct,
    call1: call1,
  );

  /// Runs [fill], which defines properties on [objects], the first time
  /// anything reads, writes or lists the properties of one of them.
  void fillOnFirstUse(List<JsObject> objects, void Function() fill) =>
      PendingFill.defer(objects, fill);

  /// Runs [step], which reads properties of [target], once the properties
  /// [target] waits for are made: now when it waits for none.
  void afterFill(JsObject target, void Function() step) {
    if (target.isPendingFill) {
      PendingFill.defer([target], step);
      return;
    }
    step();
  }

  /// Makes [name] on [target] the same function as its [existing] property,
  /// as `trimLeft` is `trimStart`.
  void alias(JsObject target, String name, String existing) =>
      afterFill(target, () => target.put(name, target.lookup(existing)));

  /// Defines a method on [target].
  ///
  /// [call1] and [call2] are optional forms for exactly one and two arguments
  /// that must give the same result as [call].
  void method(
    JsObject target,
    String name,
    NativeCall call, {
    int arity = 0,
    NativeCall1? call1,
    NativeCall2? call2,
  }) {
    final step = _MethodStep(this, target, name, call, call1, call2, arity);
    if (PendingFill.isSetting) {
      PendingFill.deferOne(target, step);
      return;
    }
    step.run();
  }

  /// Defines a method that reads at most one argument; the interpreter calls
  /// it without building an argument list.
  void method1(
    JsObject target,
    String name,
    NativeCall1 call, {
    int arity = 0,
  }) {
    final step = _Method1Step(this, target, name, call, arity);
    if (PendingFill.isSetting) {
      PendingFill.deferOne(target, step);
      return;
    }
    step.run();
  }

  /// Defines a method that reads at most two arguments; the interpreter calls
  /// it without building an argument list.
  void method2(
    JsObject target,
    String name,
    NativeCall2 call, {
    int arity = 0,
  }) {
    final step = _Method2Step(this, target, name, call, arity);
    if (PendingFill.isSetting) {
      PendingFill.deferOne(target, step);
      return;
    }
    step.run();
  }

  /// Defines a getter (and optional setter) on [target].
  void accessor(
    JsObject target,
    String name,
    NativeCall getter, [
    NativeCall? setter,
  ]) {
    final step = _AccessorStep(this, target, name, getter, setter);
    if (PendingFill.isSetting) {
      PendingFill.deferOne(target, step);
      return;
    }
    step.run();
  }

  /// An error of [type] (`TypeError`, ...), ready to throw.
  JsErrorObject makeError(String type, String message) {
    var proto = errorProtos[type];
    if (proto == null) {
      proto = JsObject(errorProto)..hidesFromEnumeration = true;
      proto.put('name', type);
      errorProtos[type] = proto;
    }
    final error = JsErrorObject(proto);
    error.put('message', message);
    error.nonEnumerable = errorHiddenKeys;
    error.put('stack', '$type: $message${stackTrace()}');
    return error;
  }

  /// The active calls, newest first, as `stack` lists them.
  String stackTrace() {
    final fiber = mainFiber;
    final frames = fiber.frames;
    final out = StringBuffer();
    for (
      var index = fiber.depth - 1, shown = 0;
      index >= 0 && shown < 10;
      index--, shown++
    ) {
      final frame = frames[index];
      final template = frame.closure.template;
      final name = switch (template.name.isEmpty) {
        true => '<anonymous>',
        false => template.name,
      };
      out.write('\n    at $name (line ${template.lineAt(frame.ip)})');
    }
    return out.toString();
  }

  /// Builds a `DOMException` once the DOM layer is installed.
  JsErrorObject Function(String name, String message)? domErrorFactory;

  /// Throws a `DOMException` named [name], or a plain error without a DOM.
  Never throwDomError(String name, String message) {
    final factory = domErrorFactory;
    if (factory == null) throwError(name, message);
    throw JsThrow(factory(name, message));
  }

  /// Throws a JavaScript error of [type].
  Never throwError(String type, String message) {
    throw JsThrow(makeError(type, '$message${_whereSuffix()}'));
  }

  Frame? get currentFrame {
    final fiber = mainFiber;
    if (fiber.depth == 0) return null;
    return fiber.top;
  }

  String _whereSuffix() => '';
}

/// A built-in method waiting to be made; see [Interpreter.method].
final class _MethodStep extends FillStep {
  const _MethodStep(
    this.vm,
    this.target,
    this.name,
    this.call,
    this.call1,
    this.call2,
    this.arity,
  );

  final Interpreter vm;
  final JsObject target;
  final String name;

  @override
  String get key => name;
  final NativeCall call;
  final NativeCall1? call1;
  final NativeCall2? call2;
  final int arity;

  @override
  void run() => target.put(
    name,
    NativeFunction(
      vm.functionProto,
      name,
      call,
      arity: arity,
      call1: call1,
      call2: call2,
    ),
  );
}

/// A built-in method of one argument waiting to be made.
final class _Method1Step extends FillStep {
  const _Method1Step(this.vm, this.target, this.name, this.call, this.arity);

  final Interpreter vm;
  final JsObject target;
  final String name;

  @override
  String get key => name;
  final NativeCall1 call;
  final int arity;

  @override
  void run() {
    final one = call;
    target.put(
      name,
      NativeFunction(
        vm.functionProto,
        name,
        (thisValue, args) => switch (args.length) {
          0 => one(thisValue, undefined),
          _ => one(thisValue, args[0]),
        },
        arity: arity,
        call1: one,
      ),
    );
  }
}

/// A built-in method of two arguments waiting to be made.
final class _Method2Step extends FillStep {
  const _Method2Step(this.vm, this.target, this.name, this.call, this.arity);

  final Interpreter vm;
  final JsObject target;
  final String name;

  @override
  String get key => name;
  final NativeCall2 call;
  final int arity;

  @override
  void run() {
    final two = call;
    target.put(
      name,
      NativeFunction(
        vm.functionProto,
        name,
        (thisValue, args) => switch (args.length) {
          0 => two(thisValue, undefined, undefined),
          1 => two(thisValue, args[0], undefined),
          _ => two(thisValue, args[0], args[1]),
        },
        arity: arity,
        call1: (thisValue, first) => two(thisValue, first, undefined),
        call2: two,
      ),
    );
  }
}

/// A built-in getter and setter waiting to be made.
final class _AccessorStep extends FillStep {
  const _AccessorStep(
    this.vm,
    this.target,
    this.name,
    this.getter,
    this.setter,
  );

  final Interpreter vm;
  final JsObject target;
  final String name;

  @override
  String get key => name;
  final NativeCall getter;
  final NativeCall? setter;

  @override
  void run() => target.put(
    name,
    Accessor(
      getter: AccessorNative(vm.functionProto, 'get ', name, getter),
      setter: switch (setter) {
        final call? => AccessorNative(
          vm.functionProto,
          'set ',
          name,
          call,
          arity: 1,
        ),
        null => null,
      },
    ),
  );
}
