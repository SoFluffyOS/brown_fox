/// Bytecode operations. Code is a flat `Int32List`: an opcode followed by its
/// operands. Operands are constant-pool indices, local slots, jump targets
/// (absolute code positions) or counts.
///
/// Keep the count at 128 or fewer: past that the dispatch switch gains a
/// comparison level and every instruction slows by several percent. Fold rare
/// operations into one opcode with a kind operand instead. The JIT tests the
/// cases of that switch one by one in source order, so the interpreter loop
/// lists them by how often pages run them, not by number.
abstract final class Op {
  static const int loadConst = 0; // k
  static const int loadUndef = 1;
  static const int loadNull = 2;
  static const int loadTrue = 3;
  static const int loadFalse = 4;
  static const int loadInt = 5; // value
  static const int loadLocal = 6; // slot
  static const int storeLocal = 7; // slot (pops)
  static const int loadCell = 8; // slot
  static const int storeCell = 9; // slot (pops)
  static const int initCell = 10; // slot (pops value into a fresh cell)
  static const int wrapCell = 11; // slot
  static const int freshCell = 12; // slot
  static const int loadUpval = 13; // index
  static const int storeUpval = 14; // index (pops)
  static const int loadGlobal = 15; // k (name)
  static const int storeGlobal = 16; // k (pops)
  static const int defineGlobal = 17; // k (pops)
  static const int loadThis = 18;
  static const int initThis = 19; // slot
  static const int initArguments = 20; // slot
  static const int loadCallee = 21;
  static const int getProp = 22; // k
  static const int setProp =
      23; // k, site  [obj, value] -> value (site bit 0: drop it)
  static const int getElem = 24;
  static const int setElem =
      25; // drop  [obj, key, value] -> value (or nothing)
  static const int getMethod = 26; // k  [obj] -> [fn, obj]
  static const int getMethodElem = 27; // [obj, key] -> [fn, obj]
  static const int call = 28; // argc  [fn, this, args...]
  static const int callSpread = 29; // [fn, this, argsArray]
  static const int newOp = 30; // argc  [fn, args...]
  static const int add = 31;
  static const int sub = 32;
  static const int mul = 33;
  static const int div = 34;
  static const int mod = 35;
  static const int exp = 36;
  static const int eq = 37;
  static const int ne = 38;
  static const int seq = 39;
  static const int sne = 40;
  static const int lt = 41;
  static const int le = 42;
  static const int gt = 43;
  static const int ge = 44;
  static const int bitAnd = 45;
  static const int bitOr = 46;
  static const int bitXor = 47;
  static const int shl = 48;
  static const int shr = 49;
  static const int ushr = 50;
  static const int inOp = 51;
  static const int instanceOf = 52;
  static const int not = 53;
  static const int neg = 54;
  static const int pos = 55;
  static const int bitNot = 56;
  static const int typeOf = 57;
  static const int voidOp = 58;
  static const int toNumeric = 59;
  static const int toStr = 60;
  static const int jump = 61; // target
  static const int jumpBack = 62; // target (counts fuel)
  static const int jumpIfFalse = 63; // target (pops)
  static const int jumpIfTrue = 64; // target (pops)
  static const int jumpIfFalseKeep = 65; // target (keeps if jumping, else pops)
  static const int jumpIfTrueKeep = 66;
  static const int jumpIfNotNullishKeep = 67;
  static const int jumpIfNullish = 68; // target (pops; for optional chaining)
  static const int jumpIfNotUndefinedKeep = 69;
  static const int pop = 70;
  static const int dup = 71;
  static const int dup2 = 72;
  static const int swap = 73;
  static const int rot3 = 74; // [a, b, c] -> [b, c, a]
  static const int newObject = 75;
  static const int newArray = 76; // count
  static const int initProp = 77; // k  [obj, v] -> obj
  static const int initElem = 78; // [obj, key, v] -> obj
  static const int arrayPush = 79;
  static const int arraySpread = 80;
  static const int closure = 81; // fnIndex
  static const int returnOp = 82; // mode: see [ReturnMode]
  static const int throwOp = 83;
  static const int tryBegin = 84; // catchTarget
  static const int tryEnd = 85;
  static const int forInInit = 86;
  static const int forInNext = 87; // exitTarget
  static const int forOfInit = 88;
  static const int forOfNext = 89; // exitTarget
  static const int await = 90;
  static const int jumpCmp = 91; // kind, target (pops two; see [CompareKind])
  static const int storeSpecial = 92; // kind, operand: see [SpecialStore]
  static const int incLocal = 93; // slot, delta (+1 or -1)
  static const int yieldValue = 94;
  static const int inc = 95; // [n] -> n + 1 (also for BigInt)
  static const int dec = 96; // [n] -> n - 1
  static const int resetCell = 97; // slot: forget a stale cell
  static const int tryBeginFinally = 98; // handlerTarget
  static const int iterClose = 99; // [iterator] -> [iterator], calls return()
  static const int loadSpecial = 100; // kind, operand: see [SpecialLoad]
  static const int ropeAdd = 101; // [left, length, right] -> left + right
  static const int misc = 102; // kind, operands: see [MiscOp]
  static const int loadLocal2 = 103; // slot, slot
  static const int jumpCmpLocal =
      104; // kind, local, local/int/constant, target
  static const int appendVar = 105; // [AppendTarget], index  [value] -> []
  static const int getPropFrom = 106; // mode, k, site (see [ReceiverMode])
  static const int loadLocalFlat = 107; // slot: a local `+=` may hold a rope in
  static const int getElemLocal = 108; // object slot, key slot  [] -> [value]
  static const int switchJump =
      109; // kind, count, operand, default, targets...  [value] -> []
  static const int binaryInt =
      110; // op, value  [a] -> a op value, for an integer literal operand
}

