/// Bytecode operations. Code is a flat `Int32List`: an opcode followed by its
/// operands. Operands are constant-pool indices, local slots, jump targets
/// (absolute code positions) or counts.
///
/// Keep the count at 128 or fewer: past that the dispatch switch gains a
/// comparison level and every instruction slows by several percent. Fold rare
/// operations into one opcode with a kind operand instead.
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
  static const int typeofGlobal = 18; // k
  static const int loadThis = 19;
  static const int initThis = 20; // slot
  static const int initArguments = 21; // slot
  static const int loadCallee = 22;
  static const int getProp = 23; // k
  static const int setProp = 24; // k  [obj, value] -> value
  static const int getElem = 25;
  static const int setElem = 26; // [obj, key, value] -> value
  static const int deleteProp = 27; // k
  static const int deleteElem = 28;
  static const int getMethod = 29; // k  [obj] -> [fn, obj]
  static const int getMethodElem = 30; // [obj, key] -> [fn, obj]
  static const int call = 31; // argc  [fn, this, args...]
  static const int callSpread = 32; // [fn, this, argsArray]
  static const int newOp = 33; // argc  [fn, args...]
  static const int newSpread = 34; // [fn, argsArray]
  static const int superCall = 35; // argc
  static const int superCallSpread = 36;
  static const int superGet = 37; // k
  static const int superGetMethod = 38; // k  -> [fn, this]
  static const int add = 39;
  static const int sub = 40;
  static const int mul = 41;
  static const int div = 42;
  static const int mod = 43;
  static const int exp = 44;
  static const int eq = 45;
  static const int ne = 46;
  static const int seq = 47;
  static const int sne = 48;
  static const int lt = 49;
  static const int le = 50;
  static const int gt = 51;
  static const int ge = 52;
  static const int bitAnd = 53;
  static const int bitOr = 54;
  static const int bitXor = 55;
  static const int shl = 56;
  static const int shr = 57;
  static const int ushr = 58;
  static const int inOp = 59;
  static const int instanceOf = 60;
  static const int not = 61;
  static const int neg = 62;
  static const int pos = 63;
  static const int bitNot = 64;
  static const int typeOf = 65;
  static const int voidOp = 66;
  static const int toNumeric = 67;
  static const int toStr = 68;
  static const int jump = 69; // target
  static const int jumpBack = 70; // target (counts fuel)
  static const int jumpIfFalse = 71; // target (pops)
  static const int jumpIfTrue = 72; // target (pops)
  static const int jumpIfFalseKeep = 73; // target (keeps if jumping, else pops)
  static const int jumpIfTrueKeep = 74;
  static const int jumpIfNotNullishKeep = 75;
  static const int jumpIfNullish = 76; // target (pops; for optional chaining)
  static const int jumpIfNotUndefinedKeep = 77;
  static const int pop = 78;
  static const int dup = 79;
  static const int dup2 = 80;
  static const int swap = 81;
  static const int rot3 = 82; // [a, b, c] -> [b, c, a]
  static const int newObject = 83;
  static const int newArray = 84; // count
  static const int initProp = 85; // k  [obj, v] -> obj
  static const int initElem = 86; // [obj, key, v] -> obj
  static const int initAccessor = 87; // k, kind(1 getter, 2 setter)
  static const int initAccessorElem = 88; // kind
  static const int arrayPush = 89;
  static const int arraySpread = 90;
  static const int objectSpread = 91;
  static const int closure = 92; // fnIndex
  static const int classCreate = 93; // ctorFnIndex, hasSuper
  static const int defineMethod = 94; // k, flags
  static const int defineMethodElem = 95; // flags  [class, key, fn] -> class
  static const int defineField =
      96; // k  (stores into class field list: [class, fn] -> class)
  static const int returnOp = 97;
  static const int throwOp = 98;
  static const int tryBegin = 99; // catchTarget
  static const int tryEnd = 100;
  static const int forInInit = 101;
  static const int forInNext = 102; // exitTarget
  static const int forOfInit = 103;
  static const int forOfNext = 104; // exitTarget
  static const int iterToArray = 105; // limit (-1 for all)
  static const int arraySliceFrom = 106; // n
  static const int objectRest = 107; // [obj, excludedArray] -> newObject
  static const int regex = 108; // k  (constant holds [pattern, flags])
  static const int await = 109;
  static const int throwConstAssign = 110; // k
  static const int templateObject = 111; // k
  static const int jumpCmp = 112; // kind, target (pops two; see [CompareKind])
  static const int newTarget = 113;
  static const int storeSpecial = 114; // kind, operand: see [SpecialStore]
  static const int declareGlobal = 115; // k
  static const int incLocal = 116; // slot, delta (+1 or -1)
  static const int yieldValue = 117;
  static const int setProto = 118; // [obj, v] -> obj
  static const int inc = 119; // [n] -> n + 1 (also for BigInt)
  static const int dec = 120; // [n] -> n - 1
  static const int resetCell = 121; // slot: forget a stale cell
  static const int tryBeginFinally = 122; // handlerTarget
  static const int iterClose = 123; // [iterator] -> [iterator], calls return()
  static const int loadHole = 124; // -> hole
  static const int markHoles = 125; // [array] -> [array], may contain holes
  static const int loadSpecial = 126; // kind, operand: see [SpecialLoad]
  static const int ropeAdd = 127; // [left, length, right] -> left + right
}

/// The [Op.jumpCmp] kinds: which comparison of the two values on top of the
/// stack, plus [jumpIfTrue] when the jump is taken for a true result instead
/// of a false one.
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
