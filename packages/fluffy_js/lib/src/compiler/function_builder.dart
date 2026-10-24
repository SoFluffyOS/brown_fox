import 'dart:typed_data';

import 'package:fluffy_js/src/ast/ast.dart';
import 'package:fluffy_js/src/compiler/opcodes.dart';
import 'package:fluffy_js/src/vm/function_template.dart';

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

  /// Where the newest instruction starts, and the newest position some jump
  /// lands on. A comparison may only be fused with the jump after it when no
  /// jump lands between them.
  var _lastOp = -1;
  var _lastLabel = -1;

  void emit0(int op, int delta) {
    _lastOp = _buffer.length;
    _buffer.add(op);
    adjust(delta);
  }

  void emit1(int op, int a, int delta) {
    _lastOp = _buffer.length;
    _buffer
      ..add(op)
      ..add(a);
    adjust(delta);
  }

  /// How many property access sites the code has so far.
  var sites = 0;

  /// Emits a property access `op` of the name [key] with a number for the
  /// site's cache. For a `length` read the lowest bit of the number is set,
  /// so the VM can answer it for arrays and strings without any cache.
  void emitSite(int op, Object? key, int delta) {
    final isLength = op == Op.getProp && key == 'length';
    final site = (sites++ << 1) | (isLength ? 1 : 0);
    emit2(op, constant(key), site, delta);
  }

  void emit2(int op, int a, int b, int delta) {
    _lastOp = _buffer.length;
    _buffer
      ..add(op)
      ..add(a)
      ..add(b);
    adjust(delta);
  }

  /// Emits a forward jump and returns the position of its target operand.
  /// A conditional jump straight after a comparison becomes one instruction
  /// that compares and jumps.
  int jump(int op, int delta) {
    final isConditional = op == Op.jumpIfFalse || op == Op.jumpIfTrue;
    if (isConditional && _lastOp >= 0 && _lastOp == _buffer.length - 1) {
      final kind = CompareKind.of(_buffer.at(_lastOp));
      final labelBetween = _lastLabel == here;
      if (kind >= 0 && !labelBetween) {
        _buffer
          ..truncate(_lastOp)
          ..add(Op.jumpCmp)
          ..add(switch (op == Op.jumpIfTrue) {
            true => kind + CompareKind.jumpIfTrue,
            false => kind,
          })
          ..add(0);
        adjust(delta);
        return here - 1;
      }
    }
    _lastOp = _buffer.length;
    _buffer
      ..add(op)
      ..add(0);
    adjust(delta);
    return here - 1;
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
