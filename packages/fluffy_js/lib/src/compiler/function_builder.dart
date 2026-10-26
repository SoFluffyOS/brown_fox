import 'dart:typed_data';

import 'package:fluffy_js/src/ast/ast.dart';
import 'package:fluffy_js/src/compiler/opcodes.dart';
import 'package:fluffy_js/src/vm/function_template.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// Where a loop, switch or labeled statement sends `break` and `continue`.
final class LoopScope {
  LoopScope(this.labels, this.tryDepth, this.isLoop);

  final List<String> labels;
  final int tryDepth;
  final bool isLoop;
  final List<int> breakJumps = [];
  final List<int> continueJumps = [];

  /// A labeled non-loop statement, which only a labeled `break` targets.
  bool isLabeledBlock = false;

  /// Values this loop keeps on the stack across iterations, popped on break.
  int keptValues = 0;

  /// Whether the kept value is an iterator that leaving early must close.
  bool closesIterator = false;
}

/// An enclosing `try`, which a jump out of it has to unwind.
final class TryScope {
  TryScope({required this.hasHandler, this.finalizer});

  final bool hasHandler;
  final Block? finalizer;
}

/// Growable code shared by the functions of one compile. A function being
/// built appends after the code of the functions around it and copies its
/// own part out when done, so no function grows a list of its own.
final class CodeBuffer {
  /// The buffer every compile uses. Compiling never runs script code, so
  /// two compiles are never under way at once.
  static final CodeBuffer shared = CodeBuffer();

  Int32List _data = Int32List(2048);
  var length = 0;

  /// Starts over, and lets go of an unusually large store.
  void reset() {
    length = 0;
    if (_data.length > 65536) _data = Int32List(2048);
  }

  /// Drops everything after the first [newLength] values.
  void truncate(int newLength) {
    length = newLength;
  }

  void add(int value) {
    if (length == _data.length) {
      final grown = Int32List(_data.length * 2)..setRange(0, length, _data);
      _data = grown;
    }
    _data[length++] = value;
  }

  void operator []=(int index, int value) {
    _data[index] = value;
  }

  int at(int index) => _data[index];

  /// A copy of the code from [start] to the end, which is then dropped.
  Int32List takeFrom(int start) {
    final copy = Int32List.fromList(
      Int32List.sublistView(_data, start, length),
    );
    length = start;
    return copy;
  }
}

/// The code, constants and stack bookkeeping of one function being compiled.
final class FunctionBuilder {
  FunctionBuilder(
    this.info,
    this.kind,
    this.name,
    this._buffer, {
    required this.strict,
  }) : _base = _buffer.length;

  /// Whether the function is strict, which changes what some stores do.
  final bool strict;

  final FunctionInfo info;
  final FunctionKindCode kind;
  final String name;
  final CodeBuffer _buffer;
  final int _base;

  /// The local that holds the completion value of an `eval` script.
  int? completion;

  /// The `arguments` of a function that builds the object only when code
  /// needs more than its length and elements; see [Compiler]'s prologue.
  VarInfo? lazyArguments;

  final List<Object?> constants = [];
  Map<String, int>? _stringIndex;
  Map<int, int>? _intIndex;
  Map<double, int>? _doubleIndex;
  final List<FunctionTemplate> functions = [];
  final List<int> lines = [];
  final List<LoopScope> loops = [];
  final List<TryScope> tries = [];
  var depth = 0;
  var maxDepth = 0;
  var temps = 0;
  var lastLine = -1;

  int get localCount => info.localCount + temps;

  /// The position the next instruction will have in this function's code.
  int get here => _buffer.length - _base;

  int newTemp() => info.localCount + temps++;

  void adjust(int delta) {
    depth += delta;
    if (depth > maxDepth) maxDepth = depth;
  }

  /// Where the newest three instructions start (relative to this function's
  /// code), and the newest position some jump lands on. Instructions are only
  /// fused with their neighbours when no jump lands between them.
  var _lastOp = -1;
  var _prevOp = -1;
  var _prev2Op = -1;
  var _prev3Op = -1;
  var _lastLabel = -1;

  int _at(int position) => _buffer.at(_base + position);

  void _set(int position, int value) {
    _buffer[_base + position] = value;
  }

