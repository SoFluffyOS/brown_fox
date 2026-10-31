import 'package:fluffy_core/fluffy_core.dart' show PageLimits;
import 'package:fluffy_js/src/vm/function_template.dart';
import 'package:fluffy_js/src/vm/rope.dart';
import 'package:fluffy_js/src/vm/shape.dart';

export 'package:fluffy_js/src/vm/shape.dart' show Shape, ShapeKind, isIndexKey;

/// The `undefined` value. JavaScript `null` is Dart `null`.
final class JsUndefined {
  const JsUndefined._();

  @override
  String toString() => 'undefined';
}

const JsUndefined undefined = JsUndefined._();

/// What a `let`, `const` or class variable holds from the start of its scope
/// until its declaration runs. Code that reads such a variable before then
/// checks for it; no other code ever sees it.
final class Uninitialized {
  const Uninitialized._();

  @override
  String toString() => '<uninitialized>';
}

const Uninitialized uninitialized = Uninitialized._();

/// A symbol. Symbol-keyed properties are stored under its [key], a string
/// that starts with `@@` so it never clashes with a normal property name.
final class JsSymbol {
  const JsSymbol(this.description, this.key);

  final String? description;
  final String key;

  @override
  String toString() => 'Symbol(${description ?? ''})';
}

/// A heap box for a variable that an inner function captures.
final class Cell {
  Cell(this.value);

  Object? value;

  /// Whether a closure captured this cell before its `let`, `const` or class
  /// declaration ran, which then fills it instead of replacing it.
  bool pending = false;
}

/// A getter/setter pair stored as a property value.
///
/// No class extends it: a JIT tests a value against a class without
/// subclasses with one comparison, while a class with subclasses costs a
/// cache lookup for every value that is not one, and the interpreter loop
/// asks this of every property it reads.
final class Accessor {
  Accessor({this.getter, this.setter}) : rope = null;

  /// A [JsRope] stored as the value of an own property of a plain object,
  /// for `object.name += text` loops. It reads as an accessor, so every
  /// reader that already honours getters sees the flattened text through
  /// [getter] and the property read path stays free of rope checks. Only the
  /// append opcodes look inside; writes and redefinitions replace it.
  Accessor.rope(JsRope this.rope, JsFunction this.getter) : setter = null;

  JsFunction? getter;
  JsFunction? setter;

  /// The text a rope property holds, or `null` for a getter/setter pair.
  final JsRope? rope;

  /// Whether this is a getter/setter pair, not a rope property.
  bool get isPair => rope == null;
}

/// Rarely used per-object state, kept out of line so a plain object stays
/// small.
final class ObjectExtras {
  /// Own properties that are not writable (`defineProperty`).
  Set<String>? readOnly;

  /// Own properties that are not configurable (`defineProperty`).
  Set<String>? fixed;

  /// Own properties hidden from enumeration (`defineProperty`).
  Set<String>? nonEnumerable;

  /// The properties of an object that outgrew its shape, in insertion order.
  Map<String, Object?>? dictionary;

  /// The string keys of [dictionary] as `ownKeys` lists them, kept until a
  /// key is added or removed. Shared, so it cannot be changed.
  List<String>? enumerationKeys;

  /// What fills in the properties of an object whose shape is pending.
  PendingFill? pending;

  bool get isEmpty =>
      readOnly == null &&
      fixed == null &&
      nonEnumerable == null &&
      dictionary == null &&
      pending == null;
}

/// The own properties of one or more objects, put in the first time anything
/// reads, writes or lists the properties of any of them.
///
/// A page's script world defines thousands of built-in methods; most pages
/// call few of them. Prototypes and namespaces are made at once, so their
/// identity and prototype chains are fixed from the start, and their methods
/// are made when a script first looks at one of them. Every page still gets
/// objects of its own: nothing is shared between pages, so what one page
/// writes to a built-in no other page can see.
/// One thing a [PendingFill] does when it runs: define a property.
abstract base class FillStep {
  const FillStep();

  /// The property this step defines, when it defines one by name.
  String? get key => null;

  void run();
}

final class _CallStep extends FillStep {
  const _CallStep(this.fill);

  final void Function() fill;

  @override
  void run() => fill();
}

final class _WriteStep extends FillStep {
  const _WriteStep(this.object, this.key, this.value);

  final JsObject object;
  @override
  final String key;
  final Object? value;

  @override
  void run() => object.rawSet(key, value);
}

final class PendingFill {
  PendingFill._(FillStep step) : _steps = [step];

  static int _setting = 0;

  /// Whether a script world is being set up, during which built-in methods
  /// wait to be made and writes to waiting objects wait with them.
  static bool get isSetting => _setting > 0;