/// The [Op.switchJump] kinds: how a `switch` whose cases are all literals
/// finds the case to jump to without testing them one by one.
abstract final class SwitchKind {
  /// Integer cases: the operand is the smallest, and `count` targets follow
  /// for the values from it up, a value without a case jumping to default.
  static const int ints = 0;

  /// String cases: the operand is a constant list of `count` strings, and a
  /// target for each follows.
  static const int strings = 1;
}

/// The [Op.misc] kinds: operations too rare to deserve an opcode of their
/// own. They share one so the dispatch switch stays small.
abstract final class MiscOp {
  static const int typeofGlobal = 0; // k
  static const int deleteProp = 1; // k
  static const int deleteElem = 2;
  static const int newSpread = 3; // [fn, argsArray]
  static const int superCall = 4; // argc
  static const int superCallSpread = 5;
  static const int superGet = 6; // k
  static const int superGetMethod = 7; // k  -> [fn, this]
  static const int initAccessor = 8; // k, kind(1 getter, 2 setter)
  static const int initAccessorElem = 9; // kind
  static const int objectSpread = 10;
  static const int classCreate = 11; // ctorFnIndex, hasSuper
  static const int defineMethod = 12; // k, flags
  static const int defineMethodElem = 13; // flags  [class, key, fn] -> class
  static const int iterToArray = 14; // limit (-1 for all)
  static const int arraySliceFrom = 15; // n
  static const int objectRest = 16; // [obj, excludedArray] -> newObject
  static const int regex = 17; // k  (constant holds [pattern, flags])
  static const int throwConstAssign = 18; // k
  static const int templateObject = 19; // k
  static const int newTarget = 20;
  static const int declareGlobal = 21; // k
  static const int setProto = 22; // [obj, v] -> obj
  static const int loadHole = 23; // -> hole
  static const int markHoles = 24; // [array] -> [array], may contain holes

  /// A function's `arguments` object, made in its slot on first use.
  static const int argumentsObject = 25; // slot -> object
  static const int argumentsLength = 26; // slot -> length
  static const int argumentsAt = 27; // slot  [index] -> element
}

/// The [Op.jumpCmp] kinds: which comparison of the two values on top of the
/// stack, plus [jumpIfTrue] when the jump is taken for a true result instead
/// of a false one. [Op.jumpCmpLocal] reads its operands from locals instead.
abstract final class CompareKind {
  static const int lt = 0;
  static const int le = 1;
  static const int gt = 2;
  static const int ge = 3;
  static const int seq = 4;
  static const int sne = 5;
  static const int eq = 6;
  static const int ne = 7;
  static const int jumpIfTrue = 8;

  /// Added for [Op.jumpCmpLocal] when the right operand is an integer
  /// instead of a local slot.
  static const int immediate = 16;

  /// Added for [Op.jumpCmpLocal] when the right operand is a constant
  /// index: a string, a number, `null` or `undefined`.
  static const int constant = 32;

  /// Added for [Op.jumpCmpLocal] when the left operand is `typeof` the
  /// local rather than its value.
  static const int typeofLeft = 64;