  /// Notes that an instruction starts at [here].
  void _begin() {
    _prev3Op = _prev2Op;
    _prev2Op = _prevOp;
    _prevOp = _lastOp;
    _lastOp = here;
  }

  /// Drops the instructions from [start] on, and forgets what came before
  /// them, which the caller replaces with one fused instruction. Line marks
  /// that pointed into the dropped code move to its start.
  void _cut(int start) {
    _buffer.truncate(_base + start);
    for (var index = lines.length - 2; index >= 0; index -= 2) {
      if (lines[index] <= start) break;
      lines[index] = start;
    }
    _lastOp = -1;
    _prevOp = -1;
    _prev2Op = -1;
    _prev3Op = -1;
  }

  /// Marks the current position as one a jump will land on, and returns it.
  /// Instructions around it are never fused.
  int label() {
    _lastLabel = here;
    return here;
  }

  /// Whether the newest instruction starts with [op] and no jump lands
  /// between it and the next one.
  bool _endsWith(int op) =>
      _lastOp >= 0 && _lastLabel != here && _at(_lastOp) == op;

  /// The binary operations [Op.binaryInt] runs with an integer literal on
  /// the right.
  static const _withInt = {
    Op.add,
    Op.sub,
    Op.bitAnd,
    Op.bitOr,
    Op.bitXor,
    Op.shl,
    Op.shr,
    Op.ushr,
    Op.mod,
  };

  void emit0(int op, int delta) {
    if (op == Op.getElem && _emitElementOfLocals(delta)) return;
    if (_endsWith(Op.loadInt) && _withInt.contains(op)) {
      final value = _at(_lastOp + 1);
      _cut(_lastOp);
      emit2(Op.binaryInt, op, value, delta);
      return;
    }
    if (_emitIntFirst(op, delta)) return;
    if (op == Op.pop && _endsWith(Op.setProp) && _at(_lastOp + 2) & 1 == 0) {
      _set(_lastOp + 2, _at(_lastOp + 2) | 1);
      adjust(delta);
      return;
    }
    if (op == Op.pop && _endsWith(Op.setElem) && _at(_lastOp + 1) == 0) {
      _set(_lastOp + 1, 1);
      adjust(delta);
      return;
    }
    _begin();
    _buffer.add(op);
    adjust(delta);
  }

  void emit1(int op, int a, int delta) {
    if (op == Op.loadLocal && _endsWith(Op.loadLocal)) {
      _set(_lastOp, Op.loadLocal2);
      _buffer.add(a);
      adjust(delta);
      return;
    }
    _begin();
    _buffer
      ..add(op)
      ..add(a);
    adjust(delta);
  }

  /// `&`, `|` and `^` give the same result either way round, and converting
  /// an integer literal does nothing, so `255 & x` with `x` read by one
  /// instruction becomes that read and an [Op.binaryInt].
  bool _emitIntFirst(int op, int delta) {
    final isCommutative = op == Op.bitAnd || op == Op.bitOr || op == Op.bitXor;
    final literal = _prevOp;
    final read = _lastOp;
    if (!isCommutative || literal < 0 || read < 0) return false;
    if (_lastLabel == read || _lastLabel == here) return false;
    if (_at(literal) != Op.loadInt || literal + 2 != read) return false;
    final width = switch (_at(read)) {
      Op.loadThis => 1,
      Op.loadLocal ||
      Op.loadLocalFlat ||
      Op.loadCell ||
      Op.loadUpval ||
      Op.loadGlobal => 2,
      Op.loadSpecial => 3,
      _ => 0,
    };
    if (width == 0 || read + width != here) return false;
    final value = _at(literal + 1);
    final words = [for (var at = read; at < here; at++) _at(at)];
    _cut(literal);
    _begin();
    words.forEach(_buffer.add);
    emit2(Op.binaryInt, op, value, delta);
    return true;
  }

  /// Emits a return of the value on top of the stack. A value just loaded
  /// from a local or `undefined` is returned straight from where it is.
  void emitReturn() {
    var mode = ReturnMode.top;
    if (_endsWith(Op.loadUndef)) {
      _cut(_lastOp);
      mode = ReturnMode.undefined;
    } else if (_endsWith(Op.loadLocal)) {
      final slot = _at(_lastOp + 1);
      _cut(_lastOp);
      mode = slot;
    }
    emit1(Op.returnOp, mode, -1);
  }