  /// Runs [body], which sets up a script world, with built-ins deferred.
  static void whileSetting(void Function() body) {
    _setting++;
    try {
      body();
    } finally {
      _setting--;
    }
  }

  /// Defers [step], which defines properties on [object], until the object
  /// is first touched. An object waiting already runs it after what it
  /// waits for; one in hash-map form runs it now.
  static void deferOne(JsObject object, FillStep step) {
    final current = object.propShape;
    if (current.isPending) {
      object._extras?.pending?._add(step);
      return;
    }
    if (current.isDictionary) {
      step.run();
      return;
    }
    object._hold(PendingFill._(step));
  }

  /// [deferOne] for [step] defining properties on several [objects], which
  /// are then filled together: touching one fills them all.
  static void defer(List<JsObject> objects, void Function() fill) {
    final step = _CallStep(fill);
    PendingFill? group;
    for (final object in objects) {
      final current = object.propShape;
      if (current.isPending) {
        final other = object._extras?.pending;
        if (other == null || identical(other, group)) continue;
        if (group == null) {
          group = other;
          continue;
        }
        group._absorb(other);
        continue;
      }
      if (current.isDictionary) {
        group?._steps?.add(step);
        group?.run();
        if (group == null) fill();
        return;
      }
    }
    final made = group ?? PendingFill._(step);
    if (group != null) made._steps?.add(step);
    for (final object in objects) {
      if (!object.propShape.isPending) object._hold(made);
    }
  }

  List<FillStep>? _steps;

  void _add(FillStep step) => _steps?.add(step);

  /// What [object] held under [key] before it began to wait, or [missing]
  /// when only filling it can tell. While a script world is set up, reading
  /// a constructor's `prototype` or a prototype's `constructor` then makes
  /// none of their methods. Once scripts run, the first read fills the
  /// object instead: a waiting object takes the slow path on every read and
  /// no cache remembers it.
  Object? peek(JsObject object, String key) {
    if (!isSetting) return missing;
    final steps = _steps ?? const <FillStep>[];
    // A step that defines [key] decides what it holds: only a plain write to
    // this object can be answered without running the steps.
    Object? written = missing;
    var defined = false;
    for (final step in steps) {
      if (step.key != key) continue;
      if (step is! _WriteStep || !identical(step.object, object)) {
        return missing;
      }
      written = step.value;
      defined = true;
    }
    if (defined) return written;
    return _heldValue(object, key);
  }

  Object? _heldValue(JsObject object, String key) {
    for (final (held, shape, slots) in _held) {
      if (!identical(held, object)) continue;
      final index = shape.indexOf(key);
      if (index >= 0) return slots[index];
    }
    return missing;
  }

  /// Each waiting object with the shape and slots it held.
  final List<(JsObject, Shape, List<Object?>)> _held = [];

  /// Runs the fill once: the objects take back what they held, then the
  /// steps define the rest, in the order they were deferred.
  void run() {
    final steps = _steps;
    if (steps == null) return;
    _steps = null;
    for (final (object, shape, slots) in _held) {
      object._restore(shape, slots);
    }
    _held.clear();
    for (final step in steps) {
      step.run();
    }
  }

  void _absorb(PendingFill other) {
    final steps = other._steps;
    if (steps == null) return;
    other._steps = null;
    _steps?.addAll(steps);
    for (final (object, _, _) in other._held) {
      object._extras?.pending = this;
    }
    _held.addAll(other._held);
    other._held.clear();
  }

  /// Defers a write of [key] made while setting up, after what [object]
  /// already waits for.
  void _deferWrite(JsObject object, String key, Object? value) {
    _add(_WriteStep(object, key, value));
  }
}

/// An ordinary object: a prototype and own properties. The names live in a
/// shared [Shape] and the values in [slots], so objects built the same way
/// cost one list each instead of a hash map.
class JsObject {
  JsObject([JsObject? proto, Shape? shape])
    : _proto = proto,
      propShape = shape ?? Shape.plain;

  JsObject? _proto;

  /// The object this one inherits from.
  JsObject? get proto => _proto;

  set proto(JsObject? value) {
    _proto = value;
    _changed();
  }

  /// The names and order of the own properties.
  Shape propShape;

  /// The values of the own properties by position in [propShape]; longer than the
  /// shape needs when there is room to grow. Unused for hash-map objects.
  /// Always a fixed-length list, so compiled code indexes it directly
  /// instead of testing which kind of list it holds.
  List<Object?> slots = _noSlots;

  static final List<Object?> _noSlots = List<Object?>.filled(0, null);

