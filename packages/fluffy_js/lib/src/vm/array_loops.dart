part of 'interpreter.dart';

/// The array methods that call a function on each element and can run it in
/// the interpreter loop instead of through a Dart call.
abstract final class LoopKind {
  static const int none = 0;
  static const int forEach = 1;
  static const int map = 2;
  static const int filter = 3;
  static const int find = 4;
  static const int findIndex = 5;
  static const int some = 6;
  static const int every = 7;
  static const int reduce = 8;
  static const int sort = 9;

  /// `Array.from` with a mapping function, which runs over the items the
  /// source gives.
  static const int from = 10;

  /// `Function.prototype.call` and `apply`, which hand a script function a
  /// frame of its own instead of a nested interpreter loop.
  static const int call = 11;
  static const int apply = 12;
}

/// What a frame does when it finishes.
abstract final class FrameExit {
  /// Resumes the caller's frame in the same loop.
  static const int resume = 0;

  /// Returns to the Dart code that started it.
  static const int entry = 1;

  /// Hands the result to a [CallbackLoop], which starts the next callback.
  static const int arrayLoop = 2;

  /// A constructor called by `new`: it yields the object it returned, else
  /// `this`.
  static const int construct = 3;

  /// A parent class constructor called by `super(...)`: as [construct],
  /// and the object also becomes the calling constructor's `this`.
  static const int superConstruct = 4;

  /// An object's `toString` called by a template literal: its result,
  /// converted to a string, replaces the object.
  static const int toText = 5;

  /// A setter called by an assignment: the assigned value, not the setter's
  /// return value, is the result of the assignment, and stays on the stack.
  static const int setterKeep = 6;

  /// The same for an assignment used as a statement: nothing stays.
  static const int setterDrop = 7;

  /// A reaction a DOM call deferred: when it returns, the next one starts,
  /// and its value is dropped.
  static const int reaction = 8;

  /// The constructor of a custom element an upgrade runs: when it returns
  /// the queue finishes the upgrade, and the next reaction starts.
  static const int upgrade = 9;
}

/// A built-in running a script callback over and over in the interpreter
/// loop. The callback frames sit on the stack like ordinary calls, so the
/// built-in costs no Dart recursion and no argument lists.
sealed class CallbackLoop {
  CallbackLoop(this.callback, this.resultSp, this.argBase);

  final JsClosure callback;

  /// Stack index that receives the method's result.
  final int resultSp;

  /// Where each callback frame starts.
  final int argBase;
}

/// One running `forEach`, `map`, `filter`, `find`, `findIndex`, `some`,
/// `every` or `reduce` over an array.
final class ArrayLoop extends CallbackLoop {
  ArrayLoop({
    required this.kind,
    required this.array,
    required JsClosure callback,
    required this.thisArg,
    required int resultSp,
    required int argBase,
  }) : list = array.list,
       super(callback, resultSp, argBase);

  final int kind;
  final JsArray array;
  final List<Object?> list;
  final Object? thisArg;

  /// The next element to visit.
  var index = 0;

  /// The element the running callback was given, and its position.
  Object? current;
  var currentIndex = 0;

  /// What `map` and `filter` collect, whether `map` copied a hole, and what
  /// `reduce` has accumulated.
  List<Object?>? output;
  var holes = false;
  Object? accumulator;
}

extension ArrayLoops on Interpreter {
  /// Prepares a loop for the built-in [kind] called on [thisValue] with
  /// [argc] arguments starting at [firstArg], or `null` when the built-in
  /// itself should run: another receiver, a callback that is not plain script
  /// code, or a `reduce` with nothing to start from.
  CallbackLoop? _beginArrayLoop(
    int kind,
    Object? thisValue,
    int argc,
    List<Object?> stack,
    int firstArg,
    int resultSp,
    int argBase,
  ) {
    if (kind == LoopKind.from) {
      return _beginFrom(thisValue, argc, stack, firstArg, resultSp, argBase);
    }
    if (thisValue is! JsArray) return null;
    // A subclass of Array gets its own kind of array back from `map` and
    // `filter`, which the built-in makes.
    final makesArray = kind == LoopKind.map || kind == LoopKind.filter;
    if (makesArray && !identical(thisValue.proto, arrayProto)) return null;
    final callback = stack[firstArg];
    if (callback is! JsClosure || !callback.template.runsInline) return null;
    if (kind == LoopKind.sort) {
      return switch (thisValue.frozen) {
        true => null,
        false => SortLoop(thisValue, callback, resultSp, argBase),
      };
    }
    final isReduce = kind == LoopKind.reduce;
    final loop = ArrayLoop(
      kind: kind,
      array: thisValue,
      callback: callback,
      thisArg: switch (argc >= 2 && !isReduce) {
        true => stack[firstArg + 1],
        false => undefined,
      },
      resultSp: resultSp,
      argBase: argBase,
    );
    switch (kind) {
      case LoopKind.map || LoopKind.filter:
        loop.output = <Object?>[];
      case LoopKind.reduce when argc >= 2:
        loop.accumulator = stack[firstArg + 1];
      case LoopKind.reduce:
        final list = loop.list;
        var start = 0;
        while (start < list.length && identical(list[start], hole)) {
          start++;
        }
        if (start >= list.length) return null;
        loop.accumulator = list[start];
        loop.index = start + 1;
    }
    return loop;
  }

