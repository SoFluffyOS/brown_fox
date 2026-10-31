part of 'interpreter.dart';

/// Added before a shift to tell whether an integer lies in `[-2^53, 2^53)`.
const int _safeBias = 0x20000000000000;

const int _maxSafeInteger = 0x1FFFFFFFFFFFFF;

/// The low 32 bits of [value] as a signed integer, without a call.
@pragma('vm:prefer-inline')
int _toInt32(int value) => ((value & 0xFFFFFFFF) ^ 0x80000000) - 0x80000000;

/// Iterates the keys of `for...in`.
final class _KeyIterator {
  _KeyIterator(this.target, this.keys, this.removals);

  final Object? target;
  final List<String> keys;

  /// [JsObject.removals] when the keys were listed from an ordinary object's
  /// own properties: while it stays the same, every key is still there. -1
  /// when each key must be looked up again before it is visited.
  final int removals;
  var index = 0;
}

/// Whether no prototype of [object] lists a key `for...in` would visit.
bool _protosAddNoKeys(JsObject object) {
  for (var cursor = object.proto; cursor != null; cursor = cursor.proto) {
    if (cursor.hidesFromEnumeration || cursor.hasNoRawProperties) continue;
    return false;
  }
  return true;
}

/// Iterates the values of `for...of` and spreads.
final class _ValueIterator {
  _ValueIterator.array(JsArray array)
    : array = array,
      text = null,
      protocol = null;

  _ValueIterator.text(String this.text) : array = null, protocol = null;

  _ValueIterator.protocol(JsObject this.protocol) : array = null, text = null;

  _ValueIterator.cursor(LiveCursor this.cursor, this.project)
    : array = null,
      text = null,
      protocol = null;

  /// A live view of a `Map` or `Set`, and how a key becomes a value.
  LiveCursor? cursor;
  Object? Function(Object?)? project;

  final JsArray? array;
  final String? text;
  final JsObject? protocol;
  var index = 0;
}

final Object _iterationDone = iterationDone;

/// What a fresh upvalue list holds until its cells are filled in.
final Cell _unusedCell = Cell(undefined);

int _ropeLength(Object? held) => switch (held) {
  final JsRope rope => rope.length,
  _ => -1,
};

/// The cell of the captured local in [slot], created empty when its
/// declaration has not run yet so the declaration fills it later.
Cell _evalCell(List<Object?> stack, int slot) {
  final held = stack[slot];
  if (held is Cell) return held;
  final cell = Cell(undefined)..pending = true;
  stack[slot] = cell;
  return cell;
}

extension Exec on Interpreter {
  /// Whether the next instruction lies in the code and the operand stack
  /// stays in the room its frame was given.
  bool _withinFrame(
    FunctionTemplate template,
    int ip,
    int base,
    int sp,
    List<Object?> stack,
  ) {
    final limit = base + template.frameSize;
    if (ip < 0 || ip >= template.code.length) {
      throw StateError('${template.name}: ip $ip outside its code');
    }
    if (sp < base || sp > limit || limit > stack.length) {
      throw StateError(
        '${template.name}: operand stack at ${sp - base} of '
        '${template.frameSize} (stack ${stack.length})',
      );
    }
    return true;
  }

  /// The slow path of reading a global: finds it through the prototype chain
  /// or fails, runs a getter, and remembers the slot for the next read. A
  /// rope stays one when [keepRope], for `+=` to append to.
  Object? _readGlobal(
    FunctionTemplate template,
    int nameIndex, {
    bool keepRope = false,
  }) {
    final cached = template.globalSlots[nameIndex];
    if (cached != null && cached.live) {
      final held = cached.value;
      if (held is! Accessor && (keepRope || held is! JsRope)) return held;
    }
    final name = template.constants[nameIndex] as String;
    final slot = globalObject.slotOf(name);
    if (slot != null) {
      template.globalSlots[nameIndex] = slot;
      final held = slot.value;
      if (keepRope && held is JsRope) return held;
    }
    final value = globalObject.lookup(name);
    if (identical(value, missing)) {
      throwError('ReferenceError', '$name is not defined');
    }
    if (value is Accessor) {
      final getter = value.getter;
      return switch (getter) {
        null => undefined,
        _ => callFunction(getter, globalObject, const []),
      };
    }
    return value;
  }

  /// The rare operations behind [Op.misc]: reads its kind and operands at
  /// the frame's `ip` and leaves `ip` and the stack height in the frame and
  /// fiber. Kept out of the interpreter loop so the loop's own code stays
  /// small.
  void _misc(Fiber fiber, Frame frame, FunctionTemplate template) {
    final code = template.code;
    final constants = template.constants;
    final base = frame.base;
    var stack = fiber.stack;
    var ip = frame.ip;
    var sp = fiber.sp;
    final miscKind = code[ip++];
    switch (miscKind) {
      case MiscOp.declareGlobal:
        final name = constants[code[ip++]] as String;
        if (!globalObject.hasOwn(name)) globalObject.put(name, undefined);
      case MiscOp.typeofGlobal:
        final name = constants[code[ip++]] as String;
        final value = globalObject.lookup(name);
        if (identical(value, missing)) {
          stack[sp++] = 'undefined';
        } else if (value is Accessor) {
          // An accessor on the global object (`innerWidth`) is its value.
          frame.ip = ip;
          fiber.sp = sp;
          stack[sp++] = typeOf(getProp(globalObject, name));
          stack = fiber.stack;
        } else {
          stack[sp++] = typeOf(value);
        }
      case MiscOp.deleteProp:
        final key = constants[code[ip++]] as String;
        frame.ip = ip;
        fiber.sp = sp;
        stack[sp - 1] = switch (template.strict) {
          true => deletePropStrict(stack[sp - 1], key),
          false => deleteProp(stack[sp - 1], key),
        };
      case MiscOp.deleteElem:
        final key = stack[--sp];
        frame.ip = ip;
        fiber.sp = sp;
        final name = toPropertyKey(key);
        stack[sp - 1] = switch (template.strict) {
          true => deletePropStrict(stack[sp - 1], name),
          false => deleteProp(stack[sp - 1], name),
        };
      case MiscOp.newSpread:
        frame.ip = ip;
        final list = (stack[--sp] as JsArray).list;
        final function = stack[--sp];
        fiber.sp = sp;
        final result = construct(function, List<Object?>.of(list));
        stack = fiber.stack;
        stack[sp++] = result;
      case MiscOp.superCall:
        final argc = code[ip++];
        frame.ip = ip;
        if (_enterSuperConstructor(fiber, frame, argc, sp)) return;
        final args = stack.sublist(sp - argc, sp);
        sp -= argc;
        fiber.sp = sp;
        final instance = _superConstruct(frame, args);
        stack = fiber.stack;
        stack[sp++] = instance;
      case MiscOp.superCallSpread:
        frame.ip = ip;
        final list = (stack[--sp] as JsArray).list;
        fiber.sp = sp;
        final instance = _superConstruct(frame, List<Object?>.of(list));
        stack = fiber.stack;
        stack[sp++] = instance;
      case MiscOp.superGet:
        final key = constants[code[ip++]] as String;
        frame.ip = ip;
        fiber.sp = sp;
        stack[sp++] = _superLookup(frame, key);
        stack = fiber.stack;
      case MiscOp.superGetMethod:
        final key = constants[code[ip++]] as String;
        frame.ip = ip;
        fiber.sp = sp;
        final function = _superLookup(frame, key);
        stack = fiber.stack;
        stack[sp++] = function;
        stack[sp++] = frame.thisValue;
      case MiscOp.setProto:
        final prototype = stack[--sp];
        final owner = stack[sp - 1] as JsObject;
        if (prototype is JsObject) {
          owner.proto = prototype;
        } else if (prototype == null) {
          owner.proto = null;
        }
      case MiscOp.initAccessor:
        final key = constants[code[ip++]] as String;
        final kind = code[ip++];
        final function = stack[--sp];
        _defineAccessor(stack[sp - 1] as JsObject, key, function, kind);
      case MiscOp.initAccessorElem:
        final kind = code[ip++];
        final function = stack[--sp];
        final key = stack[--sp];
        frame.ip = ip;
        fiber.sp = sp;
        _defineAccessor(
          stack[sp - 1] as JsObject,
          toPropertyKey(key),
          function,
          kind,
        );
      case MiscOp.loadHole:
        stack[sp++] = hole;
      case MiscOp.markHoles:
        (stack[sp - 1] as JsArray).hasHoles = true;
      case MiscOp.objectSpread:
        frame.ip = ip;
        fiber.sp = sp;
        final source = stack[--sp];
        _copyProperties(stack[sp - 1] as JsObject, source);
        stack = fiber.stack;
      case MiscOp.classCreate:
        final functionIndex = code[ip++];
        final hasSuper = code[ip++] == 1;
        frame.ip = ip;
        fiber.sp = sp;
        JsFunction? parent;
        if (hasSuper) {
          final value = stack[--sp];
          if (value != null && value is! JsFunction) {
            throwError(
              'TypeError',
              'Class extends value ${describe(value)} is not a constructor or null',
            );
          }
          parent = value as JsFunction?;
        }
        final constructor = _makeClosure(
          template.functions[functionIndex],
          frame,
          stack,
          base,
        );
        stack[sp++] = _makeClass(constructor, parent, hasSuper);
      case MiscOp.defineMethod:
        final key = constants[code[ip++]] as String;
        final flags = code[ip++];
        final function = stack[--sp];
        frame.ip = ip;
        fiber.sp = sp;
        _defineMethod(stack[sp - 1] as JsObject, key, function, flags);
        stack = fiber.stack;
      case MiscOp.defineMethodElem:
        final flags = code[ip++];
        final function = stack[--sp];
        final key = stack[--sp];
        frame.ip = ip;
        fiber.sp = sp;
        _defineMethod(
          stack[sp - 1] as JsObject,
          toPropertyKey(key),
          function,
          flags,
        );
      case MiscOp.iterToArray:
        final limit = code[ip++];
        frame.ip = ip;
        fiber.sp = sp;
        final source = stack[sp - 1];
        if (source is! JsArray) {
          final items = <Object?>[];
          _iterateInto(source, items, limit: limit);
          stack[sp - 1] = JsArray.wide(arrayProto, items);
        }
        stack = fiber.stack;
      case MiscOp.arraySliceFrom:
        final start = code[ip++];
        final source = stack[sp - 1] as JsArray;
        final list = source.list;
        stack[sp - 1] = JsArray.wide(
          arrayProto,
          switch (start >= list.length) {
            true => <Object?>[],
            false => list.sublist(start),
          },
        );
      case MiscOp.objectRest:
        final excluded = (stack[--sp] as JsArray).list;
        final source = stack[sp - 1];
        final result = JsObject(objectProto);
        if (source is JsObject) {
          for (final key in source.ownKeys()) {
            if (excluded.contains(key)) continue;
            result.put(key, getProp(source, key));
          }
          for (final key in _enumerableSymbolKeys(source)) {
            if (excluded.contains(key)) continue;
            result.put(key, getProp(source, key));
          }
        }
        stack[sp - 1] = result;
      case MiscOp.regex:
        final parts = constants[code[ip++]] as List<Object?>;
        frame.ip = ip;
        fiber.sp = sp;
        stack[sp++] = makeRegExp(parts[0] as String, parts[1] as String);
      case MiscOp.throwConstAssign:
        frame.ip = ip;
        fiber.sp = sp;
        throwError('TypeError', 'Assignment to constant variable.');
      case MiscOp.templateObject:
        final siteIndex = code[ip++];
        final known = template.templateObjects[siteIndex];
        if (known != null) {
          stack[sp++] = known;
          break;
        }
        final parts = constants[siteIndex] as List<Object?>;
        final strings = (parts[0] as List<String>);
        final raws = (parts[1] as List<String>);
        final array = JsArray(arrayProto, List<Object?>.of(strings));
        final rawArray = JsArray(arrayProto, List<Object?>.of(raws))
          ..frozen = true
          ..extensible = false;
        array.put('raw', rawArray);
        array.nonEnumerable = {'raw'};
        array.frozen = true;
        array.extensible = false;
        template.templateObjects[siteIndex] = array;
        stack[sp++] = array;
      case MiscOp.newTarget:
        stack[sp++] = frame.newTarget ?? undefined;
      case MiscOp.argumentsObject:
        final slot = base + code[ip++];
        final held = stack[slot];
        stack[sp++] = switch (held) {
          final JsArray made when made.isArguments => made,
          _ => stack[slot] = _makeArguments(frame),
        };
      case MiscOp.argumentsLength:
        final held = stack[base + code[ip++]];
        if (held is JsArray && held.isArguments) {
          frame.ip = ip;
          fiber.sp = sp;
          final length = getProp(held, 'length');
          stack = fiber.stack;
          stack[sp++] = length;
        } else {
          stack[sp++] = frame.arguments?.length ?? 0;
        }
      case MiscOp.argumentsAt:
        final slot = base + code[ip++];
        final key = stack[sp - 1];
        final held = stack[slot];
        final list = frame.arguments;
        final inRange =
            !(held is JsArray && held.isArguments) &&
            key is int &&
            list != null &&
            key >= 0 &&
            key < list.length;
        if (inRange) {
          stack[sp - 1] = list[key];
        } else {
          // Anything else reads the object, as a key past the end may
          // find a property of a prototype.
          final made = switch (held) {
            final JsArray existing when existing.isArguments => existing,
            _ => stack[slot] = _makeArguments(frame),
          };
          frame.ip = ip;
          fiber.sp = sp;
          final value = getElem(made, key);
          stack = fiber.stack;
          stack[sp - 1] = value;
        }
      default:
        throw StateError('unknown misc operation $miscKind');
    }
    frame.ip = ip;
    fiber.sp = sp;
  }