  static const int _notExtensible = 1;
  static const int _isFrozen = 2;
  static const int _isSealed = 4;
  static const int _hidesFromEnumeration = 8;
  static const int _isWatched = 16;

  int _flags = 0;
  ObjectExtras? _extras;

  /// Marks this object as something cached lookups depend on, so changing it
  /// invalidates them. Done for every object on the prototype chain of a
  /// cached access.
  void watch() {
    _flags |= _isWatched;
  }

  void _changed() {
    if (_flags & _isWatched != 0) Shape.epoch++;
  }

  /// Whether writes to existing properties may skip the checks for frozen
  /// objects and read-only properties: false when the object is frozen,
  /// sealed or closed to new properties, or keeps attribute sets.
  bool get isLocked =>
      _flags & (_notExtensible | _isFrozen) != 0 || _extras != null;

  bool get extensible => _flags & _notExtensible == 0;

  set extensible(bool value) {
    _setFlag(_notExtensible, !value);
    _changed();
  }

  bool get frozen => _flags & _isFrozen != 0;

  set frozen(bool value) {
    _setFlag(_isFrozen, value);
    _changed();
  }

  /// Set by `Object.seal`: properties cannot be deleted.
  bool get sealed => _flags & _isSealed != 0;

  set sealed(bool value) {
    _setFlag(_isSealed, value);
    _changed();
  }

  /// Built-in and class prototypes: their methods are not enumerated by
  /// `for...in`.
  bool get hidesFromEnumeration => _flags & _hidesFromEnumeration != 0;

  set hidesFromEnumeration(bool value) =>
      _setFlag(_hidesFromEnumeration, value);

  void _setFlag(int bit, bool on) {
    _flags = switch (on) {
      true => _flags | bit,
      false => _flags & ~bit,
    };
  }

  /// Own properties that are not writable (`defineProperty`).
  Set<String>? get readOnly => _extras?.readOnly;

  set readOnly(Set<String>? value) {
    (_extras ??= ObjectExtras()).readOnly = value;
    _changed();
  }

  /// Own properties that are not configurable (`defineProperty`).
  Set<String>? get fixed => _extras?.fixed;

  set fixed(Set<String>? value) {
    (_extras ??= ObjectExtras()).fixed = value;
    _changed();
  }

  /// Own properties hidden from enumeration (`defineProperty`).
  Set<String>? get nonEnumerable => _extras?.nonEnumerable;

  set nonEnumerable(Set<String>? value) {
    (_extras ??= ObjectExtras()).nonEnumerable = value;
  }

  /// The own properties of a hash-map object, or `null` in shape form.
  Map<String, Object?>? get _dictionary => _extras?.dictionary;

  /// Whether this object's properties are still to be filled in.
  bool get isPendingFill => propShape.isPending;

  /// Fills in the properties of a pending object now.
  void fillPending() => _extras?.pending?.run();

  // The paths below run only for an object whose shape is pending (or a
  // dictionary without its map); they stay out of line so the hot property
  // operations above stay small enough to inline.

  @pragma('vm:never-inline')
  void _fillThenUseDictionary() {
    fillPending();
    if (!propShape.isPending) useDictionary();
  }

  /// What a read of [key] sees from a pending object: a property it held
  /// before waiting, or [missing] once it is filled and should be read again.
  @pragma('vm:never-inline')
  Object? _pendingPeek(String key) {
    final pending = _extras?.pending;
    if (pending == null) {
      if (propShape.isPending) propShape = Shape.root(propShape.kind);
      return missing;
    }
    final held = pending.peek(this, key);
    if (held != null && !identical(held, missing)) return held;
    pending.run();
    return missing;
  }

  @pragma('vm:never-inline')
  Object? _pendingGet(String key) {
    if (!propShape.isPending) return null;
    final held = _pendingPeek(key);
    if (!identical(held, missing)) return held;
    return rawGet(key);
  }

  @pragma('vm:never-inline')
  bool _pendingHas(String key) {
    if (!propShape.isPending) return false;
    final held = _pendingPeek(key);
    if (!identical(held, missing)) return true;
    return rawHas(key);
  }

  @pragma('vm:never-inline')
  void _pendingSet(String key, Object? value, bool computed) {
    if (!propShape.isPending) return;
    final pending = _extras?.pending;
    if (pending != null && PendingFill.isSetting) {
      pending._deferWrite(this, key, value);
      return;
    }
    fillPending();
    rawSet(key, value, computed: computed);
  }

  @pragma('vm:never-inline')
  Object? _pendingRemove(String key) {
    if (!propShape.isPending) return null;
    fillPending();
    return rawRemove(key);
  }