  /// Prepares `Array.from(source, mapper)` called on `Array` itself with a
  /// mapper written in script: the source gives its items first, as the
  /// built-in takes them, and the mapper runs over them as `map`'s callback
  /// does, with an item and its index.
  CallbackLoop? _beginFrom(
    Object? thisValue,
    int argc,
    List<Object?> stack,
    int firstArg,
    int resultSp,
    int argBase,
  ) {
    final items = arrayFromItems;
    final plainArray = identical(thisValue, arrayConstructor);
    if (argc < 2 || items == null || !plainArray) return null;
    final mapper = stack[firstArg + 1];
    if (mapper is! JsClosure || !mapper.template.runsInline) return null;
    final thisArg = switch (argc >= 3) {
      true => stack[firstArg + 2],
      false => undefined,
    };
    final source = newArray(items(stack[firstArg]));
    return ArrayLoop(
      kind: LoopKind.from,
      array: source,
      callback: mapper,
      thisArg: thisArg,
      resultSp: resultSp,
      argBase: argBase,
    )..output = <Object?>[];
  }

  /// Takes the value the callback of [loop] returned (nothing on the first
  /// step), then either starts the callback for the next element, leaving its
  /// frame on top of [fiber], or finishes the method and leaves its result
  /// where the call had its function. Returns whether a callback started.
  bool _stepCallbackLoop(
    Fiber fiber,
    CallbackLoop loop,
    Object? returned,
    Frame? reuse,
  ) => switch (loop) {
    final ArrayLoop array => _stepArrayLoop(fiber, array, returned, reuse),
    final SortLoop sort => _stepSort(fiber, sort, returned, reuse),
  };

  /// Ends [loop] with [result]: drops the callback frame [reuse], which was
  /// on top, and leaves the result where the call had its function.
  void _endLoop(Fiber fiber, CallbackLoop loop, Frame? reuse, Object? result) {
    if (reuse != null) fiber.depth--;
    fiber.stack[loop.resultSp] = result;
    fiber.sp = loop.resultSp + 1;
  }

  bool _stepArrayLoop(
    Fiber fiber,
    ArrayLoop loop,
    Object? returned,
    Frame? reuse,
  ) {
    final first = reuse == null;
    final kind = loop.kind;
    final Object? found;
    var stopped = false;
    if (first) {
      found = null;
    } else {
      switch (kind) {
        case LoopKind.map || LoopKind.from:
          loop.output?.add(returned);
          found = null;
        case LoopKind.filter:
          if (toBoolean(returned)) loop.output?.add(loop.current);
          found = null;
        case LoopKind.find:
          stopped = toBoolean(returned);
          found = loop.current;
        case LoopKind.findIndex:
          stopped = toBoolean(returned);
          found = loop.currentIndex;
        case LoopKind.some:
          stopped = toBoolean(returned);
          found = true;
        case LoopKind.every:
          stopped = !toBoolean(returned);
          found = false;
        case LoopKind.reduce:
          loop.accumulator = returned;
          found = null;
        default:
          found = null;
      }
    }
    if (stopped) {
      _endLoop(fiber, loop, reuse, found);
      return false;
    }
    final list = loop.list;
    while (loop.index < list.length) {
      final position = loop.index++;
      final raw = list[position];
      final isHole = identical(raw, hole);
      var item = raw;
      if (isHole) {
        switch (kind) {
          case LoopKind.map:
            loop.output?.add(hole);
            loop.holes = true;
            continue;
          case LoopKind.find || LoopKind.findIndex || LoopKind.from:
            item = undefined;
          default:
            continue;
        }
      }
      loop.current = item;
      loop.currentIndex = position;
      _startCallback(fiber, loop, item, position, reuse);
      return true;
    }
    final result = switch (kind) {
      LoopKind.map => _loopMapResult(loop),
      LoopKind.filter || LoopKind.from => newArray(loop.output),
      LoopKind.findIndex => -1,
      LoopKind.some => false,
      LoopKind.every => true,
      LoopKind.reduce => loop.accumulator,
      _ => undefined,
    };
    _endLoop(fiber, loop, reuse, result);
    return false;
  }

  JsArray _loopMapResult(ArrayLoop loop) =>
      newArray(loop.output)..hasHoles = loop.holes;