  /// Emits a `setElem`; a `pop` right after it asks the operation not to
  /// push its value.
  void emitSetElem() => emit1(Op.setElem, 0, -2);

  /// How many property access sites the code has so far.
  var sites = 0;

  /// Emits a property access `op` of the name [key] with a number for the
  /// site's cache. For a `length` read the lowest bit of the number is set,
  /// so the VM can answer it for arrays and strings without any cache.
  void emitSite(int op, Object? key, int delta) {
    final isLength = op == Op.getProp && key == 'length';
    final site = (sites++ << 1) | (isLength ? 1 : 0);
    final name = constant(key);
    final isRead = op == Op.getProp || op == Op.getMethod;
    final mode = switch (isRead) {
      true => _takeReceiver(op == Op.getMethod),
      false => -1,
    };
    if (mode >= 0) {
      // A read of a property of a local or `this` is one instruction when the
      // site's cache hits; the plain read after it handles the other cases.
      _begin();
      _buffer
        ..add(Op.getPropFrom)
        ..add(mode)
        ..add(name)
        ..add(site);
    }
    emit2(op, name, site, delta);
  }

  /// Removes the load of a local or `this` just before a property read, and
  /// returns the [ReceiverMode] that reads from there instead, or -1.
  int _takeReceiver(bool isMethod) {
    final flag = switch (isMethod) {
      true => ReceiverMode.method,
      false => 0,
    };
    if (_endsWith(Op.loadThis)) {
      _cut(_lastOp);
      return ReceiverMode.thisValue | flag;
    }
    final where = switch (_lastOp >= 0 && _lastLabel != here) {
      true => switch (_at(_lastOp)) {
        Op.loadLocal => 0,
        Op.loadCell => ReceiverMode.cell,
        Op.loadUpval => ReceiverMode.upvalue,
        _ => -1,
      },
      false => -1,
    };
    if (where >= 0) {
      final slot = _at(_lastOp + 1);
      _cut(_lastOp);
      return (slot << ReceiverMode.shift) | where | flag;
    }
    if (_endsWith(Op.loadLocal2)) {
      final first = _at(_lastOp + 1);
      final slot = _at(_lastOp + 2);
      _cut(_lastOp);
      _begin();
      _buffer
        ..add(Op.loadLocal)
        ..add(first);
      return (slot << ReceiverMode.shift) | flag;
    }
    return -1;
  }

  /// Emits an [Op.misc] operation of [kind] with no operands.
  void emitMisc0(int kind, int delta) => emit1(Op.misc, kind, delta);

  /// An [Op.misc] operation with one operand.
  void emitMisc1(int kind, int a, int delta) => emit2(Op.misc, kind, a, delta);

  /// An [Op.misc] operation with two operands.
  void emitMisc2(int kind, int a, int b, int delta) {
    _begin();
    _buffer
      ..add(Op.misc)
      ..add(kind)
      ..add(a)
      ..add(b);
    adjust(delta);
  }

  void emit2(int op, int a, int b, int delta) {
    _begin();
    _buffer
      ..add(op)
      ..add(a)
      ..add(b);
    adjust(delta);
  }

