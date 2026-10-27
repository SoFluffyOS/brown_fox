part of 'interpreter.dart';

/// Frames that operations other than a plain call push: `new`, and a setter
/// an assignment runs. Each helper leaves the new frame on top of the fiber
/// for the interpreter loop to continue in, and is kept out of the loop's own
/// code so that code stays small.
extension FrameEntries on Interpreter {
  /// Starts `new constructor(...)` with [argc] arguments on the stack below
  /// [sp], in a frame of its own.
  void _enterConstructor(
    Fiber fiber,
    JsClosure constructor,
    int argc,
    int sp,
  ) {
    fuel--;
    if (fuel < 0) _refuel();
    final functionIndex = sp - argc - 1;
    final callee = constructor.template;
    if (callee.isPending) _compileLazily(callee);
    fiber.sp = sp;
    JsObject? instance;
    if (!constructor.isDerived) {
      final prototype = getProp(constructor, 'prototype');
      instance = JsObject(switch (prototype) {
        final JsObject proto => proto,
        _ => objectProto,
      });
      _runFieldInitializers(constructor, instance);
    }
    final newBase = functionIndex + 1;
    fiber.ensure(newBase + callee.frameSize);
    final next = fiber.pushFrame(constructor, newBase, functionIndex)
      ..exit = FrameExit.construct
      ..newTarget = constructor
      ..thisValue = instance;
    _initFrame(fiber, next, argc, null);
  }

  /// Starts `super(...)` with [argc] arguments on the stack below [sp] as a
  /// frame of the parent constructor, when it is script code, instead of a
  /// call that nests the interpreter loop. Returns false when it cannot.
  bool _enterSuperConstructor(Fiber fiber, Frame frame, int argc, int sp) {
    final closure = frame.closure;
    final parent = closure.parentClass;
    final runsHere =
        parent is JsClosure &&
        parent.isConstructor &&
        fiber.depth <= Interpreter.maxFrameDepth;
    if (!runsHere) return false;
    fuel--;
    if (fuel < 0) _refuel();
    final callee = parent.template;
    if (callee.isPending) _compileLazily(callee);
    fiber.sp = sp;
    final newTarget = frame.newTarget ?? closure;
    JsObject? instance;
    if (!parent.isDerived) {
      final prototype = getProp(newTarget, 'prototype');
      instance = JsObject(switch (prototype) {
        final JsObject proto => proto,
        _ => objectProto,
      });
      _runFieldInitializers(parent, instance);
    }
    // The arguments become the parent's first locals, and its result takes
    // the place of the first of them.
    final newBase = sp - argc;
    fiber.ensure(newBase + callee.frameSize);
    final next = fiber.pushFrame(parent, newBase, newBase)
      ..exit = FrameExit.superConstruct
      ..newTarget = newTarget
      ..thisValue = instance;
    _initFrame(fiber, next, argc, null);
    return true;
  }

  /// Finishes the `new` or `super(...)` whose frame [finished] just returned
  /// [value]: the result is the object the constructor returned, else
  /// `this`. After `super(...)` it is also the caller's `this`, and the
  /// caller's fields are initialized on it.
  void _leaveConstructor(Fiber fiber, Frame finished, Object? value) {
    fiber.depth--;
    final slot = finished.returnSp;
    final instance = finished.thisValue;
    final JsObject made;
    switch ((value, instance)) {
      case (final JsObject result, _):
        made = result;
      case (_, final JsObject self):
        made = self;
      default:
        fiber.sp = slot;
        throwError('ReferenceError', _missingSuperCall);
    }
    fiber.stack[slot] = made;
    fiber.sp = slot + 1;
    if (finished.exit != FrameExit.superConstruct) return;
    final caller = fiber.top;
    caller.thisValue = made;
    _runFieldInitializers(caller.closure, made);
  }

