part of 'interpreter.dart';

/// One callback a DOM call left to run before it returns to script, such
/// as a custom element's `connectedCallback`.
///
/// With [upgrades] set, [callback] is the constructor of a custom element
/// to run as `new` does for an upgrade; the queue hears [ReactionQueue.upgraded]
/// once it returned or threw.
typedef Reaction = ({
  JsFunction callback,
  Object? receiver,
  List<Object?> arguments,
  bool upgrades,
});

/// Where the DOM keeps the reactions of the calls that change the tree.
///
/// A reaction runs before the call that queued it returns to script. When
/// that call came from script, the interpreter runs them itself, as frames
/// of its own loop right after the call, instead of the DOM running them
/// from inside the call: no Dart frame then sits between them and the run,
/// so a time slice can stop a long callback.
abstract interface class ReactionQueue {
  /// The next reaction to run, or `null` when none is left. Reactions with
  /// no script callback to hand over are run on the way, and so is an
  /// upgrade's constructor unless [framesUpgrades]: then it comes back for
  /// the interpreter to run as a frame of its own.
  Reaction? nextReaction({bool framesUpgrades = false});

  /// The constructor an upgrade handed over returned or threw: the upgrade
  /// is finished and its callbacks follow.
  void upgraded();

  /// What a reaction's callback threw, to report as an uncaught error: the
  /// call that queued it goes on.
  void reactionFailed(Object? error);

  /// The interpreter dropped the reactions it was running, as when the
  /// script was stopped; what is left runs the next time they are drained.
  void reactionsDropped();
}

/// A handler that is no `try` block but the floor of a reaction's frame: a
/// throw that reaches it is reported and the next reaction runs.
const int _reactionFloor = -1;

/// The same for the frame of an upgrade's constructor, whose upgrade is
/// then finished as failed.
const int _upgradeFloor = -2;

extension Reactions on Interpreter {
  /// Asks to run the queued reactions as frames once the DOM call in
  /// progress returns to script; `false` when the call did not come from a
  /// place in the loop that looks, and the DOM must run them itself now.
  bool deferReactions() {
    if (_reactionsWaiting) return true;
    final fiber = _nativeFiber;
    final called =
        fiber != null &&
        _nativeSite >= 0 &&
        _runs == _nativeRuns &&
        fiber.depth == _nativeSite;
    if (!called) return false;
    _reactionsWaiting = true;
    return true;
  }

  /// Notes that the loop calls a built-in from the top frame of [fiber]
  /// and looks for deferred reactions when it returns.
  @pragma('vm:prefer-inline')
  void _markNative(Fiber fiber) {
    _nativeSite = fiber.depth;
    _nativeFiber = fiber;
    _nativeRuns = _runs;
  }

  /// Starts the reactions a call deferred, above the top frame of [fiber]
  /// at its stack height: `true` when it pushed the frame of one, which
  /// the loop goes on with.
  bool _startReactions(Fiber fiber) {
    _reactionsWaiting = false;
    final queue = reactionQueue;
    if (queue == null) return false;
    while (true) {
      final next = queue.nextReaction(framesUpgrades: true);
      if (next == null) return false;
      final callback = next.callback;
      if (next.upgrades) {
        final constructsHere =
            callback is JsClosure &&
            callback.isConstructor &&
            fiber.depth <= Interpreter.maxFrameDepth;
        if (constructsHere) {
          _pushUpgrade(fiber, callback);
          return true;
        }
        try {
          construct(callback, const []);
        } on JsThrow catch (thrown) {
          queue.reactionFailed(thrown.value);
        }
        queue.upgraded();
        continue;
      }
      final runsHere =
          callback is JsClosure &&
          callback.template.runsInline &&
          fiber.depth <= Interpreter.maxFrameDepth;
      if (runsHere) {
        _pushReaction(fiber, callback, next.receiver, next.arguments);
        return true;
      }
      try {
        callFunction(callback, next.receiver, next.arguments);
      } on JsThrow catch (thrown) {
        queue.reactionFailed(thrown.value);
      }
    }
  }

  void _pushReaction(
    Fiber fiber,
    JsClosure callback,
    Object? receiver,
    List<Object?> arguments,
  ) {
    final template = callback.template;
    if (template.isPending) _compileLazily(template);
    final base = fiber.sp;
    final count = arguments.length;
    fiber.ensure(base + count + template.frameSize + 16);
    final stack = fiber.stack;
    for (var index = 0; index < count; index++) {
      stack[base + index] = arguments[index];
    }
    fiber.handlers.add(
      _Handler(fiber.depth, _reactionFloor, base, isFinally: true),
    );
    final frame = fiber.pushFrame(callback, base, base)
      ..exit = FrameExit.reaction
      ..thisValue = _boundThis(template, receiver);
    _initFrame(fiber, frame, count, arguments);
  }

  /// Runs the constructor of the custom element an upgrade made as `new`
  /// does, in a frame above the top frame of [fiber]: a constructor that
  /// builds a large shadow tree, or `customElements.define` upgrading many
  /// elements, then runs where a time slice can stop it.
  void _pushUpgrade(Fiber fiber, JsClosure constructor) {
    final template = constructor.template;
    if (template.isPending) _compileLazily(template);
    JsObject? instance;
    if (!constructor.isDerived) {
      final prototype = getProp(constructor, 'prototype');
      instance = JsObject(switch (prototype) {
        final JsObject proto => proto,
        _ => objectProto,
      });
      _runFieldInitializers(constructor, instance);
    }
    final base = fiber.sp;
    fiber.ensure(base + template.frameSize + 16);
    fiber.handlers.add(
      _Handler(fiber.depth, _upgradeFloor, base, isFinally: true),
    );
    final frame = fiber.pushFrame(constructor, base, base)
      ..exit = FrameExit.upgrade
      ..newTarget = constructor
      ..thisValue = instance;
    _initFrame(fiber, frame, 0, null);
  }

  /// A reaction's frame returned: its floor goes and the next one starts.
  void _endReaction(Fiber fiber, Frame finished) {
    fiber.depth--;
    fiber.sp = finished.returnSp;
    fiber.handlers.removeLast();
    if (finished.exit == FrameExit.upgrade) reactionQueue?.upgraded();
    _startReactions(fiber);
  }

  /// A throw reached the floor [handler] of a reaction: the reaction's
  /// frames go, the throw is reported and the next reaction starts.
  void _reactionThrew(Fiber fiber, _Handler handler, Object? exception) {
    if (fiber.depth > handler.frameDepth) fiber.depth = handler.frameDepth;
    fiber.sp = handler.sp;
    reactionQueue?.reactionFailed(exception);
    if (handler.catchIp == _upgradeFloor) reactionQueue?.upgraded();
    _startReactions(fiber);
  }

  /// A nested run is about to start while reactions wait for the call in
  /// progress, which runs script before it returns: they run now, in the
  /// order they would have run inside the call.
  void _runWaitingReactions() {
    _reactionsWaiting = false;
    _nativeSite = -1;
    final queue = reactionQueue;
    if (queue == null) return;
    while (true) {
      final next = queue.nextReaction();
      if (next == null) return;
      try {
        callFunction(next.callback, next.receiver, next.arguments);
      } on JsThrow catch (thrown) {
        queue.reactionFailed(thrown.value);
      }
    }
  }
}
