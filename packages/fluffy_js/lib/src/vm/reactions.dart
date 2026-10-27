part of 'interpreter.dart';

/// One callback a DOM call left to run before it returns to script, such
/// as a custom element's `connectedCallback`.
typedef Reaction = ({
  JsFunction callback,
  Object? receiver,
  List<Object?> arguments,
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
  /// no script callback to hand over, such as an upgrade's constructor, are
  /// run on the way.
  Reaction? nextReaction();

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
      final next = queue.nextReaction();
      if (next == null) return false;
      final callback = next.callback;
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

  /// A reaction's frame returned: its floor goes and the next one starts.
  void _endReaction(Fiber fiber, Frame finished) {
    fiber.depth--;
    fiber.sp = finished.returnSp;
    fiber.handlers.removeLast();
    _startReactions(fiber);
  }

  /// A throw reached the floor [handler] of a reaction: the reaction's
  /// frames go, the throw is reported and the next reaction starts.
  void _reactionThrew(Fiber fiber, _Handler handler, Object? exception) {
    if (fiber.depth > handler.frameDepth) fiber.depth = handler.frameDepth;
    fiber.sp = handler.sp;
    reactionQueue?.reactionFailed(exception);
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