  @pragma('vm:never-inline')
  Iterable<String> _pendingKeys() {
    if (!propShape.isPending) return const <String>[];
    fillPending();
    return rawKeys;
  }

  @pragma('vm:never-inline')
  bool _pendingIsEmpty() {
    if (!propShape.isPending) return true;
    fillPending();
    return hasNoRawProperties;
  }

  @pragma('vm:never-inline')
  List<String> _pendingOwnKeys() {
    if (!propShape.isPending) return const [];
    fillPending();
    return ownKeys();
  }

  void _hold(PendingFill pending) {
    pending._held.add((this, propShape, slots));
    propShape = Shape.pending(propShape.kind);
    slots = _noSlots;
    (_extras ??= ObjectExtras()).pending = pending;
  }

  void _restore(Shape shape, List<Object?> held) {
    propShape = shape;
    slots = held;
    final extras = _extras;
    if (extras != null) {
      extras.pending = null;
      if (extras.isEmpty) _extras = null;
    }
    _changed();
  }

  /// Moves the properties from the shape into a hash map, for objects that
  /// delete properties or keep too many to share a layout.
  void useDictionary() {
    final current = propShape;
    if (current.isDictionary) {
      if (current.isPending) _fillThenUseDictionary();
      return;
    }
    final map = <String, Object?>{};
    final list = slots;
    final keys = current.table.keys;
    for (var index = 0; index < current.count; index++) {
      map[keys[index]] = list[index];
    }
    final extras = _extras ??= ObjectExtras();
    extras.dictionary = map;
    extras.enumerationKeys = null;
    propShape = Shape.dictionary(current.kind);
    slots = _noSlots;
    _changed();
  }

  /// The own property as stored, or `null` when absent or stored as `null`.
  /// An [Accessor] stays one. Use [rawHas] to tell the two apart.
  Object? rawGet(String key) {
    final current = propShape;
    if (current.isDictionary) {
      final map = _dictionary;
      if (map == null) return _pendingGet(key);
      return map[key];
    }
    final index = current.indexOf(key);
    if (index < 0) return null;
    return slots[index];
  }

  bool rawHas(String key) {
    final current = propShape;
    if (current.isDictionary) {
      final map = _dictionary;
      if (map == null) return _pendingHas(key);
      return map.containsKey(key);
    }
    return current.indexOf(key) >= 0;
  }

  void rawSet(String key, Object? value, {bool computed = false}) {
    final current = propShape;
    if (current.isDictionary) {
      final map = _dictionary;
      if (map == null) {
        _pendingSet(key, value, computed);
        return;
      }
      if (_flags & _isWatched != 0 &&
          (value is Accessor || !map.containsKey(key))) {
        Shape.epoch++;
      }
      final before = map.length;
      map[key] = value;
      if (map.length != before) _extras?.enumerationKeys = null;
      return;
    }
    final index = current.indexOf(key);
    if (index >= 0) {
      if (value is Accessor) _changed();
      slots[index] = value;
      return;
    }
    _addProperty(current, key, value, computed);
  }

  void _addProperty(Shape current, String key, Object? value, bool computed) {
    final limit = switch (hidesFromEnumeration) {
      true => Shape.maxPrototypeKeys,
      false => Shape.maxKeys,
    };
    final next = current.add(key, limit, computed: computed);
    if (next == null) {
      useDictionary();
      _dictionary?[key] = value;
      _extras?.enumerationKeys = null;
      return;
    }
    appendSlot(next, value);
  }

  /// Adds the property that takes [propShape] to [next], holding [value]. The
  /// caller has checked that [next] is the shape after one more property.
  void appendSlot(Shape next, Object? value) {
    final position = propShape.count;
    var list = slots;
    if (position == list.length) {
      final grown = List<Object?>.filled(switch (position) {
        0 => 4,
        _ => position * 2,
      }, null);
      for (var index = 0; index < position; index++) {
        grown[index] = list[index];
      }
      list = grown;
      slots = grown;
    }
    list[position] = value;
    propShape = next;
    _changed();
  }

  /// Copies the own properties of an ordinary [source] whose values are plain
  /// data, as object spread does. Returns false, copying nothing, for any
  /// other source. An empty object takes the shape of [source] outright.
  bool copyDataProperties(JsObject source) {
    if (source.runtimeType != JsObject || source._extras != null) return false;
    final shape = source.propShape;
    if (shape.isDictionary || shape.needsFilter) return false;
    if (shape.kind != ShapeKind.plain) return false;
    final values = source.slots;
    final count = shape.count;
    for (var index = 0; index < count; index++) {
      final value = values[index];
      if (value is Accessor || value is JsRope) return false;
    }
    final own = propShape;
    final isEmpty =
        own.count == 0 && !own.isDictionary && own.kind == shape.kind;
    if (isEmpty && _extras == null) {
      if (count == 0) return true;
      propShape = shape;
      slots = List<Object?>.of(values, growable: false);
      _changed();
      return true;
    }
    final keys = shape.table.keys;
    for (var index = 0; index < count; index++) {
      rawSet(keys[index], values[index]);
    }
    return true;
  }