  // The loop indexes the code, the constants and the operand stack without
  // bounds checks. Code and constants come from the compiler, and every
  // frame entry makes room for its function's locals and deepest operand
  // stack first; the asserts below hold the loop to that in tests.
  @pragma('vm:unsafe:no-bounds-checks')
  Object? _exec(Fiber fiber, int stopDepth) {
    var frame = fiber.top;
    var template = frame.closure.template;
    var code = template.code;
    var constants = template.constants;
    var ip = frame.ip;
    var base = frame.base;
    var stack = fiber.stack;
    var sp = fiber.sp;

    while (true) {
      assert(
        !Interpreter.checkFrames || _withinFrame(template, ip, base, sp, stack),
      );
      final op = code[ip++];
      // Ahead-of-time code jumps through a table, but the JIT compares the
      // cases in turn, so they come in the order of how often React
      // hydration, mdn's modules and flask's scripts run them (measured with
      // tool/page_bench.dart and an instruction counter): the most common
      // instructions cost a few comparisons instead of a hundred. Globals
      // come early too, for loops in top-level scripts.
      switch (op) {
        case Op.loadLocal:
          stack[sp++] = stack[base + code[ip++]];
        case Op.getPropFrom:
          final mode = code[ip++];
          final site = code[ip + 1];
          final receiver = switch (mode & ReceiverMode.where) {
            0 => stack[base + (mode >> ReceiverMode.shift)],
            ReceiverMode.thisValue => frame.thisValue,
            ReceiverMode.cell =>
              (stack[base + (mode >> ReceiverMode.shift)] as Cell).value,
            _ => frame.closure.upvalues[mode >> ReceiverMode.shift].value,
          };
          Object? value = missing;
          if (site & 1 != 0) {
            // A `length` read: arrays and strings answer it directly.
            if (receiver is JsArray) value = receiver.list.length;
            if (receiver is String) value = receiver.length;
          }
          // A cached property may hold null, so the cache is tested apart.
          final cache = template.caches[site >> 1];
          if (identical(value, missing) && cache != null) {
            if (receiver is JsObject) {
              value = cache.read(receiver);
            } else if (receiver is String) {
              value = cache.read(stringProto);
            }
          }
          if (identical(value, missing) || value is Accessor) {
            // The plain read that follows runs with the receiver on top.
            stack[sp++] = receiver;
            ip += 2;
            continue;
          }
          ip += 5;
          if (mode & ReceiverMode.method != 0) {
            stack[sp++] = value;
            stack[sp++] = receiver;
          } else if (code[ip] == Op.storeLocal) {
            // `var x = o.p`: store the value as the next instruction would.
            stack[base + code[ip + 1]] = value;
            ip += 2;
          } else {
            stack[sp++] = value;
          }
        case Op.binaryInt:
          final kind = code[ip++];
          final b = code[ip++];
          final a = stack[sp - 1];
          if (a is int && (a + 0x80000000) >>> 32 == 0) {
            // Both fit 32 bits, so sums and differences stay exact.
            final int? done = switch (kind) {
              Op.add => a + b,
              Op.sub => a - b,
              Op.bitAnd => a & b,
              Op.bitOr => a | b,
              Op.bitXor => a ^ b,
              Op.shl => _toInt32(a << (b & 31)),
              Op.shr => a >> (b & 31),
              Op.ushr => (a & 0xFFFFFFFF) >> (b & 31),
              Op.mod when a >= 0 && b > 0 => a % b,
              _ => null,
            };
            if (done != null) {
              stack[sp - 1] = done;
              continue;
            }
          }
          frame.ip = ip;
          fiber.sp = sp;
          stack[sp - 1] = _binaryWithInt(kind, a, b);
          stack = fiber.stack;
        case Op.storeLocal:
          stack[base + code[ip++]] = stack[--sp];
        case Op.call:
          final shape = code[ip++];
          final nameIndex = code[ip++];
          final argc = shape >> 1;
          final slots = 1 + (shape & 1);
          final functionIndex = sp - argc - slots;
          final function = stack[functionIndex];
          frame.ip = ip;
          if (function is JsClosure && function.template.runsInline) {
            profiler?.tick('call ${function.template.name}');
            fuel--;
            if (fuel < 0) {
              // A slice that ends here starts the call again on resume.
              frame.ip = ip - 3;
              fiber.sp = sp;
              if (_fuelOut(fiber)) throw const ScriptSuspended();
              frame.ip = ip;
            }
            if (fiber.depth > Interpreter.maxFrameDepth) {
              fiber.sp = sp;
              throwError('RangeError', 'Maximum call stack size exceeded');
            }
            final callee = function.template;
            if (callee.isPending) {
              // A compile late in a slice starts the next one instead.
              if (_stopsBeforeCompile(fiber)) {
                frame.ip = ip - 3;
                fiber.sp = sp;
                throw const ScriptSuspended();
              }
              _compileLazily(callee);
            }
            final newBase = functionIndex + slots;
            fiber.sp = sp;
            fiber.ensure(newBase + callee.frameSize);
            stack = fiber.stack;
            final next = fiber.pushFrame(function, newBase, functionIndex);
            final receiver = switch (slots) {
              2 => stack[functionIndex + 1],
              _ => undefined,
            };
            next.thisValue = switch (callee.sloppyThis) {
              true => _boundThis(callee, receiver),
              false => receiver,
            };
            if (callee.plainEntry) {
              final params = callee.paramCount;
              var slot =
                  newBase +
                  switch (argc < params) {
                    true => argc,
                    false => params,
                  };
              final end = newBase + callee.localCount;
              while (slot < end) {
                stack[slot++] = undefined;
              }
              sp = end;
            } else {
              _initFrame(fiber, next, argc, null);
              sp = fiber.sp;
            }
            frame = next;
            template = callee;
            code = callee.code;
            constants = callee.constants;
            ip = 0;
            base = newBase;
            continue;
          }
          fiber.sp = sp;
          if (function is NativeFunction && profiler == null) {
            // A built-in is counted too: a forEach whose callback only
            // calls into the DOM spent no fuel a slice could stop it at,
            // 40 ms on github.com.
            fuel--;
            if (fuel < 0) {
              frame.ip = ip - 3;
              if (_fuelOut(fiber)) throw const ScriptSuspended();
              frame.ip = ip;
            }
            final thisValue = switch (slots) {
              2 => stack[functionIndex + 1],
              _ => undefined,
            };
            final loopKind = function.loopKind;
            if (loopKind >= LoopKind.call &&
                _enterForwarded(
                  fiber,
                  loopKind,
                  thisValue,
                  argc,
                  functionIndex,
                  slots,
                )) {
              stack = fiber.stack;
              frame = fiber.top;
              template = frame.closure.template;
              code = template.code;
              constants = template.constants;
              ip = 0;
              base = frame.base;
              sp = fiber.sp;
              continue;
            }
            if (loopKind >= LoopKind.call &&
                slots == 2 &&
                thisValue is NativeFunction) {
              final result = _forwardToNative(
                thisValue,
                loopKind,
                stack,
                functionIndex + 2,
                argc,
              );
              sp = functionIndex;
              fiber.sp = sp;
              stack = fiber.stack;
              stack[sp++] = result;
              continue;
            }
            if (loopKind != LoopKind.none &&
                loopKind < LoopKind.call &&
                argc >= 1) {
              final started = _beginArrayLoop(
                loopKind,
                thisValue,
                argc,
                stack,
                functionIndex + slots,
                functionIndex,
                sp,
              );
              if (started != null) {
                _stepCallbackLoop(fiber, started, undefined, null);
                stack = fiber.stack;
                frame = fiber.top;
                template = frame.closure.template;
                code = template.code;
                constants = template.constants;
                ip = frame.ip;
                base = frame.base;
                sp = fiber.sp;
                continue;
              }
            }
            final one = function.call1;
            if (argc == 1 && one != null) {
              _markNative(fiber);
              final result = one(thisValue, stack[sp - 1]);
              _nativeSite = -1;
              sp = functionIndex;
              fiber.sp = sp;
              stack = fiber.stack;
              stack[sp++] = result;
              if (_reactionsWaiting) {
                fiber.sp = sp;
                if (_startReactions(fiber)) {
                  stack = fiber.stack;
                  frame = fiber.top;
                  template = frame.closure.template;
                  code = template.code;
                  constants = template.constants;
                  ip = frame.ip;
                  base = frame.base;
                  sp = fiber.sp;
                }
              }
              continue;
            }
            final two = function.call2;
            if (argc == 2 && two != null) {
              _markNative(fiber);
              final result = two(thisValue, stack[sp - 2], stack[sp - 1]);
              _nativeSite = -1;
              sp = functionIndex;
              fiber.sp = sp;
              stack = fiber.stack;
              stack[sp++] = result;
              if (_reactionsWaiting) {
                fiber.sp = sp;
                if (_startReactions(fiber)) {
                  stack = fiber.stack;
                  frame = fiber.top;
                  template = frame.closure.template;
                  code = template.code;
                  constants = template.constants;
                  ip = frame.ip;
                  base = frame.base;
                  sp = fiber.sp;
                }
              }
              continue;
            }
          }
          final args = switch (argc) {
            0 => const <Object?>[],
            _ => stack.sublist(sp - argc, sp),
          };
          final thisValue = switch (slots) {
            2 => stack[functionIndex + 1],
            _ => undefined,
          };
          sp = functionIndex;
          fiber.sp = sp;
          if (function is! JsFunction) {
            final name = constants[nameIndex] as String;
            throwError('TypeError', '$name is not a function');
          }
          if (function is JsClosure && _switchesToAsync(function, fiber)) {
            _startAsyncCall(function, thisValue, args);
            return _switching;
          }
          if (function is BoundFunction &&
              _enterWithList(fiber, function, thisValue, args, functionIndex)) {
            stack = fiber.stack;
            frame = fiber.top;
            template = frame.closure.template;
            code = template.code;
            constants = template.constants;
            ip = 0;
            base = frame.base;
            sp = fiber.sp;
            continue;
          }
          final Object? result;
          _markNative(fiber);
          if (function is NativeFunction && profiler == null) {
            result = function.call(thisValue, args);
          } else {
            result = callFunction(function, thisValue, args);
          }
          _nativeSite = -1;
          stack = fiber.stack;
          stack[sp++] = result;
          if (_reactionsWaiting) {
            fiber.sp = sp;
            if (_startReactions(fiber)) {
              stack = fiber.stack;
              frame = fiber.top;
              template = frame.closure.template;
              code = template.code;
              constants = template.constants;
              ip = frame.ip;
              base = frame.base;
              sp = fiber.sp;
            }
          }
        case Op.returnOp:
          final mode = code[ip++];
          final Object? value;
          switch (mode) {
            case ReturnMode.top:
              value = stack[--sp];
            case ReturnMode.undefined:
              value = undefined;
            default:
              value = stack[base + mode];
          }
          final finished = frame;
          if (finished.exit != FrameExit.resume) {
            if (finished.exit == FrameExit.entry) {
              fiber.depth--;
              fiber.sp = finished.returnSp;
              return value;
            }
            if (finished.exit == FrameExit.construct ||
                finished.exit == FrameExit.superConstruct) {
              _leaveConstructor(fiber, finished, value);
              stack = fiber.stack;
              frame = fiber.top;
              template = frame.closure.template;
              code = template.code;
              constants = template.constants;
              ip = frame.ip;
              base = frame.base;
              sp = fiber.sp;
              continue;
            }
            if (finished.exit == FrameExit.toText) {
              _leaveToString(fiber, finished, value);
              stack = fiber.stack;
              frame = fiber.top;
              template = frame.closure.template;
              code = template.code;
              constants = template.constants;
              ip = frame.ip;
              base = frame.base;
              sp = fiber.sp;
              continue;
            }
            if (finished.exit == FrameExit.reaction ||
                finished.exit == FrameExit.upgrade) {
              _endReaction(fiber, finished);
              stack = fiber.stack;
              frame = fiber.top;
              template = frame.closure.template;
              code = template.code;
              constants = template.constants;
              ip = frame.ip;
              base = frame.base;
              sp = fiber.sp;
              continue;
            }
            if (finished.exit >= FrameExit.setterKeep) {
              fiber.depth--;
              sp = finished.returnSp;
              if (finished.exit == FrameExit.setterKeep) {
                stack[sp++] = finished.pending;
              }
              frame = fiber.top;
              template = frame.closure.template;
              code = template.code;
              constants = template.constants;
              ip = frame.ip;
              base = frame.base;
              continue;
            }
            if (finished.loop case final loop?) {
              _stepCallbackLoop(fiber, loop, value, finished);
              stack = fiber.stack;
              frame = fiber.top;
              template = frame.closure.template;
              code = template.code;
              constants = template.constants;
              ip = frame.ip;
              base = frame.base;
              sp = fiber.sp;
              continue;
            }
          }
          fiber.depth--;
          sp = finished.returnSp;
          frame = fiber.top;
          template = frame.closure.template;
          code = template.code;
          constants = template.constants;
          ip = frame.ip;
          base = frame.base;
          // A call whose value is dropped or stored in a local returns
          // without pushing it, doing what the next instruction would.
          final next = code[ip];
          if (next == Op.pop) {
            ip++;
          } else if (next == Op.storeLocal) {
            stack[base + code[ip + 1]] = value;
            ip += 2;
          } else {
            stack[sp++] = value;
          }
        case Op.loadUpval:
          stack[sp++] = frame.closure.upvalues[code[ip++]].value;
        case Op.loadLocal2:
          stack[sp] = stack[base + code[ip++]];
          stack[sp + 1] = stack[base + code[ip++]];
          sp += 2;
        case Op.jumpCmp:
          final kind = code[ip++];
          final target = code[ip++];
          final b = stack[--sp];
          final a = stack[--sp];
          final bool outcome;
          if (a is int && b is int) {
            outcome = switch (kind & 7) {
              CompareKind.lt => a < b,
              CompareKind.le => a <= b,
              CompareKind.gt => a > b,
              CompareKind.ge => a >= b,
              CompareKind.seq || CompareKind.eq => a == b,
              _ => a != b,
            };
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            outcome = _compare(kind & 7, a, b);
            stack = fiber.stack;
          }
          if (outcome == (kind & CompareKind.jumpIfTrue != 0)) {
            if (target < ip) {
              fuel--;
              if (fuel < 0) {
                frame.ip = target;
                fiber.sp = sp;
                if (_fuelOut(fiber)) throw const ScriptSuspended();
              }
            }
            ip = target;
          }
        case Op.jumpCmpLocal:
          final kind = code[ip++];
          final a = stack[base + code[ip++]];
          final operand = code[ip++];
          final target = code[ip++];
          final b = switch (kind &
              (CompareKind.immediate | CompareKind.constant)) {
            0 => stack[base + operand],
            CompareKind.immediate => operand,
            _ => constants[operand],
          };
          final bool outcome;
          if (a is int && b is int) {
            outcome = switch (kind & 7) {
              CompareKind.lt => a < b,
              CompareKind.le => a <= b,
              CompareKind.gt => a > b,
              CompareKind.ge => a >= b,
              CompareKind.seq || CompareKind.eq => a == b,
              _ => a != b,
            };
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            // A local that `+=` builds a string in may hold a rope.
            final left = switch (kind & CompareKind.typeofLeft) {
              0 => flat(a),
              _ => typeOf(flat(a)),
            };
            outcome = _compare(kind & 7, left, flat(b));
            stack = fiber.stack;
          }
          if (outcome == (kind & CompareKind.jumpIfTrue != 0)) {
            if (target < ip) {
              fuel--;
              if (fuel < 0) {
                frame.ip = target;
                fiber.sp = sp;
                if (_fuelOut(fiber)) throw const ScriptSuspended();
              }
            }
            ip = target;
          }
        case Op.incLocal:
          final slot = base + code[ip++];
          final delta = code[ip++];
          final a = stack[slot];
          if (a is int && a < _maxSafeInteger && a > -_maxSafeInteger) {
            stack[slot] = a + delta;
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            stack[slot] = stepNumeric(a, delta);
            stack = fiber.stack;
          }
        case Op.loadInt:
          stack[sp++] = code[ip++];
        case Op.jumpIfFalse:
          final target = code[ip++];
          if (!toBoolean(stack[--sp])) ip = target;
        case Op.loadGlobal:
          final nameIndex = code[ip++];
          final cached = template.globalSlots[nameIndex];
          if (cached != null && cached.live) {
            final value = cached.value;
            if (value is! Accessor && value is! JsRope) {
              stack[sp++] = value;
              continue;
            }
          }
          frame.ip = ip;
          fiber.sp = sp;
          final value = _readGlobal(template, nameIndex);
          stack = fiber.stack;
          stack[sp++] = value;
        case Op.storeGlobal:
          final nameIndex = code[ip++];
          final cached = template.globalSlots[nameIndex];
          if (cached != null && cached.live && !globalObject.frozen) {
            if (cached.value is! Accessor) {
              cached.value = stack[--sp];
              continue;
            }
          }
          final name = constants[nameIndex] as String;
          frame.ip = ip;
          fiber.sp = sp - 1;
          setProp(globalObject, name, flat(stack[--sp]));
          stack = fiber.stack;
          final created = globalObject.slotOf(name);
          if (created != null) template.globalSlots[nameIndex] = created;
        case Op.setProp:
          final keyIndex = code[ip++];
          final site = code[ip++];
          final value = stack[--sp];
          final target = stack[--sp];
          final keepValue = site & 1 == 0;
          if (target is JsObject) {
            final cache = template.caches[site >> 1];
            if (cache != null) {
              if (cache.write(target, value)) {
                if (keepValue) stack[sp++] = value;
                continue;
              }
              final setter = cache.accessorFor(target)?.setter;
              if (setter is JsClosure &&
                  setter.template.runsInline &&
                  fiber.depth <= Interpreter.maxFrameDepth) {
                frame.ip = ip;
                _enterSetter(fiber, setter, target, value, keepValue, sp);
                stack = fiber.stack;
                frame = fiber.top;
                template = frame.closure.template;
                code = template.code;
                constants = template.constants;
                ip = 0;
                base = frame.base;
                sp = fiber.sp;
                continue;
              }
            }
          }
          frame.ip = ip;
          fiber.sp = sp;
          _markNative(fiber);
          writeSite(
            target,
            constants[keyIndex] as String,
            value,
            template,
            site >> 1,
            strict: template.strict,
          );
          _nativeSite = -1;
          stack = fiber.stack;
          if (keepValue) stack[sp++] = value;
          if (_reactionsWaiting) {
            fiber.sp = sp;
            if (_startReactions(fiber)) {
              stack = fiber.stack;
              frame = fiber.top;
              template = frame.closure.template;
              code = template.code;
              constants = template.constants;
              ip = frame.ip;
              base = frame.base;
              sp = fiber.sp;
            }
          }
        case Op.getProp:
          final keyIndex = code[ip++];
          final site = code[ip++];
          final target = stack[sp - 1];
          if (site & 1 != 0) {
            // A `length` read: arrays and strings answer it directly.
            if (target is JsArray) {
              stack[sp - 1] = target.list.length;
              continue;
            }
            if (target is String) {
              stack[sp - 1] = target.length;
              continue;
            }
          }
          Object? found = missing;
          final cache = template.caches[site >> 1];
          if (cache != null) {
            if (target is JsObject) {
              found = cache.read(target);
            } else if (target is String) {
              found = cache.read(stringProto);
            }
          }
          frame.ip = ip;
          fiber.sp = sp;
          if (identical(found, missing)) {
            // A getter the cache missed still runs in a frame of its own.
            found = readSiteRaw(
              target,
              constants[keyIndex] as String,
              template,
              site >> 1,
            );
            stack = fiber.stack;
          }
          if (found is Accessor) {
            final getter = found.getter;
            if (getter is JsClosure &&
                getter.template.runsInline &&
                fiber.depth <= Interpreter.maxFrameDepth) {
              _enterGetter(fiber, getter, target, sp);
              stack = fiber.stack;
              frame = fiber.top;
              template = frame.closure.template;
              code = template.code;
              constants = template.constants;
              ip = 0;
              base = frame.base;
              sp = fiber.sp;
              continue;
            }
            found = readAccessor(found, target);
            stack = fiber.stack;
          }
          stack[sp - 1] = found;
        case Op.bitOr:
          final b = stack[--sp];
          final a = stack[sp - 1];
          if (a is int &&
              b is int &&
              ((a + 0x80000000) | (b + 0x80000000)) >>> 32 == 0) {
            stack[sp - 1] = a | b;
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            stack[sp - 1] = binaryNumeric(NumericOp.bitOr, a, b);
            stack = fiber.stack;
          }
        case Op.dup:
          stack[sp] = stack[sp - 1];
          sp++;
        case Op.loadConst:
          stack[sp++] = constants[code[ip++]];
        case Op.getElem:
          final key = stack[--sp];
          final target = stack[sp - 1];
          if (key is int && target is JsArray) {
            final list = target.list;
            if (key >= 0 && key < list.length) {
              final item = list[key];
              if (!identical(item, hole)) {
                stack[sp - 1] = item;
                continue;
              }
            }
          }
          frame.ip = ip;
          fiber.sp = sp + 1;
          stack[sp - 1] = getElem(target, key);
          stack = fiber.stack;
        case Op.loadNull:
          stack[sp++] = null;
        case Op.pop:
          sp--;
        case Op.jump:
          ip = code[ip];
        case Op.setElem:
          final keepValue = code[ip++] == 0;
          final value = stack[--sp];
          final key = stack[--sp];
          final target = stack[--sp];
          if (key is int && target is JsArray && !target.frozen) {
            final list = target.list;
            if (key >= 0 && key < list.length) {
              list[key] = value;
              if (keepValue) stack[sp++] = value;
              continue;
            }
          }
          frame.ip = ip;
          fiber.sp = sp + 3;
          setElem(target, key, value, strict: template.strict);
          stack = fiber.stack;
          if (keepValue) stack[sp++] = value;
        case Op.loadThis:
          stack[sp++] = frame.thisValue;
        case Op.getMethod:
          final keyIndex = code[ip++];
          final site = code[ip++];
          final target = stack[sp - 1];
          Object? found = missing;
          final cache = template.caches[site >> 1];
          if (cache != null) {
            if (target is JsObject) {
              found = cache.read(target);
            } else if (target is String) {
              found = cache.read(stringProto);
            }
          }
          frame.ip = ip;
          fiber.sp = sp;
          if (identical(found, missing)) {
            found = readSite(
              target,
              constants[keyIndex] as String,
              template,
              site >> 1,
            );
            stack = fiber.stack;
          } else if (found is Accessor) {
            found = readAccessor(found, target);
            stack = fiber.stack;
          }
          stack[sp - 1] = found;
          stack[sp++] = target;
        case Op.initProp:
          final key = constants[code[ip++]] as String;
          final site = code[ip++];
          final value = stack[--sp];
          final target = stack[sp - 1] as JsObject;
          if (value is JsClosure &&
              value.template.kind == FunctionKindCode.method) {
            value.home = target;
          }
          final cache = template.caches[site >> 1];
          if (cache == null || !cache.define(target, value)) {
            defineSite(target, key, value, template, site >> 1);
          }
        case Op.loadCell:
          stack[sp++] = (stack[base + code[ip++]] as Cell).value;
        case Op.add:
          final b = stack[--sp];
          final a = stack[sp - 1];
          if (a is int && b is int) {
            // Integers stay exact only up to 2^53, as JavaScript numbers do.
            final sum = a + b;
            stack[sp - 1] = switch (((sum + _safeBias) >>> 54) == 0) {
              true => sum,
              false => sum.toDouble(),
            };
          } else if (a is num && b is num) {
            stack[sp - 1] = a + b;
          } else if (a is String && b is String) {
            final length = a.length + b.length;
            if (length >= Interpreter.shortString) {
              frame.ip = ip;
              fiber.sp = sp;
              chargeString(length, math.min(a.length, b.length));
            }
            stack[sp - 1] = a + b;
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            stack[sp - 1] = add(a, b);
            stack = fiber.stack;
          }
        case Op.getElemLocal:
          final target = stack[base + code[ip++]];
          final key = stack[base + code[ip++]];
          if (key is int && target is JsArray) {
            final list = target.list;
            if (key >= 0 && key < list.length) {
              final item = list[key];
              if (!identical(item, hole)) {
                stack[sp++] = item;
                continue;
              }
            }
          }
          frame.ip = ip;
          fiber.sp = sp;
          // Either local may be one that `+=` builds a string in.
          final value = getElem(flat(target), flat(key));
          stack = fiber.stack;
          stack[sp++] = value;
        case Op.jumpIfTrueKeep:
          final target = code[ip++];
          if (toBoolean(stack[sp - 1])) {
            ip = target;
          } else {
            sp--;
          }
        case Op.instanceOf:
          final b = stack[--sp];
          frame.ip = ip;
          fiber.sp = sp;
          stack[sp - 1] = instanceOf(stack[sp - 1], b);
          stack = fiber.stack;
        case Op.jumpIfTrue:
          final target = code[ip++];
          if (toBoolean(stack[--sp])) {
            if (target < ip) {
              fuel--;
              if (fuel < 0) {
                frame.ip = target;
                fiber.sp = sp;
                if (_fuelOut(fiber)) throw const ScriptSuspended();
              }
            }
            ip = target;
          }
        case Op.jumpIfFalseKeep:
          final target = code[ip++];
          if (!toBoolean(stack[sp - 1])) {
            ip = target;
          } else {
            sp--;
          }
        case Op.bitAnd:
          final b = stack[--sp];
          final a = stack[sp - 1];
          if (a is int &&
              b is int &&
              ((a + 0x80000000) | (b + 0x80000000)) >>> 32 == 0) {
            stack[sp - 1] = a & b;
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            stack[sp - 1] = binaryNumeric(NumericOp.bitAnd, a, b);
            stack = fiber.stack;
          }
        case Op.loadUndef:
          stack[sp++] = undefined;
        case Op.storeUpval:
          frame.closure.upvalues[code[ip++]].value = stack[--sp];
        case Op.closure:
          final child = template.functions[code[ip++]];
          stack[sp++] = _makeClosure(child, frame, stack, base);
        case Op.misc:
          frame.ip = ip;
          fiber.sp = sp;
          final depth = fiber.depth;
          _misc(fiber, frame, template);
          stack = fiber.stack;
          sp = fiber.sp;
          if (fiber.depth != depth) {
            // `super(...)` started the parent constructor in a frame.
            frame = fiber.top;
            template = frame.closure.template;
            code = template.code;
            constants = template.constants;
            base = frame.base;
          }
          ip = frame.ip;
        case Op.sub:
          final b = stack[--sp];
          final a = stack[sp - 1];
          if (a is int && b is int) {
            final difference = a - b;
            stack[sp - 1] = switch (((difference + _safeBias) >>> 54) == 0) {
              true => difference,
              false => difference.toDouble(),
            };
          } else if (a is num && b is num) {
            stack[sp - 1] = a - b;
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            stack[sp - 1] = binaryNumeric(NumericOp.sub, a, b);
            stack = fiber.stack;
          }
        case Op.toStr:
          final a = stack[sp - 1];
          if (a is! String) {
            frame.ip = ip;
            fiber.sp = sp;
            if (a is JsObject && _enterToString(fiber, a, sp)) {
              stack = fiber.stack;
              frame = fiber.top;
              template = frame.closure.template;
              code = template.code;
              constants = template.constants;
              ip = 0;
              base = frame.base;
              sp = fiber.sp;
              continue;
            }
            stack[sp - 1] = toStringValue(a);
            stack = fiber.stack;
          }
        case Op.jumpBack:
          profiler?.tick('loop ${template.name}:${template.lineAt(ip)}');
          fuel--;
          if (fuel < 0) {
            frame.ip = code[ip];
            fiber.sp = sp;
            if (_fuelOut(fiber)) throw const ScriptSuspended();
          }
          ip = code[ip];
        case Op.wrapCell:
          final slot = base + code[ip++];
          stack[slot] = Cell(stack[slot]);
        case Op.forInNext:
          final exit = code[ip++];
          final iterator = stack[sp - 1] as _KeyIterator;
          var found = false;
          final keys = iterator.keys;
          while (iterator.index < keys.length) {
            final key = keys[iterator.index++];
            final target = iterator.target;
            final mayHaveGone = iterator.removals != JsObject.removals;
            final present = switch (target) {
              final JsObject object when mayHaveGone => !identical(
                object.lookup(key),
                missing,
              ),
              _ => true,
            };
            if (!present) continue;
            stack[sp++] = key;
            found = true;
            break;
          }
          if (!found) ip = exit;
        case Op.newObject:
          stack[sp++] = JsObject(objectProto);
        case Op.initCell:
          final slot = base + code[ip++];
          final existing = stack[slot];
          if (existing is Cell && existing.pending) {
            existing.pending = false;
            existing.value = stack[--sp];
          } else {
            stack[slot] = Cell(stack[--sp]);
          }
        case Op.newArray:
          final count = code[ip++];
          final items = stack.sublist(sp - count, sp);
          sp -= count;
          stack[sp++] = JsArray.wide(arrayProto, items);
        case Op.toNumeric:
          final a = stack[sp - 1];
          if (a is! num && a is! BigInt) {
            frame.ip = ip;
            fiber.sp = sp;
            final primitive = toPrimitive(a, 'number');
            stack[sp - 1] = switch (primitive) {
              final BigInt big => big,
              _ => toNumber(primitive),
            };
            stack = fiber.stack;
          }
        case Op.sne:
          final b = stack[--sp];
          stack[sp - 1] = !strictEquals(stack[sp - 1], b);
        case Op.typeOf:
          stack[sp - 1] = typeOf(stack[sp - 1]);
        case Op.newOp:
          final argc = code[ip++];
          frame.ip = ip;
          final constructor = stack[sp - argc - 1];
          if (constructor is JsClosure &&
              constructor.isConstructor &&
              fiber.depth <= Interpreter.maxFrameDepth) {
            _enterConstructor(fiber, constructor, argc, sp);
            stack = fiber.stack;
            frame = fiber.top;
            template = frame.closure.template;
            code = template.code;
            constants = template.constants;
            ip = 0;
            base = frame.base;
            sp = fiber.sp;
            continue;
          }
          final args = stack.sublist(sp - argc, sp);
          sp -= argc;
          final function = stack[--sp];
          fiber.sp = sp;
          fuel--;
          if (fuel < 0) _refuel();
          final result = construct(function, args);
          stack = fiber.stack;
          stack[sp++] = result;
        case Op.loadSpecial:
          final kind = code[ip++];
          final operand = code[ip++];
          frame.ip = ip;
          fiber.sp = sp;
          if (kind >= SpecialLoad.checkedBase) {
            final held = switch ((kind - SpecialLoad.checkedBase) & 3) {
              SpecialLoad.whereLocal => stack[base + operand],
              SpecialLoad.whereCell => (stack[base + operand] as Cell).value,
              _ => frame.closure.upvalues[operand].value,
            };
            if (identical(held, uninitialized)) {
              _throwUninitialized(
                constants[(kind - SpecialLoad.checkedBase) >> 2] as String,
              );
            }
            stack[sp++] = held;
            continue;
          }
          if (kind == SpecialLoad.uninitialized) {
            stack[sp++] = uninitialized;
            continue;
          }
          if (kind >= SpecialLoad.cellLocal) {
            final cell = switch (kind == SpecialLoad.cellLocal) {
              true => _evalCell(stack, base + operand),
              false => frame.closure.upvalues[operand],
            };
            cell.value = flat(cell.value);
            stack[sp++] = cell;
            continue;
          }
          if (kind >= SpecialLoad.ropeLength) {
            sp = _loadHeldForAppend(fiber, kind, constants, operand);
            stack = fiber.stack;
            continue;
          }
          final held = switch (kind) {
            SpecialLoad.flatLocal ||
            SpecialLoad.ropeLocal => stack[base + operand],
            SpecialLoad.flatCell ||
            SpecialLoad.ropeCell => (stack[base + operand] as Cell).value,
            SpecialLoad.flatUpval ||
            SpecialLoad.ropeUpval => frame.closure.upvalues[operand].value,
            _ => _readGlobal(template, operand, keepRope: true),
          };
          stack = fiber.stack;
          if (kind < SpecialLoad.ropeLocal) {
            stack[sp++] = flat(held);
          } else {
            stack[sp++] = held;
            stack[sp++] = _ropeLength(held);
          }
        case Op.seq:
          final b = stack[--sp];
          stack[sp - 1] = strictEquals(stack[sp - 1], b);
        case Op.loadFalse:
          stack[sp++] = false;
        case Op.switchJump:
          final kind = code[ip++];
          final count = code[ip++];
          final operand = code[ip++];
          var value = stack[--sp];
          var target = code[ip];
          if (kind == SwitchKind.ints) {
            if (value is double && value == value.truncateToDouble()) {
              if (value.abs() < 1 << 30) value = value.toInt();
            }
            if (value is int) {
              final index = value - operand;
              if (index >= 0 && index < count) target = code[ip + 1 + index];
            }
          } else {
            if (value is JsRope) {
              frame.ip = ip;
              fiber.sp = sp;
              value = flat(value);
              stack = fiber.stack;
            }
            if (value is String) {
              final keys = constants[operand] as List<String>;
              for (var index = 0; index < count; index++) {
                if (keys[index] == value) {
                  target = code[ip + 1 + index];
                  break;
                }
              }
            }
          }
          ip = target;
        case Op.inc:
          final a = stack[sp - 1];
          if (a is int && a < _maxSafeInteger) {
            stack[sp - 1] = a + 1;
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            stack[sp - 1] = stepNumeric(a, 1);
            stack = fiber.stack;
          }
        case Op.forOfNext:
          final exit = code[ip++];
          frame.ip = ip;
          fiber.sp = sp;
          final iterator = stack[sp - 1] as _ValueIterator;
          final step = _iteratorNext(iterator);
          stack = fiber.stack;
          if (identical(step, _iterationDone)) {
            ip = exit;
          } else {
            stack[sp++] = step;
          }
        case Op.loadTrue:
          stack[sp++] = true;
        case Op.not:
          stack[sp - 1] = !toBoolean(stack[sp - 1]);
        case Op.dec:
          final a = stack[sp - 1];
          if (a is int && a > -_maxSafeInteger) {
            stack[sp - 1] = a - 1;
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            stack[sp - 1] = stepNumeric(a, -1);
            stack = fiber.stack;
          }
        case Op.eq:
          final b = stack[--sp];
          frame.ip = ip;
          fiber.sp = sp;
          stack[sp - 1] = looseEquals(stack[sp - 1], b);
          stack = fiber.stack;
        case Op.tryEnd:
          fiber.handlers.removeLast();
        case Op.tryBegin:
          fiber.handlers.add(_Handler(fiber.depth, code[ip++], sp));
        case Op.storeCell:
          (stack[base + code[ip++]] as Cell).value = stack[--sp];
        case Op.loadLocalFlat:
          final held = stack[base + code[ip++]];
          if (held is JsRope) {
            frame.ip = ip;
            fiber.sp = sp;
            stack[sp++] = flat(held);
            stack = fiber.stack;
            continue;
          }
          stack[sp++] = held;
        case Op.shl:
          final b = stack[--sp];
          final a = stack[sp - 1];
          if (a is int && b is int && (a + 0x80000000) >>> 32 == 0) {
            stack[sp - 1] = _toInt32(a << (b & 31));
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            stack[sp - 1] = binaryNumeric(NumericOp.shl, a, b);
            stack = fiber.stack;
          }
        case Op.bitXor:
          final b = stack[--sp];
          final a = stack[sp - 1];
          if (a is int &&
              b is int &&
              ((a + 0x80000000) | (b + 0x80000000)) >>> 32 == 0) {
            stack[sp - 1] = a ^ b;
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            stack[sp - 1] = binaryNumeric(NumericOp.bitXor, a, b);
            stack = fiber.stack;
          }
        case Op.appendVar:
          final where = code[ip++];
          final operand = code[ip++];
          final right = stack[--sp];
          final Cell? holder = switch (where) {
            AppendTarget.local => null,
            AppendTarget.cell => stack[base + operand] as Cell,
            _ => frame.closure.upvalues[operand],
          };
          final left = switch (holder) {
            null => stack[base + operand],
            _ => holder.value,
          };
          final Object? total;
          if (left is int && right is int) {
            final sum = left + right;
            total = switch (((sum + _safeBias) >>> 54) == 0) {
              true => sum,
              false => sum.toDouble(),
            };
          } else if (left is num && right is num) {
            total = left + right;
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            total = ropeAppend(left, _ropeLength(left), right);
            stack = fiber.stack;
          }
          switch (holder) {
            case null:
              stack[base + operand] = total;
            case final Cell cell:
              cell.value = total;
          }
        case Op.lt:
          final b = stack[--sp];
          final a = stack[sp - 1];
          if (a is num && b is num) {
            stack[sp - 1] = a < b;
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            stack[sp - 1] = lessThan(a, b) ?? false;
            stack = fiber.stack;
          }
        case Op.gt:
          final b = stack[--sp];
          final a = stack[sp - 1];
          if (a is num && b is num) {
            stack[sp - 1] = a > b;
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            stack[sp - 1] = lessThan(b, a) ?? false;
            stack = fiber.stack;
          }
        case Op.ge:
          final b = stack[--sp];
          final a = stack[sp - 1];
          if (a is num && b is num) {
            stack[sp - 1] = a >= b;
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            final result = lessThan(a, b);
            stack[sp - 1] = result == false;
            stack = fiber.stack;
          }
        case Op.shr:
          final b = stack[--sp];
          final a = stack[sp - 1];
          if (a is int && b is int && (a + 0x80000000) >>> 32 == 0) {
            stack[sp - 1] = a >> (b & 31);
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            stack[sp - 1] = binaryNumeric(NumericOp.shr, a, b);
            stack = fiber.stack;
          }
        case Op.await:
          frame.ip = ip;
          fiber.sp = sp - 1;
          final value = stack[--sp];
          return _await(fiber, value);
        case Op.voidOp:
          stack[sp - 1] = undefined;
        case Op.div:
          final b = stack[--sp];
          final a = stack[sp - 1];
          if (a is int && b is int && b != 0) {
            final quotient = a ~/ b;
            stack[sp - 1] = switch (quotient * b == a) {
              true => quotient,
              false => a / b,
            };
          } else if (a is num && b is num) {
            stack[sp - 1] = a / b;
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            stack[sp - 1] = binaryNumeric(NumericOp.div, a, b);
            stack = fiber.stack;
          }
        case Op.throwOp:
          frame.ip = ip;
          fiber.sp = sp;
          final thrown = stack[--sp];
          // A handler in this run of the loop takes over without a Dart
          // exception unwinding through the interpreter.
          if (_unwind(fiber, thrown, stopDepth)) {
            stack = fiber.stack;
            frame = fiber.top;
            template = frame.closure.template;
            code = template.code;
            constants = template.constants;
            ip = frame.ip;
            base = frame.base;
            sp = fiber.sp;
            continue;
          }
          throw JsThrow(thrown);
        case Op.mul:
          final b = stack[--sp];
          final a = stack[sp - 1];
          if (a is int && b is int) {
            final product = a * b;
            // Exact only when both factors fit 32 bits; then the product
            // fits 63 and needs just the 2^53 check. A zero product may be
            // `-0`, which `multiply` settles.
            final narrow = ((a + 0x80000000) | (b + 0x80000000)) >>> 32 == 0;
            final safe = ((product + _safeBias) >>> 54) == 0;
            stack[sp - 1] = switch (narrow && safe && product != 0) {
              true => product,
              false => multiply(a, b),
            };
          } else if (a is num && b is num) {
            stack[sp - 1] = multiply(a, b);
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            stack[sp - 1] = binaryNumeric(NumericOp.mul, a, b);
            stack = fiber.stack;
          }
        case Op.le:
          final b = stack[--sp];
          final a = stack[sp - 1];
          if (a is num && b is num) {
            stack[sp - 1] = a <= b;
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            final result = lessThan(b, a);
            stack[sp - 1] = result == false;
            stack = fiber.stack;
          }
        case Op.yieldValue:
          frame.ip = ip;
          fiber.sp = sp - 1;
          fiber.yielded = stack[--sp];
          fiber.yielding = true;
          return _suspended;
        case Op.ushr:
          final b = stack[--sp];
          final a = stack[sp - 1];
          if (a is int && b is int && (a + 0x80000000) >>> 32 == 0) {
            stack[sp - 1] = (a & 0xFFFFFFFF) >> (b & 31);
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            stack[sp - 1] = binaryNumeric(NumericOp.ushr, a, b);
            stack = fiber.stack;
          }
        case Op.mod:
          final b = stack[--sp];
          final a = stack[sp - 1];
          if (a is int && b is int && a >= 0 && b > 0) {
            stack[sp - 1] = a % b;
          } else {
            frame.ip = ip;
            fiber.sp = sp;
            stack[sp - 1] = binaryNumeric(NumericOp.mod, a, b);
            stack = fiber.stack;
          }
        default:
          frame.ip = ip;
          fiber.sp = sp;
          final depth = fiber.depth;
          _coldOp(op, fiber, frame);
          // A spread call into the DOM may leave reactions to run.
          if (_reactionsWaiting) _startReactions(fiber);
          stack = fiber.stack;
          sp = fiber.sp;
          if (fiber.depth != depth) {
            frame = fiber.top;
            template = frame.closure.template;
            code = template.code;
            constants = template.constants;
            base = frame.base;
          }
          ip = frame.ip;
      }
    }
  }