  /// Starts the callback of [loop] on [item], in a new frame or, when the
  /// previous call's frame [reuse] is still on top, in that one.
  void _startCallback(
    Fiber fiber,
    ArrayLoop loop,
    Object? item,
    int position,
    Frame? reuse,
  ) {
    final callback = loop.callback;
    final template = callback.template;
    final base = loop.argBase;
    fuel--;
    if (fuel < 0) _refuel();
    var argc = 3;
    final Frame frame;
    final List<Object?> stack;
    if (reuse == null) {
      if (template.isPending) _compileLazily(template);
      if (fiber.depth > Interpreter.maxFrameDepth) {
        fiber.sp = base;
        throwError('RangeError', 'Maximum call stack size exceeded');
      }
      fiber.ensure(base + 4 + template.frameSize);
      stack = fiber.stack;
      frame = fiber.pushFrame(callback, base, base)
        ..exit = FrameExit.arrayLoop
        ..loop = loop
        ..thisValue = _boundThis(template, loop.thisArg);
    } else {
      stack = fiber.stack;
      frame = reuse
        ..ip = 0
        ..arguments = null;
    }
    if (loop.kind == LoopKind.reduce) {
      stack[base] = loop.accumulator;
      stack[base + 1] = item;
      stack[base + 2] = position;
      stack[base + 3] = loop.array;
      argc = 4;
    } else if (loop.kind == LoopKind.from) {
      stack[base] = item;
      stack[base + 1] = position;
      argc = 2;
    } else {
      stack[base] = item;
      stack[base + 1] = position;
      stack[base + 2] = loop.array;
    }
    _initFrame(fiber, frame, argc, null);
  }
}

/// One running `sort` with a script comparator: a merge sort from the bottom
/// up that stops at every comparison, so the comparator runs as a callback
/// frame. Equal elements keep their order.
final class SortLoop extends CallbackLoop {
  SortLoop(this.array, JsClosure comparator, int resultSp, int argBase)
    : super(comparator, resultSp, argBase) {
    final items = <Object?>[];
    for (final item in array.list) {
      if (identical(item, hole)) {
        holeCount++;
        continue;
      }
      if (identical(item, undefined)) {
        undefinedCount++;
        continue;
      }
      items.add(item);
    }
    source = items;
    target = List<Object?>.filled(items.length, null);
  }

  final JsArray array;
  late List<Object?> source;
  late List<Object?> target;
  var holeCount = 0;
  var undefinedCount = 0;

  /// The run length being merged, and where the current pair of runs starts
  /// and ends.
  var width = 1;
  var start = 0;
  var middle = 0;
  var end = 0;

  /// Read positions in the left and right run, and the write position.
  var left = 0;
  var right = 0;
  var out = 0;
  var merging = false;
}

extension SortLoops on Interpreter {
  /// Takes the comparator's answer for the pair last asked about (nothing on
  /// the first step), then either starts the comparator for the next pair or
  /// writes the sorted array back and leaves the array as the result.
  bool _stepSort(Fiber fiber, SortLoop loop, Object? returned, Frame? reuse) {
    final first = reuse == null;
    var source = loop.source;
    var target = loop.target;
    final count = source.length;
    if (!first) {
      final order = toNumber(returned);
      switch (order.isNaN || order <= 0) {
        case true:
          target[loop.out++] = source[loop.left++];
        case false:
          target[loop.out++] = source[loop.right++];
      }
    }
    while (loop.width < count) {
      if (!loop.merging) {
        if (loop.start >= count) {
          loop.source = target;
          loop.target = source;
          source = loop.source;
          target = loop.target;
          loop.width *= 2;
          loop.start = 0;
          continue;
        }
        loop.middle = math.min(loop.start + loop.width, count);
        loop.end = math.min(loop.start + 2 * loop.width, count);
        loop.left = loop.start;
        loop.right = loop.middle;
        loop.out = loop.start;
        loop.merging = true;
      }
      if (loop.left < loop.middle && loop.right < loop.end) {
        _startComparison(
          fiber,
          loop,
          source[loop.left],
          source[loop.right],
          reuse,
        );
        return true;
      }
      while (loop.left < loop.middle) {
        target[loop.out++] = source[loop.left++];
      }
      while (loop.right < loop.end) {
        target[loop.out++] = source[loop.right++];
      }
      loop.start = loop.end;
      loop.merging = false;
    }
    final list = loop.array.list
      ..clear()
      ..addAll(source);
    for (var index = 0; index < loop.undefinedCount; index++) {
      list.add(undefined);
    }
    for (var index = 0; index < loop.holeCount; index++) {
      list.add(hole);
    }
    if (loop.holeCount > 0) loop.array.hasHoles = true;
    _endLoop(fiber, loop, reuse, loop.array);
    return false;
  }

  void _startComparison(
    Fiber fiber,
    SortLoop loop,
    Object? a,
    Object? b,
    Frame? reuse,
  ) {
    final comparator = loop.callback;
    final template = comparator.template;
    final base = loop.argBase;
    fuel--;
    if (fuel < 0) _refuel();
    final Frame frame;
    if (reuse == null) {
      if (template.isPending) _compileLazily(template);
      if (fiber.depth > Interpreter.maxFrameDepth) {
        fiber.sp = base;
        throwError('RangeError', 'Maximum call stack size exceeded');
      }
      fiber.ensure(base + 2 + template.frameSize);
      frame = fiber.pushFrame(comparator, base, base)
        ..exit = FrameExit.arrayLoop
        ..loop = loop
        ..thisValue = _boundThis(template, undefined);
    } else {
      frame = reuse
        ..ip = 0
        ..arguments = null;
    }
    final stack = fiber.stack;
    stack[base] = a;
    stack[base + 1] = b;
    _initFrame(fiber, frame, 2, null);
  }
}