  /// Starts the `toString` a template literal converts [object], the top
  /// of the stack at [sp], with, in a frame of its own, when it is script
  /// code found as plain data and nothing else would run first. Returns
  /// false when the conversion has to take the general way.
  bool _enterToString(Fiber fiber, JsObject object, int sp) {
    if (object.propShape.kind == ShapeKind.exotic) return false;
    if (fiber.depth > Interpreter.maxFrameDepth) return false;
    if (!identical(object.lookup('@@toPrimitive'), missing)) return false;
    final method = object.lookup('toString');
    if (method is! JsClosure || !method.template.runsInline) return false;
    fuel--;
    if (fuel < 0) _refuel();
    final callee = method.template;
    if (callee.isPending) _compileLazily(callee);
    // The object stays below the frame and the result takes its place.
    fiber.ensure(sp + callee.frameSize);
    final next = fiber.pushFrame(method, sp, sp - 1)
      ..exit = FrameExit.toText
      ..thisValue = _boundThis(callee, object);
    _initFrame(fiber, next, 0, null);
    return true;
  }

  /// Finishes the `toString` frame [finished] that returned [value]: a
  /// primitive becomes the string, an object sends the conversion on to
  /// `valueOf`, as for any object.
  void _leaveToString(Fiber fiber, Frame finished, Object? value) {
    fiber.depth--;
    final slot = finished.returnSp;
    fiber.sp = slot + 1;
    final Object? primitive;
    if (value is JsObject) {
      final object = fiber.stack[slot];
      final valueOf = getProp(object, 'valueOf');
      final converted = switch (valueOf) {
        final JsFunction function => callFunction(function, object, const []),
        _ => value,
      };
      if (converted is JsObject) {
        throwError('TypeError', 'Cannot convert object to primitive value');
      }
      primitive = converted;
    } else {
      primitive = value;
    }
    final text = toStringValue(primitive);
    fiber.stack[slot] = text;
  }

  /// Runs [getter] on [target], which is the top of the stack at [sp]: the
  /// getter's frame replaces it and the getter's result takes its place.
  void _enterGetter(Fiber fiber, JsClosure getter, Object? target, int sp) {
    fuel--;
    if (fuel < 0) _refuel();
    final callee = getter.template;
    if (callee.isPending) _compileLazily(callee);
    final functionIndex = sp - 1;
    final newBase = functionIndex + 2;
    fiber.ensure(newBase + callee.frameSize);
    final stack = fiber.stack;
    stack[functionIndex] = getter;
    stack[functionIndex + 1] = target;
    fiber.sp = sp + 1;
    final next = fiber.pushFrame(getter, newBase, functionIndex)
      ..thisValue = _boundThis(callee, target);
    _initFrame(fiber, next, 0, null);
  }

  /// Runs [setter] on [target] for an assignment of [value], with the
  /// operands already popped down to [sp]. The assigned value, not what the
  /// setter returns, is what the assignment yields when [keepValue].
  void _enterSetter(
    Fiber fiber,
    JsClosure setter,
    JsObject target,
    Object? value,
    bool keepValue,
    int sp,
  ) {
    fuel--;
    if (fuel < 0) {
      fiber.sp = sp;
      _refuel();
    }
    final callee = setter.template;
    if (callee.isPending) _compileLazily(callee);
    fiber.sp = sp;
    fiber.ensure(sp + 1 + callee.frameSize);
    fiber.stack[sp] = value;
    final next = fiber.pushFrame(setter, sp, sp)
      ..exit = switch (keepValue) {
        true => FrameExit.setterKeep,
        false => FrameExit.setterDrop,
      }
      ..pending = value
      ..thisValue = _boundThis(callee, target);
    _initFrame(fiber, next, 1, null);
  }

  /// Starts `target.call(...)` or `target.apply(...)`, whose operands sit at
  /// [functionIndex], as a plain call of the script function [target] in a
  /// frame of its own. Returns false when [target] cannot run that way.
  bool _enterForwarded(
    Fiber fiber,
    int kind,
    Object? target,
    int argc,
    int functionIndex,
    int slots,
  ) {
    if (target is! JsClosure || slots != 2) return false;
    final callee = target.template;
    if (!callee.runsInline || fiber.depth > Interpreter.maxFrameDepth) {
      return false;
    }
    final firstArg = functionIndex + 2;
    final thisArg = switch (argc) {
      0 => undefined,
      _ => fiber.stack[firstArg],
    };
    final spread = switch ((kind, argc)) {
      (LoopKind.apply, >= 2) => switch (fiber.stack[firstArg + 1]) {
        final JsObject list => _argumentList(list),
        _ => const <Object?>[],
      },
      (LoopKind.apply, _) => const <Object?>[],
      _ => null,
    };
    fuel--;
    if (fuel < 0) _refuel();
    if (callee.isPending) _compileLazily(callee);
    final newBase = functionIndex + 2;
    final count = switch (spread) {
      null => switch (argc) {
        0 => 0,
        _ => argc - 1,
      },
      final List<Object?> list => list.length,
    };
    fiber.ensure(newBase + count + callee.frameSize);
    final stack = fiber.stack;
    if (spread == null) {
      for (var index = 0; index < count; index++) {
        stack[newBase + index] = stack[firstArg + 1 + index];
      }
    } else {
      for (var index = 0; index < count; index++) {
        stack[newBase + index] = spread[index];
      }
    }
    stack[functionIndex] = target;
    stack[functionIndex + 1] = thisArg;
    fiber.sp = newBase + count;
    final next = fiber.pushFrame(target, newBase, functionIndex)
      ..thisValue = _boundThis(callee, thisArg);
    _initFrame(fiber, next, count, null);
    return true;
  }