  /// The instructions pages seldom run, kept out of the interpreter loop so
  /// the loop's own code stays small. Reads the operands after [op] at the
  /// frame's `ip` and leaves `ip` and the stack height in the frame and
  /// fiber.
  void _coldOp(int op, Fiber fiber, Frame frame) {
    final template = frame.closure.template;
    final code = template.code;
    final constants = template.constants;
    final base = frame.base;
    var stack = fiber.stack;
    var ip = frame.ip;
    var sp = fiber.sp;
    switch (op) {
      case Op.ropeAdd:
        final right = stack[--sp];
        final length = stack[--sp] as int;
        final left = stack[sp - 1];
        if (left is num && right is num) {
          stack[sp - 1] = left + right;
        } else {
          frame.ip = ip;
          fiber.sp = sp;
          final joined = ropeAppend(left, length, right);
          stack = fiber.stack;
          stack[sp - 1] = joined;
        }
      case Op.initArguments:
        stack[base + code[ip++]] = _makeArguments(frame);
      case Op.tryBeginFinally:
        fiber.handlers.add(
          _Handler(fiber.depth, code[ip++], sp, isFinally: true),
        );
      case Op.forInInit:
        frame.ip = ip;
        fiber.sp = sp;
        final target = stack[sp - 1];
        final ownKeysOnly =
            target is JsObject &&
            target.runtimeType == JsObject &&
            _protosAddNoKeys(target);
        stack[sp - 1] = _KeyIterator(
          target,
          _forInKeys(target),
          switch (ownKeysOnly) {
            true => JsObject.removals,
            false => -1,
          },
        );
      case Op.bitNot:
        final a = stack[sp - 1];
        if (a is BigInt) {
          stack[sp - 1] = ~a;
        } else {
          frame.ip = ip;
          fiber.sp = sp;
          final operand = toPrimitive(a, 'number');
          stack[sp - 1] = switch (operand) {
            final BigInt big => ~big,
            _ => ~toInt32(operand),
          };
          stack = fiber.stack;
        }
      case Op.resetCell:
        stack[base + code[ip++]] = undefined;
      case Op.dup2:
        stack[sp] = stack[sp - 2];
        stack[sp + 1] = stack[sp - 1];
        sp += 2;
      case Op.jumpIfNotUndefinedKeep:
        final target = code[ip++];
        if (!identical(stack[sp - 1], undefined)) ip = target;
      case Op.forOfInit:
        frame.ip = ip;
        fiber.sp = sp;
        stack[sp - 1] = _makeIterator(stack[sp - 1]);
        stack = fiber.stack;
      case Op.jumpIfNullish:
        final target = code[ip++];
        final value = stack[--sp];
        if (value == null || identical(value, undefined)) ip = target;
      case Op.getMethodElem:
        frame.ip = ip;
        fiber.sp = sp;
        final key = stack[--sp];
        final target = stack[sp - 1];
        final function = getElem(target, key);
        stack = fiber.stack;
        stack[sp - 1] = function;
        stack[sp++] = target;
      case Op.loadCallee:
        stack[sp++] = frame.closure;
      case Op.ne:
        final b = stack[--sp];
        frame.ip = ip;
        fiber.sp = sp;
        stack[sp - 1] = !looseEquals(stack[sp - 1], b);
        stack = fiber.stack;
      case Op.inOp:
        final b = stack[--sp];
        frame.ip = ip;
        fiber.sp = sp;
        stack[sp - 1] = hasProperty(b, toPropertyKey(stack[sp - 1]));
        stack = fiber.stack;
      case Op.jumpIfNotNullishKeep:
        final target = code[ip++];
        final value = stack[sp - 1];
        if (value != null && !identical(value, undefined)) {
          ip = target;
        } else {
          sp--;
        }
      case Op.swap:
        final top = stack[sp - 1];
        stack[sp - 1] = stack[sp - 2];
        stack[sp - 2] = top;
      case Op.arraySpread:
        frame.ip = ip;
        fiber.sp = sp;
        final source = stack[--sp];
        final target = (stack[sp - 1] as JsArray).list;
        _iterateInto(source, target);
        stack = fiber.stack;
      case Op.iterClose:
        frame.ip = ip;
        fiber.sp = sp;
        final iterator = stack[sp - 1];
        if (iterator is _ValueIterator) {
          final target = iterator.protocol;
          if (target != null) {
            final close = getProp(target, 'return');
            if (close is JsFunction) callFunction(close, target, const []);
          }
        }
        stack = fiber.stack;
      case Op.arrayPush:
        final value = stack[--sp];
        (stack[sp - 1] as JsArray).list.add(value);
      case Op.initThis:
        stack[base + code[ip++]] = frame.thisValue;
      case Op.initElem:
        final value = stack[--sp];
        final key = stack[--sp];
        frame.ip = ip;
        fiber.sp = sp;
        final target = stack[sp - 1] as JsObject;
        target.putComputed(toPropertyKey(key), value);
      case Op.neg:
        final a = stack[sp - 1];
        if (a is num) {
          stack[sp - 1] = switch (a) {
            0 => -0.0,
            _ => -a,
          };
        } else {
          frame.ip = ip;
          fiber.sp = sp;
          stack[sp - 1] = negate(a);
          stack = fiber.stack;
        }
      case Op.callSpread:
        final nameIndex = code[ip++];
        frame.ip = ip;
        final list = (stack[--sp] as JsArray).list;
        final thisValue = stack[--sp];
        final function = stack[--sp];
        fiber.sp = sp;
        if (function is! JsFunction) {
          throwError(
            'TypeError',
            '${constants[nameIndex]} is not a function',
          );
        }
        // The callee's frame is the loop's next; ip and the stack height
        // are its own now.
        if (_enterWithList(
          fiber,
          function,
          thisValue,
          List<Object?>.of(list),
          sp,
        )) {
          return;
        }
        _markNative(fiber);
        final result = callFunction(
          function,
          thisValue,
          List<Object?>.of(list),
        );
        _nativeSite = -1;
        stack = fiber.stack;
        stack[sp++] = result;
      case Op.freshCell:
        final slot = base + code[ip++];
        final cell = stack[slot];
        if (cell is Cell) stack[slot] = Cell(flat(cell.value));
      case Op.defineGlobal:
        globalObject.put(constants[code[ip++]] as String, stack[--sp]);
      case Op.exp:
        final b = stack[--sp];
        final a = stack[sp - 1];
        frame.ip = ip;
        fiber.sp = sp;
        stack[sp - 1] = binaryNumeric(NumericOp.pow, a, b);
        stack = fiber.stack;
      case Op.pos:
        frame.ip = ip;
        fiber.sp = sp;
        stack[sp - 1] = toNumber(stack[sp - 1]);
        stack = fiber.stack;
      case Op.rot3:
        final a = stack[sp - 3];
        stack[sp - 3] = stack[sp - 2];
        stack[sp - 2] = stack[sp - 1];
        stack[sp - 1] = a;
      case Op.storeSpecial:
        final kind = code[ip++];
        final operand = code[ip++];
        frame.ip = ip;
        fiber.sp = sp;
        if (kind >= SpecialStore.checkedBase) {
          final value = stack[--sp];
          final where = (kind - SpecialStore.checkedBase) & 3;
          final held = switch (where) {
            SpecialLoad.whereLocal => stack[base + operand],
            SpecialLoad.whereCell => (stack[base + operand] as Cell).value,
            _ => frame.closure.upvalues[operand].value,
          };
          if (identical(held, uninitialized)) {
            fiber.sp = sp;
            _throwUninitialized(
              constants[(kind - SpecialStore.checkedBase) >> 2] as String,
            );
          }
          switch (where) {
            case SpecialLoad.whereLocal:
              stack[base + operand] = value;
            case SpecialLoad.whereCell:
              (stack[base + operand] as Cell).value = value;
            default:
              frame.closure.upvalues[operand].value = value;
          }
          break;
        }
        if (kind == SpecialStore.strictGlobal) {
          final name = constants[operand] as String;
          if (identical(globalObject.lookup(name), missing)) {
            fiber.sp = sp - 1;
            throwError('ReferenceError', '$name is not defined');
          }
          fiber.sp = sp - 1;
          setProp(globalObject, name, flat(stack[--sp]), strict: true);
          stack = fiber.stack;
          break;
        }
        if (kind == SpecialStore.superProp) {
          final value = stack[--sp];
          fiber.sp = sp;
          _superStore(frame, constants[operand] as String, value);
        } else {
          sp = _storeAppended(fiber, kind, constants, operand);
        }
        stack = fiber.stack;
      default:
        throw StateError('Unknown opcode $op at ${ip - 1}');
    }
    frame.ip = ip;
    fiber.sp = sp;
  }