  /// Emits a forward jump and returns the position of its target operand.
  /// A conditional jump straight after a comparison becomes one instruction
  /// that compares and jumps, which reads its operands from locals or an
  /// integer when they were loaded just before.
  int jump(int op, int delta) {
    final isConditional = op == Op.jumpIfFalse || op == Op.jumpIfTrue;
    final compare = switch (_lastOp >= 0 && _lastLabel != here) {
      true => CompareKind.of(_at(_lastOp)),
      false => -1,
    };
    if (isConditional && compare >= 0 && _lastOp == here - 1) {
      final kind = switch (op == Op.jumpIfTrue) {
        true => compare + CompareKind.jumpIfTrue,
        false => compare,
      };
      final compareStart = _lastOp;
      final first = _prevOp;
      final second = _prev2Op;
      final pairOfLocals =
          first >= 0 &&
          _lastLabel != compareStart &&
          _at(first) == Op.loadLocal2 &&
          first + 3 == compareStart;
      if (pairOfLocals) {
        final left = _at(first + 1);
        final right = _at(first + 2);
        _cut(first);
        return _emitLocalJump(kind, left, right, delta);
      }
      // Two single loads stay apart when one of them flattens a rope; the
      // fused compare flattens what it reads instead.
      final twoLocals =
          first >= 0 &&
          second >= 0 &&
          _lastLabel != compareStart &&
          _lastLabel != first &&
          _isLocalLoad(_at(first)) &&
          first + 2 == compareStart &&
          _isLocalLoad(_at(second)) &&
          second + 2 == first;
      if (twoLocals) {
        final left = _at(second + 1);
        final right = _at(first + 1);
        _cut(second);
        return _emitLocalJump(kind, left, right, delta);
      }
      final localAndInt =
          first >= 0 &&
          second >= 0 &&
          _lastLabel != compareStart &&
          _lastLabel != first &&
          _at(first) == Op.loadInt &&
          first + 2 == compareStart &&
          _isLocalLoad(_at(second)) &&
          second + 2 == first;
      if (localAndInt) {
        final left = _at(second + 1);
        final value = _at(first + 1);
        _cut(second);
        return _emitLocalJump(
          kind + CompareKind.immediate,
          left,
          value,
          delta,
        );
      }
      final constant = switch (first >= 0 && _lastLabel != compareStart) {
        true => _loadedConstant(first, compareStart),
        false => -1,
      };
      final localAndConstant =
          constant >= 0 &&
          second >= 0 &&
          _lastLabel != first &&
          _isLocalLoad(_at(second)) &&
          second + 2 == first;
      if (localAndConstant) {
        final left = _at(second + 1);
        _cut(second);
        return _emitLocalJump(
          kind + CompareKind.constant,
          left,
          constant,
          delta,
        );
      }
      final fused = _fuseMirrored(kind, compareStart, delta);
      if (fused >= 0) return fused;
      _cut(compareStart);
      _begin();
      _buffer
        ..add(Op.jumpCmp)
        ..add(kind)
        ..add(0);
      adjust(delta);
      return here - 1;
    }
    _begin();
    _buffer
      ..add(op)
      ..add(0);
    adjust(delta);
    return here - 1;
  }

  /// Fuses the comparisons minified code writes with the constant first
  /// (`null !== a`, `0 === b`) and those of `typeof` a local with a constant
  /// (`"function" == typeof c`, either way round) into one
  /// [Op.jumpCmpLocal]. Loading a constant or a local has no effects, so
  /// the operands can swap places, mirroring the comparison. Returns the
  /// jump's target operand, or -1 when nothing fits.
  int _fuseMirrored(int kind, int compareStart, int delta) {
    final first = _prevOp;
    final second = _prev2Op;
    final third = _prev3Op;
    if (first < 0 || second < 0 || _lastLabel == compareStart) return -1;
    if (_lastLabel == first) return -1;
    final mirrored = (kind & ~7) | CompareKind.mirror(kind & 7);
    // constant, local, compare
    if (_isLocalLoad(_at(first)) && first + 2 == compareStart) {
      final slot = _at(first + 1);
      if (_at(second) == Op.loadInt && second + 2 == first) {
        _cut(second);
        return _emitLocalJump(
          mirrored + CompareKind.immediate,
          slot,
          _at(second + 1),
          delta,
        );
      }
      final constant = _loadedConstant(second, first);
      if (constant >= 0) {
        _cut(second);
        return _emitLocalJump(
          mirrored + CompareKind.constant,
          slot,
          constant,
          delta,
        );
      }
      return -1;
    }
    if (third < 0 || _lastLabel == second) return -1;
    // local, typeof, constant, compare
    final constant = _loadedConstant(first, compareStart);
    final typeofFirst =
        constant >= 0 &&
        _at(second) == Op.typeOf &&
        second + 1 == first &&
        _isLocalLoad(_at(third)) &&
        third + 2 == second;
    if (typeofFirst) {
      final slot = _at(third + 1);
      _cut(third);
      return _emitLocalJump(
        kind + CompareKind.constant + CompareKind.typeofLeft,
        slot,
        constant,
        delta,
      );
    }
    // constant, local, typeof, compare
    final typeofLast =
        _at(first) == Op.typeOf &&
        first + 1 == compareStart &&
        _isLocalLoad(_at(second)) &&
        second + 2 == first;
    if (!typeofLast) return -1;
    final leading = _loadedConstant(third, second);
    if (leading < 0) return -1;
    final slot = _at(second + 1);
    _cut(third);
    return _emitLocalJump(
      mirrored + CompareKind.constant + CompareKind.typeofLeft,
      slot,
      leading,
      delta,
    );
  }

