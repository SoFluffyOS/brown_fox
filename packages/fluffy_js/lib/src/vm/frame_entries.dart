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
    if (fuel < 0) throw const FuelExhausted();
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

  /// Finishes the `new` whose frame [finished] just returned [value]: the
  /// result is the object the constructor returned, else `this`.
  void _leaveConstructor(Fiber fiber, Frame finished, Object? value) {
    fiber.depth--;
    final slot = finished.returnSp;
    final instance = finished.thisValue;
    final Object? made;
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
  }

  /// Runs [getter] on [target], which is the top of the stack at [sp]: the
  /// getter's frame replaces it and the getter's result takes its place.
  void _enterGetter(Fiber fiber, JsClosure getter, Object? target, int sp) {
    fuel--;
    if (fuel < 0) throw const FuelExhausted();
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
      throw const FuelExhausted();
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
}