  /// The result of the comparison [kind] (a [CompareKind] without the jump
  /// polarity) of [a] and [b].
  /// The slow path of [Op.binaryInt]: [a] and the integer [b] combined by
  /// the binary operation [op] as the plain instruction would.
  Object? _binaryWithInt(int op, Object? a, int b) {
    if (op == Op.add) return add(a, b);
    final numeric = switch (op) {
      Op.sub => NumericOp.sub,
      Op.bitAnd => NumericOp.bitAnd,
      Op.bitOr => NumericOp.bitOr,
      Op.bitXor => NumericOp.bitXor,
      Op.shl => NumericOp.shl,
      Op.shr => NumericOp.shr,
      Op.ushr => NumericOp.ushr,
      _ => NumericOp.mod,
    };
    if (numeric == NumericOp.sub && a is num) return a - b;
    return binaryNumeric(numeric, a, b);
  }

  bool _compare(int kind, Object? a, Object? b) => switch (kind) {
    CompareKind.lt => lessThan(a, b) ?? false,
    CompareKind.le => lessThan(b, a) == false,
    CompareKind.gt => lessThan(b, a) ?? false,
    CompareKind.ge => lessThan(a, b) == false,
    CompareKind.seq => strictEquals(a, b),
    CompareKind.sne => !strictEquals(a, b),
    CompareKind.eq => looseEquals(a, b),
    _ => !looseEquals(a, b),
  };