  /// Turns `object[key]` with both loaded from locals just before into one
  /// [Op.getElemLocal].
  bool _emitElementOfLocals(int delta) {
    final int object;
    final int key;
    if (_endsWith(Op.loadLocal2)) {
      object = _at(_lastOp + 1);
      key = _at(_lastOp + 2);
      _cut(_lastOp);
    } else {
      final first = _prevOp;
      final adjacent =
          first >= 0 &&
          _lastOp >= 0 &&
          _lastLabel != here &&
          _lastLabel != _lastOp &&
          first + 2 == _lastOp &&
          _isLocalLoad(_at(first)) &&
          _isLocalLoad(_at(_lastOp));
      if (!adjacent) return false;
      object = _at(first + 1);
      key = _at(_lastOp + 1);
      _cut(first);
    }
    emit2(Op.getElemLocal, object, key, delta);
    return true;
  }

  /// The constant index of the value the instruction at [at] loads when it
  /// ends right at [end], or -1.
  int _loadedConstant(int at, int end) => switch (_at(at)) {
    Op.loadConst when at + 2 == end => _at(at + 1),
    Op.loadNull when at + 1 == end => _nullConstant ??= _add(null),
    Op.loadUndef when at + 1 == end => _undefinedConstant ??= _add(undefined),
    _ => -1,
  };

  int? _nullConstant;
  int? _undefinedConstant;

  static bool _isLocalLoad(int op) =>
      op == Op.loadLocal || op == Op.loadLocalFlat;

  int _emitLocalJump(int kind, int left, int right, int delta) {
    _begin();
    _buffer
      ..add(Op.jumpCmpLocal)
      ..add(kind)
      ..add(left)
      ..add(right)
      ..add(0);
    adjust(delta);
    return here - 1;
  }

  /// Emits an [Op.switchJump] that pops the value to switch on, and returns
  /// the position of its default target operand; the [count] case targets
  /// follow it.
  int switchJump(int kind, int count, int operand) {
    _begin();
    _buffer
      ..add(Op.switchJump)
      ..add(kind)
      ..add(count)
      ..add(operand)
      ..add(0);
    final defaultAt = here - 1;
    for (var index = 0; index < count; index++) {
      _buffer.add(0);
    }
    adjust(-1);
    return defaultAt;
  }

  /// Stores [value] in the operand at [position].
  void putAt(int position, int value) {
    if (value == here) _lastLabel = value;
    _buffer[_base + position] = value;
  }

  void patchHere(int position) {
    putAt(position, here);
  }

  /// The index of [value] in the constant pool, shared among equal strings
  /// and numbers.
  int constant(Object? value) {
    switch (value) {
      case String():
        final index = _stringIndex ??= {};
        final existing = index[value];
        if (existing != null) return existing;
        return index[value] = _add(value);
      case int():
        final index = _intIndex ??= {};
        final existing = index[value];
        if (existing != null) return existing;
        return index[value] = _add(value);
      case double() when !(value == 0 && value.isNegative) && !value.isNaN:
        final index = _doubleIndex ??= {};
        final existing = index[value];
        if (existing != null) return existing;
        return index[value] = _add(value);
      default:
        return _add(value);
    }
  }

  int _add(Object? value) {
    constants.add(value);
    return constants.length - 1;
  }

  void markLine(int line) {
    if (line == lastLine || line <= 0) return;
    lastLine = line;
    lines
      ..add(here)
      ..add(line);
  }

  /// The finished code of this function, leaving the buffer as it was before.
  Int32List takeCode() => _buffer.takeFrom(_base);

  Int32List lineTable() => Int32List.fromList(lines);
}