  /// How many times a property of any object was removed. A `for...in`
  /// loop that saw no removal since it listed its keys knows each one is
  /// still there.
  static int removals = 0;

  /// Removes the own property [key] and returns what it held.
  Object? rawRemove(String key) {
    removals++;
    final current = propShape;
    if (current.isDictionary) {
      final map = _dictionary;
      if (map == null) return _pendingRemove(key);
      _changed();
      _extras?.enumerationKeys = null;
      return map.remove(key);
    }
    final index = current.indexOf(key);
    if (index < 0) return null;
    final list = slots;
    final held = list[index];
    final previous = current.parent;
    if (previous != null && index == current.count - 1) {
      // Taking back the newest property keeps the shared layout.
      list[index] = null;
      propShape = previous;
      _changed();
      return held;
    }
    useDictionary();
    _extras?.enumerationKeys = null;
    return _dictionary?.remove(key);
  }

  /// Every own key in insertion order, hidden and symbol keys included.
  Iterable<String> get rawKeys {
    final current = propShape;
    if (current.isDictionary) return _dictionary?.keys ?? _pendingKeys();
    return current.table.keys.take(current.count);
  }

  bool get hasNoRawProperties {
    final current = propShape;
    if (current.isDictionary) return _dictionary?.isEmpty ?? _pendingIsEmpty();
    return current.count == 0;
  }

  /// What `Object.prototype.toString` reports.
  String get className => 'Object';

  /// The own property [key], or `null`; use [hasOwn] to tell a stored `null`
  /// from a missing property.
  Object? getOwn(String key) => rawGet(key);

  /// The own property as stored: an [Accessor] stays one. Only the global
  /// object stores values in something else.
  Object? rawOwn(String key) => rawGet(key);

  bool hasOwn(String key) => rawHas(key);

  /// Finds [key] on this object or its prototypes. Returns [_missing] when
  /// absent so a stored `null` is distinguishable.
  Object? lookup(String key) {
    JsObject? cursor = this;
    while (cursor != null) {
      final current = cursor.propShape;
      if (current.isDictionary) {
        final map = cursor._dictionary;
        if (map != null) {
          final value = map[key];
          if (value != null || map.containsKey(key)) return value;
        } else if (current.isPending) {
          final held = cursor._pendingPeek(key);
          if (!identical(held, missing)) return held;
          continue;
        }
      } else if (current.count > 0) {
        final index = current.indexOf(key);
        if (index >= 0) return cursor.slots[index];
      }
      cursor = cursor.proto;
    }
    return missing;
  }

  void put(String key, Object? value) => rawSet(key, value);

  /// [put] for a key the script computed or read from data. Ordinary objects
  /// then limit how many layouts such keys can create; classes that answer
  /// writes themselves just [put].
  void putComputed(String key, Object? value) {
    if (propShape.kind != ShapeKind.plain) {
      put(key, value);
      return;
    }
    rawSet(key, value, computed: true);
  }

  /// Whether [key] is a property of this object or its prototypes, which
  /// `in` asks. Proxies answer it from their `has` trap.
  bool has(String key) => !identical(lookup(key), missing);

  bool delete(String key) {
    if (frozen || sealed) return !hasOwn(key);
    final locked = fixed;
    if (locked != null && locked.contains(key)) return false;
    rawRemove(key);
    return true;
  }

  /// Own enumerable string keys in insertion order, integer keys first.
  /// The list may be shared and cannot be changed.
  List<String> ownKeys() {
    final current = propShape;
    final List<String> ordered;
    if (current.isDictionary) {
      final extras = _extras;
      final map = extras?.dictionary;
      if (extras == null || map == null) return _pendingOwnKeys();
      ordered = extras.enumerationKeys ??= List<String>.unmodifiable(
        orderedKeys(map.keys),
      );
    } else {
      if (current.count == 0) return const [];
      ordered = current.enumerationKeys;
    }
    final hidden = nonEnumerable;
    if (hidden == null) return ordered;
    return [
      for (final key in ordered)
        if (!hidden.contains(key)) key,
    ];
  }
}