  /// [value] plus [delta] after converting it to a number, for `++` and `--`.
  Object? stepNumeric(Object? value, int delta) {
    if (value is num) return fitNumber(value + delta);
    final primitive = toPrimitive(value, 'number');
    if (primitive is BigInt) return primitive + BigInt.from(delta);
    return fitNumber(toNumber(primitive) + delta);
  }

  Never _throwUninitialized(String name) => throwError(
    'ReferenceError',
    "Cannot access '$name' before initialization",
  );

  Object? _divide(num a, num b) {
    if (a is int && b is int && b != 0) {
      if (a % b == 0) return a ~/ b;
      return a / b;
    }
    return a / b;
  }

  /// The `arguments` object of [frame], over the list of its arguments.
  JsArray _makeArguments(Frame frame) {
    argumentsObjects++;
    final arguments = JsArray.arguments(
      objectProto,
      frame.arguments ?? <Object?>[],
    );
    final iterator = _argumentsIterator ??= arrayProto.lookup('@@iterator');
    // Every arguments object starts with the same two properties, so the
    // shape they make is found once and reused.
    final known = _argumentsShape;
    if (known != null) {
      arguments
        ..propShape = known
        ..slots = (List<Object?>.filled(2, null)
          ..[0] = iterator
          ..[1] = frame.closure);
    } else {
      arguments
        ..put('@@iterator', iterator)
        ..put('callee', frame.closure);
      _argumentsShape = arguments.propShape;
    }
    return arguments;
  }