  /// Starts a call of [function], a script function or one bound to one,
  /// with [args] in a frame of its own whose operands sat at
  /// [functionIndex], as a spread call or a call of a bound function does,
  /// instead of nesting a run on the Dart stack. Returns false when it
  /// cannot run that way.
  bool _enterWithList(
    Fiber fiber,
    JsFunction function,
    Object? thisValue,
    List<Object?> args,
    int functionIndex,
  ) {
    var target = function;
    var receiver = thisValue;
    var list = args;
    while (target is BoundFunction) {
      list = [...target.boundArgs, ...list];
      receiver = target.boundThis;
      target = target.target;
    }
    if (target is! JsClosure) return false;
    final callee = target.template;
    if (!callee.runsInline || fiber.depth > Interpreter.maxFrameDepth) {
      return false;
    }
    fuel--;
    if (fuel < 0) _refuel();
    if (callee.isPending) _compileLazily(callee);
    final newBase = functionIndex + 2;
    final count = list.length;
    fiber.ensure(newBase + count + callee.frameSize);
    final stack = fiber.stack;
    for (var index = 0; index < count; index++) {
      stack[newBase + index] = list[index];
    }
    stack[functionIndex] = target;
    stack[functionIndex + 1] = receiver;
    fiber.sp = newBase + count;
    final next = fiber.pushFrame(target, newBase, functionIndex)
      ..thisValue = _boundThis(callee, receiver);
    _initFrame(fiber, next, count, list);
    return true;
  }

  /// `native.call(thisArg, ...)` or `native.apply(thisArg, list)` with the
  /// arguments of the call or apply from [firstArg] on the stack: calls the
  /// built-in [target] straight, with one or two arguments without a list,
  /// as `Object.prototype.hasOwnProperty.call(o, k)` does.
  Object? _forwardToNative(
    NativeFunction target,
    int kind,
    List<Object?> stack,
    int firstArg,
    int argc,
  ) {
    final thisArg = switch (argc) {
      0 => undefined,
      _ => stack[firstArg],
    };
    if (kind == LoopKind.apply) {
      final list = switch (argc) {
        < 2 => null,
        _ => stack[firstArg + 1],
      };
      final args = switch (list) {
        final JsObject object => List<Object?>.of(_argumentList(object)),
        _ => <Object?>[],
      };
      return target.call(thisArg, args);
    }
    final count = switch (argc) {
      0 => 0,
      _ => argc - 1,
    };
    final one = target.call1;
    if (count == 1 && one != null) return one(thisArg, stack[firstArg + 1]);
    final two = target.call2;
    if (count == 2 && two != null) {
      return two(thisArg, stack[firstArg + 1], stack[firstArg + 2]);
    }
    return target.call(thisArg, switch (count) {
      0 => const <Object?>[],
      _ => stack.sublist(firstArg + 1, firstArg + 1 + count),
    });
  }

  /// The arguments an array-like [list] hands to `apply`. An array's own
  /// list is read in place: the caller copies it onto the stack before any
  /// script runs.
  List<Object?> _argumentList(JsObject list) {
    if (list is JsArray) return list.values;
    final length = getProp(list, 'length');
    if (length is! num) return const <Object?>[];
    return [for (var index = 0; index < length; index++) getElem(list, index)];
  }
}