/// The properties of an error that `for...in` and `Object.keys` skip. Shared
/// by every error: a change to one object's set copies it first.
const Set<String> errorHiddenKeys = {'message', 'stack', 'cause'};

/// The hidden `prototype` of a constructor, shared the same way.
const Set<String> prototypeHiddenKeys = {'prototype'};

/// The hidden `constructor` of a prototype, shared the same way.
const Set<String> constructorHiddenKeys = {'constructor'};

/// Marker for "no such property" in [JsObject.lookup].
final Object missing = Object();

/// A dense array.
/// What an empty slot of a sparse array holds, as in `[1, , 3]` or
/// `new Array(3)`. It never escapes to scripts: reads see `undefined`.
const Object hole = _Hole();

final class _Hole {
  const _Hole();

  @override
  String toString() => '<empty>';
}

final class JsArray extends JsObject {
  JsArray(JsObject? proto, [List<Object?>? items])
    : list = switch (items) {
        null => <Object?>[],
        // A list typed more narrowly (a `List<String>`) would reject the
        // values a script later pushes, so it is copied into a wide one.
        // Asking a list for its type costs more than copying a short one.
        _ when items.length > 64 && items.runtimeType == _wideList => items,
        _ => List<Object?>.of(items),
      },
      isArguments = false,
      super(proto, Shape.array);

  /// An array over [list], which must be a `List<Object?>` the caller
  /// builds itself, so the narrowing check of the default constructor is
  /// skipped.
  JsArray.wide(JsObject? proto, this.list)
    : isArguments = false,
      super(proto, Shape.array);

  /// The `arguments` object over [list], which the caller built and gives
  /// up: array-like and iterable, but not an Array. It is a flag rather than
  /// a subclass, so a JIT tests a value for an array with one comparison.
  JsArray.arguments(JsObject? proto, this.list)
    : isArguments = true,
      super(proto, Shape.array);

  /// Whether this is a function's `arguments` object.
  final bool isArguments;

  static const Set<String> _calleeOnly = {'callee'};

  static final Type _wideList = <Object?>[].runtimeType;

  /// The most elements an array holds; `new Array(n)` and a write past the
  /// end fill every slot before it, so what goes past this is refused.
  static int maxLength = PageLimits.arrayLength;

  static const ScriptLimit _tooLong = ScriptLimit(
    'RangeError',
    'Invalid array length',
  );

  final List<Object?> list;

  /// Whether [list] may contain [hole]s. Fast paths skip the checks when not.
  bool hasHoles = false;

  /// The elements as scripts see them: holes read as `undefined`.
  List<Object?> get values {
    if (!hasHoles) return list;
    return [
      for (final item in list)
        if (identical(item, hole)) undefined else item,
    ];
  }

  @override
  String get className => switch (isArguments) {
    true => 'Arguments',
    false => 'Array',
  };

  /// `callee` of an `arguments` object is hidden from enumeration without a
  /// set of its own per object; one that changes its attributes keeps its
  /// own.
  @override
  Set<String>? get nonEnumerable => switch (isArguments) {
    true => super.nonEnumerable ?? _calleeOnly,
    false => super.nonEnumerable,
  };

  @override
  Object? lookup(String key) {
    final index = _arrayIndex(key);
    if (index >= 0) {
      if (index < list.length) {
        final item = list[index];
        if (identical(item, hole)) return missing;
        return item;
      }
      return missing;
    }
    if (key == 'length') return list.length;
    return super.lookup(key);
  }

  @override
  void put(String key, Object? value) {
    final index = _arrayIndex(key);
    if (index >= 0) {
      setIndex(index, value);
      return;
    }
    if (key == 'length') {
      resize(switch (value) {
        final num number => number.toInt(),
        _ => 0,
      });
      return;
    }
    super.put(key, value);
  }

  @override
  bool delete(String key) {
    final index = _arrayIndex(key);
    if (index >= 0 && index < list.length) {
      if (frozen || sealed) return false;
      list[index] = hole;
      hasHoles = true;
      return true;
    }
    return super.delete(key);
  }

  @override
  bool hasOwn(String key) {
    final index = _arrayIndex(key);
    if (index >= 0) {
      return index < list.length && !identical(list[index], hole);
    }
    return key == 'length' || super.hasOwn(key);
  }

  void setIndex(int index, Object? value) {
    if (index < list.length) {
      list[index] = value;
      return;
    }
    if (index >= maxLength) throw _tooLong;
    if (list.length < index) hasHoles = true;
    while (list.length < index) {
      list.add(hole);
    }
    list.add(value);
  }

  void resize(int length) {
    if (length < list.length) {
      list.removeRange(length, list.length);
      return;
    }
    if (length > maxLength) throw _tooLong;
    if (length > list.length) hasHoles = true;
    while (list.length < length) {
      list.add(hole);
    }
  }