  JsClosure _makeClosure(
    FunctionTemplate child,
    Frame frame,
    List<Object?> stack,
    int base,
  ) {
    final captures = child.captures;
    final cells = switch (captures.isEmpty) {
      true => JsClosure.noUpvalues,
      false => List<Cell>.filled(captures.length, _unusedCell),
    };
    for (var index = 0; index < captures.length; index++) {
      final capture = captures[index];
      if (!capture.capturesParentLocal) {
        cells[index] = frame.closure.upvalues[capture.captureIndex];
        continue;
      }
      final slot = base + capture.captureIndex;
      final held = stack[slot];
      if (held is Cell) {
        cells[index] = held;
        continue;
      }
      // A hoisted function reached a variable declared further down.
      final early = Cell(held)..pending = true;
      stack[slot] = early;
      cells[index] = early;
    }
    final closure = JsClosure(
      switch ((child.isAsync, child.isGenerator)) {
        (true, true) => asyncGeneratorFunctionProto,
        (true, false) => asyncFunctionProto,
        (false, true) => generatorFunctionProto,
        _ => functionProto,
      },
      child,
      cells,
    );
    if (child.kind == FunctionKindCode.arrow) closure.home = frame.closure.home;
    return closure;
  }

  void _defineAccessor(
    JsObject target,
    String key,
    Object? function,
    int kind,
  ) {
    final existing = target.rawGet(key);
    final accessor = switch (existing) {
      final Accessor current when current.isPair => current,
      _ => Accessor(),
    };
    if (function is JsClosure) function.home = target;
    if (function is JsFunction) {
      switch (kind) {
        case 1:
          accessor.getter = function;
        default:
          accessor.setter = function;
      }
    }
    target.put(key, accessor);
  }