  /// The comparison that gives the same result with its operands swapped.
  static int mirror(int compare) => switch (compare) {
    lt => gt,
    le => ge,
    gt => lt,
    ge => le,
    _ => compare,
  };

  /// The kind of the comparison [op], or -1 when [op] is not one.
  static int of(int op) => switch (op) {
    Op.lt => lt,
    Op.le => le,
    Op.gt => gt,
    Op.ge => ge,
    Op.seq => seq,
    Op.sne => sne,
    Op.eq => eq,
    Op.ne => ne,
    _ => -1,
  };
}

/// Where [Op.appendVar] keeps the variable it adds to.
abstract final class AppendTarget {
  /// A local slot.
  static const int local = 0;

  /// A local slot holding the cell of a captured variable.
  static const int cell = 1;

  /// An upvalue index.
  static const int upvalue = 2;
}

/// The operand of [Op.getPropFrom]: where the receiver is, and whether the
/// read is a method read that also pushes the receiver. The instruction is
/// always followed by the plain [Op.getProp] or [Op.getMethod] it replaces,
/// which runs when the cache misses.
abstract final class ReceiverMode {
  /// Added when the read is a [Op.getMethod] one.
  static const int method = 1;

  /// Where the receiver is, in the two bits above [method]: a local slot
  /// unless one of these is added. The slot or upvalue index is
  /// `mode >> shift`.
  static const int thisValue = 2;

  /// The value of the cell in a local slot, a captured variable.
  static const int cell = 4;

  /// The value of an upvalue.
  static const int upvalue = 6;

  /// The bits [thisValue], [cell] and [upvalue] occupy.
  static const int where = 6;

  static const int shift = 3;
}

/// What [Op.returnOp] returns, besides a local slot (`0` or more).
abstract final class ReturnMode {
  /// The value on top of the stack.
  static const int top = -1;
  static const int undefined = -2;
}

/// The [Op.loadSpecial] kinds: reads of a variable that may hold a string
/// built by `+=`. They share one opcode so the dispatch switch stays small.
abstract final class SpecialLoad {
  /// Push the plain string: local slot, cell slot, upvalue index.
  static const int flatLocal = 0;
  static const int flatCell = 1;
  static const int flatUpval = 2;

  /// Push the value as stored, then its rope length (`-1` for other values):
  /// local slot, cell slot, upvalue index, global name constant.
  static const int ropeLocal = 3;
  static const int ropeCell = 4;
  static const int ropeUpval = 5;
  static const int ropeGlobal = 6;

  /// `[value] -> [value, length]`: the rope length of the value on top.
  static const int ropeLength = 7;

  /// `[object] -> [held, length]` for `object.name += ...`, name constant.
  /// The length is `-2` when the object cannot keep a rope, which makes the
  /// append an ordinary add.
  static const int ropeProp = 8;

  /// `[object, key] -> [held, length]` for `object[key] += ...`.
  static const int ropeElem = 9;

  /// Push the cell itself, not its value, for a direct `eval`: local slot,
  /// upvalue index.
  static const int cellLocal = 10;
  static const int cellUpval = 11;

  /// Push the marker a variable holds before its declaration has run.
  static const int uninitialized = 12;

  /// From here the kind carries a variable's name and where it lives:
  /// `checkedBase + (nameConstant << 2) + where`, with the operand the slot.
  /// The read throws a `ReferenceError` when the variable is still
  /// uninitialized.
  static const int checkedBase = 16;
  static const int whereLocal = 0;
  static const int whereCell = 1;
  static const int whereUpval = 2;
}

/// The [Op.storeSpecial] kinds: stores of a string built by appending.
abstract final class SpecialStore {
  /// `[object, joined] -> []`, name constant.
  static const int prop = 0;

  /// `[object, key, joined] -> []`.
  static const int elem = 1;

  /// `[value] -> []` for `super.name = value`, name constant.
  static const int superProp = 2;

  /// `[value] -> []` for an assignment to a global in strict code, which
  /// must not create the variable: name constant.
  static const int strictGlobal = 3;

  /// From here the kind is `checkedBase + (nameConstant << 2) + where`, with
  /// the operand the slot, and the store throws a `ReferenceError` while the
  /// variable is still uninitialized. `where` is as in [SpecialLoad].
  static const int checkedBase = 16;
}

/// Flags of [Op.defineMethod].
abstract final class MethodFlags {
  static const int isStatic = 1;
  static const int getter = 2;
  static const int setter = 4;
  static const int field = 8;
  static const int staticBlock = 16;
}