  static int _arrayIndex(String key) {
    if (key.isEmpty || key.length > 9) return -1;
    final first = key.codeUnitAt(0);
    if (first < 0x30 || first > 0x39) return -1;
    if (first == 0x30 && key.length > 1) return -1;
    var value = 0;
    for (var index = 0; index < key.length; index++) {
      final unit = key.codeUnitAt(index);
      if (unit < 0x30 || unit > 0x39) return -1;
      value = value * 10 + (unit - 0x30);
    }
    return value;
  }

  @override
  List<String> ownKeys() => [
    for (var index = 0; index < list.length; index++)
      if (!identical(list[index], hole)) '$index',
    ...super.ownKeys(),
  ];
}

/// Anything callable.
abstract class JsFunction extends JsObject {
  JsFunction(JsObject? proto) : super(proto, Shape.function);

  /// Declared parameter count, reported as `length`.
  int get arity => 0;

  @override
  Object? lookup(String key) {
    final own = rawGet(key);
    if (own != null || rawHas(key)) return own;
    switch (key) {
      case 'name':
        return name;
      case 'length':
        return arity;
      case 'prototype':
        final created = createPrototype();
        if (created != null) {
          put('prototype', created);
          nonEnumerable = {...?nonEnumerable, 'prototype'};
          return created;
        }
    }
    return super.lookup(key);
  }

  /// The lazily created `prototype` object of an ordinary function.
  JsObject? createPrototype() => null;

  /// Whether a `prototype` property exists even before it is first read.
  bool get hasLazyPrototype => false;

  @override
  bool hasOwn(String key) {
    if (key == 'name' || key == 'length') return true;
    if (key == 'prototype' && hasLazyPrototype) return true;
    return super.hasOwn(key);
  }

  String get name;

  @override
  String get className => 'Function';

  /// Whether `new` may call this function.
  bool get isConstructor => true;
}

/// Signature of a built-in function.
typedef NativeCall = Object? Function(Object? thisValue, List<Object?> args);

/// A built-in called with one argument; skips building the argument list.
typedef NativeCall1 = Object? Function(Object? thisValue, Object? first);

/// A built-in called with two arguments; skips building the argument list.
typedef NativeCall2 =
    Object? Function(
      Object? thisValue,
      Object? first,
      Object? second,
    );

/// Signature of a built-in constructor, which also receives `new.target`.
typedef NativeConstruct =
    Object? Function(
      List<Object?> args,
      JsObject newTarget,
    );

class NativeFunction extends JsFunction {
  NativeFunction(
    super.proto,
    this.name,
    this.call, {
    this.arity = 0,
    this.construct,
    this.call1,
    this.call2,
  });

  @override
  final String name;
  final NativeCall call;

  /// Does what [call] does for exactly one argument, when the built-in has a
  /// form that needs no argument list.
  final NativeCall1? call1;

  /// The same for exactly two arguments.
  final NativeCall2? call2;

  /// A [LoopKind] when the interpreter can run this built-in's callbacks in
  /// its own loop, `0` otherwise.
  int loopKind = 0;

  @override
  final int arity;
  final NativeConstruct? construct;

  @override
  bool get isConstructor => construct != null;
}

/// The getter or setter of a built-in accessor. Its name, `get x` or
/// `set x`, is made when something reads it, which is seldom, rather than
/// for each of the hundreds of accessors a page's first touch of an
/// interface defines.
final class AccessorNative extends NativeFunction {
  AccessorNative(
    JsObject? proto,
    this.prefix,
    this.property,
    NativeCall call, {
    super.arity,
  }) : super(proto, '', call);

  /// `get ` or `set `.
  final String prefix;

  /// The property the accessor is for.
  final String property;

  @override
  String get name => '$prefix$property';
}

final class BoundFunction extends JsFunction {
  BoundFunction(super.proto, this.target, this.boundThis, this.boundArgs);

  final JsFunction target;
  final Object? boundThis;
  final List<Object?> boundArgs;

  @override
  String get name => 'bound ${target.name}';
}

/// A function written in JavaScript: a template plus the cells it captured.
final class JsClosure extends JsFunction {
  JsClosure(super.proto, this.template, this.upvalues);

  /// The upvalues of a closure that captures nothing. Every upvalue list is
  /// a fixed-length one like it, so reading an upvalue meets one list class.
  static final List<Cell> noUpvalues = List<Cell>.empty();

  final FunctionTemplate template;
  final List<Cell> upvalues;

  /// The object `super` looks up from, for methods.
  JsObject? home;