  Object? _superConstruct(Frame frame, List<Object?> args) {
    final closure = frame.closure;
    final parent = closure.parentClass;
    if (parent == null) {
      throwError('SyntaxError', "'super' keyword unexpected here");
    }
    final newTarget = frame.newTarget ?? closure;
    final instance = construct(parent, args, newTarget);
    frame.thisValue = instance;
    if (instance is JsObject) _runFieldInitializers(closure, instance);
    return instance;
  }

  /// `super.key = value`: a setter on the parent runs with `this`; otherwise
  /// the value lands on `this` itself.
  void _superStore(Frame frame, String key, Object? value) {
    JsObject? cursor = frame.closure.home?.proto;
    while (cursor != null) {
      final raw = cursor.rawGet(key);
      if (raw is Accessor && raw.isPair) {
        final setter = raw.setter;
        if (setter != null) call1(setter, frame.thisValue, value);
        return;
      }
      if (cursor.hasOwn(key)) break;
      cursor = cursor.proto;
    }
    setProp(frame.thisValue, key, value);
  }

  Object? _superLookup(Frame frame, String key) {
    final home = frame.closure.home;
    final parent = home?.proto;
    if (parent == null) return undefined;
    final value = parent.lookup(key);
    if (identical(value, missing)) return undefined;
    if (value is Accessor) {
      final getter = value.getter;
      if (getter == null) return undefined;
      return callFunction(getter, frame.thisValue, const []);
    }
    return value;
  }

  List<String> _forInKeys(Object? target) {
    if (target is String) {
      return [for (var index = 0; index < target.length; index++) '$index'];
    }
    if (target is! JsObject) return const [];
    // Most loops walk an object whose prototypes add nothing: its own keys
    // are the answer, with no set to drop repeats.
    if (_protosAddNoKeys(target)) {
      return switch (target.hidesFromEnumeration) {
        true => const [],
        false => target.ownKeys(),
      };
    }
    final keys = <String>[];
    final seen = <String>{};
    JsObject? cursor = target;
    while (cursor != null) {
      if (!cursor.hidesFromEnumeration) {
        for (final key in cursor.ownKeys()) {
          if (seen.add(key)) keys.add(key);
        }
      }
      cursor = cursor.proto;
    }
    return keys;
  }

  _ValueIterator _makeIterator(Object? source) {
    if (source is JsArray) return _ValueIterator.array(source);
    if (source is String) return _ValueIterator.text(source);
    if (source is JsMap) {
      final cursor = LiveCursor(
        () => source.entries.keys.toList(),
        source.entries.containsKey,
        () => source.additions,
      );
      return _ValueIterator.cursor(
        cursor,
        (key) => JsArray(arrayProto, [
          unkeyCollection(key),
          source.entries[key],
        ]),
      );
    }
    if (source is JsSet) {
      final cursor = LiveCursor(
        () => source.items.toList(),
        source.items.contains,
        () => source.additions,
      );
      return _ValueIterator.cursor(cursor, unkeyCollection);
    }
    if (source is JsObject) {
      final factory = source.lookup('@@iterator');
      if (factory is JsFunction) {
        final iterator = callFunction(factory, source, const []);
        if (iterator is JsObject) return _ValueIterator.protocol(iterator);
      }
      if (source.lookup('next') is JsFunction) {
        return _ValueIterator.protocol(source);
      }
    }
    throwError('TypeError', '${describe(source)} is not iterable');
  }

  Object? _iteratorNext(_ValueIterator iterator) {
    final array = iterator.array;
    if (array != null) {
      if (iterator.index >= array.list.length) return _iterationDone;
      final item = array.list[iterator.index++];
      if (identical(item, hole)) return undefined;
      return item;
    }
    final text = iterator.text;
    if (text != null) {
      if (iterator.index >= text.length) return _iterationDone;
      final unit = text.codeUnitAt(iterator.index);
      final isHigh =
          unit >= 0xD800 && unit <= 0xDBFF && iterator.index + 1 < text.length;
      final length = switch (isHigh) {
        true => 2,
        false => 1,
      };
      final piece = text.substring(iterator.index, iterator.index + length);
      iterator.index += length;
      return piece;
    }
    final cursor = iterator.cursor;
    final project = iterator.project;
    if (cursor != null && project != null) {
      final key = cursor.next();
      if (identical(key, _iterationDone)) return _iterationDone;
      return project(key);
    }
    final protocol = iterator.protocol;
    if (protocol == null) return _iterationDone;
    final step = callFunction(getProp(protocol, 'next'), protocol, const []);
    if (step is! JsObject) {
      throwError('TypeError', 'Iterator result is not an object');
    }
    if (toBoolean(getProp(step, 'done'))) return _iterationDone;
    return getProp(step, 'value');
  }

  /// Appends every value [source] iterates to [target].
  void _iterateInto(Object? source, List<Object?> target, {int limit = -1}) {
    if (source is JsArray) {
      target.addAll(source.values);
      return;
    }
    final iterator = _makeIterator(source);
    var taken = 0;
    while (limit < 0 || taken < limit) {
      final value = _iteratorNext(iterator);
      if (identical(value, _iterationDone)) return;
      target.add(value);
      taken++;
    }
    // Stopping early lets the iterator clean up, as leaving a loop does.
    final protocol = iterator.protocol;
    if (protocol == null) return;
    final close = getProp(protocol, 'return');
    if (close is JsFunction) callFunction(close, protocol, const []);
  }

  void _copyProperties(JsObject target, Object? source) {
    if (source == null || identical(source, undefined)) return;
    if (source is String) {
      for (var index = 0; index < source.length; index++) {
        target.put('$index', source[index]);
      }
      return;
    }
    if (source is! JsObject) return;
    if (target.runtimeType == JsObject && target.copyDataProperties(source)) {
      return;
    }
    for (final key in source.ownKeys()) {
      target.put(key, getProp(source, key));
    }
    for (final key in _enumerableSymbolKeys(source)) {
      target.put(key, getProp(source, key));
    }
  }

  /// The keys of the symbol-valued own enumerable properties of [source].
  Iterable<String> _enumerableSymbolKeys(JsObject source) sync* {
    if (source.hasNoRawProperties) return;
    final hidden = source.nonEnumerable;
    for (final key in source.rawKeys.toList()) {
      if (!key.startsWith('@@') || symbolsByKey[key] == null) continue;
      if (hidden != null && hidden.contains(key)) continue;
      yield key;
    }
  }
}