  /// Runs instance field initializers, for class constructors.
  List<(String, JsClosure?)>? fields;

  /// Whether this is a derived class constructor.
  bool isDerived = false;

  /// The parent class constructor.
  JsFunction? parentClass;

  @override
  String get name => template.name;

  @override
  int get arity => template.length;

  @override
  bool get hasLazyPrototype =>
      template.isGenerator ||
      (isConstructor && template.kind != FunctionKindCode.constructor);

  @override
  JsObject? createPrototype() {
    if (template.isGenerator) {
      // The objects a generator function makes inherit from this one, which
      // inherits from %GeneratorPrototype%; it has no `constructor`.
      final parent = proto?.lookup('prototype');
      return JsObject(switch (parent) {
        final JsObject found => found,
        _ => null,
      })..hidesFromEnumeration = true;
    }
    if (!isConstructor || template.kind == FunctionKindCode.constructor) {
      return null;
    }
    final prototype = JsObject(proto?.proto);
    prototype.put('constructor', this);
    prototype.nonEnumerable = constructorHiddenKeys;
    return prototype;
  }

  @override
  bool get isConstructor => switch (template.kind) {
    FunctionKindCode.normal ||
    FunctionKindCode.constructor => !template.isAsync && !template.isGenerator,
    _ => false,
  };
}

/// A thrown JavaScript value travelling through Dart frames.
final class JsThrow implements Exception {
  JsThrow(this.value);

  final Object? value;

  @override
  String toString() => 'JsThrow($value)';
}

/// A built-in refused a size or spent the allocation a task may make; the
/// interpreter hands the script the error of [type] with [message], as the
/// engine does when a built-in throws a Dart `RangeError`.
final class ScriptLimit implements Exception {
  const ScriptLimit(this.type, this.message);

  final String type;
  final String message;

  @override
  String toString() => '$type: $message';
}

/// The script ran out of its instruction budget.
final class FuelExhausted implements Exception {
  const FuelExhausted();

  @override
  String toString() => 'Script took too long';
}

/// What stops a run of script whose time slice ran out, at a point where
/// every frame it holds is the interpreter's own, so it can carry on from
/// there later; only the interpreter raises and catches it.
final class ScriptSuspended implements Exception {
  const ScriptSuspended();

  @override
  String toString() => 'Script suspended';
}

/// An error object: `Error` and its subclasses.
final class JsErrorObject extends JsObject {
  JsErrorObject(super.proto);

  @override
  String get className => 'Error';
}

/// Boxed primitive wrappers and other host objects use this to carry data.
final class JsHostObject extends JsObject {
  JsHostObject(super.proto, this.data, {this.kind = 'Object'}) {
    propShape = Shape.exotic;
  }

  final Object? data;
  final String kind;

  @override
  String get className => kind;

  /// The index [key] names inside a boxed string, or -1.
  int _stringIndex(String text, String key) {
    final index = JsArray._arrayIndex(key);
    if (index >= 0 && index < text.length) return index;
    return -1;
  }

  @override
  Object? lookup(String key) {
    final text = data;
    if (text is String) {
      if (key == 'length') return text.length;
      final index = _stringIndex(text, key);
      if (index >= 0) return text[index];
    }
    return super.lookup(key);
  }

  @override
  bool hasOwn(String key) {
    final text = data;
    if (text is String && (key == 'length' || _stringIndex(text, key) >= 0)) {
      return true;
    }
    return super.hasOwn(key);
  }

  @override
  List<String> ownKeys() {
    final text = data;
    if (text is! String) return super.ownKeys();
    return [
      for (var index = 0; index < text.length; index++) '$index',
      ...super.ownKeys(),
    ];
  }
}

final class JsRegExp extends JsObject {
  JsRegExp(super.proto, this.source, this.flags, this.regExp);

  final String source;
  final String flags;
  final RegExp regExp;

  bool get isGlobal => flags.contains('g');

  bool get isSticky => flags.contains('y');

  @override
  String get className => 'RegExp';
}

final class JsMap extends JsObject {
  JsMap(super.proto);

  final Map<Object?, Object?> entries = {};

  /// Bumped when script sets a key, for iterators that must notice new keys.
  int additions = 0;

  @override
  String get className => 'Map';
}

final class JsSet extends JsObject {
  JsSet(super.proto);

  final Set<Object?> items = {};

  /// Bumped when script adds a value, for iterators that must notice new ones.
  int additions = 0;

  @override
  String get className => 'Set';
}

final class JsDate extends JsObject {
  JsDate(super.proto, this.millis);

  double millis;

  @override
  String get className => 'Date';
}
