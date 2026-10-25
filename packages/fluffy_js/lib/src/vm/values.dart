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
class Accessor {
  Accessor({this.getter, this.setter});

  JsFunction? getter;
  JsFunction? setter;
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
  List<Object?> slots = _noSlots;

  static const List<Object?> _noSlots = <Object?>[];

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

  /// Moves the properties from the shape into a hash map, for objects that
  /// delete properties or keep too many to share a layout.
  void useDictionary() {
    final current = propShape;
    if (current.isDictionary) return;
    final map = <String, Object?>{};
    final list = slots;
    final keys = current.table.keys;
    for (var index = 0; index < current.count; index++) {
      map[keys[index]] = list[index];
    }
    (_extras ??= ObjectExtras()).dictionary = map;
    propShape = Shape.dictionary(current.kind);
    slots = _noSlots;
    _changed();
  }

  /// The own property as stored, or `null` when absent or stored as `null`.
  /// An [Accessor] stays one. Use [rawHas] to tell the two apart.
  Object? rawGet(String key) {
    final current = propShape;
    if (current.isDictionary) return _dictionary?[key];
    final index = current.indexOf(key);
    if (index < 0) return null;
    return slots[index];
  }

  bool rawHas(String key) {
    final current = propShape;
    if (current.isDictionary) return _dictionary?.containsKey(key) ?? false;
    return current.indexOf(key) >= 0;
  }

  void rawSet(String key, Object? value, {bool computed = false}) {
    final current = propShape;
    if (current.isDictionary) {
      final map = _dictionary;
      if (map == null) return;
      if (_flags & _isWatched != 0 &&
          (value is Accessor || !map.containsKey(key))) {
        Shape.epoch++;
      }
      map[key] = value;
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
      slots = List<Object?>.of(values);
      _changed();
      return true;
    }
    final keys = shape.table.keys;
    for (var index = 0; index < count; index++) {
      rawSet(keys[index], values[index]);
    }
    return true;
  }

  /// Removes the own property [key] and returns what it held.
  Object? rawRemove(String key) {
    final current = propShape;
    if (current.isDictionary) {
      _changed();
      return _dictionary?.remove(key);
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
    return _dictionary?.remove(key);
  }

  /// Every own key in insertion order, hidden and symbol keys included.
  Iterable<String> get rawKeys {
    final current = propShape;
    if (current.isDictionary) return _dictionary?.keys ?? const <String>[];
    return current.table.keys.take(current.count);
  }

  bool get hasNoRawProperties {
    final current = propShape;
    if (current.isDictionary) return _dictionary?.isEmpty ?? true;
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
  List<String> ownKeys() {
    final current = propShape;
    final List<String> ordered;
    if (current.isDictionary) {
      final map = _dictionary;
      if (map == null) return const [];
      ordered = _orderedKeys(map.keys);
    } else {
      if (current.count == 0) return const [];
      ordered = switch (current.needsFilter) {
        true => _orderedKeys(current.table.keys.take(current.count)),
        false => current.keyList(),
      };
    }
    final hidden = nonEnumerable;
    if (hidden == null) return ordered;
    return [
      for (final key in ordered)
        if (!hidden.contains(key)) key,
    ];
  }

  List<String> _orderedKeys(Iterable<String> keys) {
    var hasIndex = false;
    for (final key in keys) {
      if (isIndexKey(key)) {
        hasIndex = true;
        break;
      }
    }
    if (!hasIndex) {
      return keys.where((key) => !isHiddenKey(key)).toList();
    }
    final indices = <int>[];
    final names = <String>[];
    for (final key in keys) {
      if (isHiddenKey(key)) continue;
      if (isIndexKey(key)) {
        indices.add(int.parse(key));
      } else {
        names.add(key);
      }
    }
    indices.sort();
    return [for (final index in indices) '$index', ...names];
  }
}

/// The properties of an error that `for...in` and `Object.keys` skip. Shared
/// by every error: a change to one object's set copies it first.
const Set<String> errorHiddenKeys = {'message', 'stack', 'cause'};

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
      super(proto, Shape.array);

  /// An array over [list], which must be a `List<Object?>` the caller
  /// builds itself, so the narrowing check of the default constructor is
  /// skipped.
  JsArray.wide(JsObject? proto, this.list) : super(proto, Shape.array);

  static final Type _wideList = <Object?>[].runtimeType;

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
  String get className => 'Array';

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

/// The `arguments` object: array-like, iterable, and not an Array.
final class JsArguments extends JsArray {
  JsArguments(super.proto, super.items);

  /// Over [list], which the caller built and gives up.
  JsArguments.wide(super.proto, super.list) : super.wide();

  static const Set<String> _calleeOnly = {'callee'};

  /// `callee` is hidden from enumeration without a set of its own per
  /// object; one that changes its attributes keeps its own.
  @override
  Set<String>? get nonEnumerable => super.nonEnumerable ?? _calleeOnly;

  @override
  String get className => 'Arguments';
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
    Object? Function(Object? thisValue, Object? first, Object? second);

/// Signature of a built-in constructor, which also receives `new.target`.
typedef NativeConstruct =
    Object? Function(List<Object?> args, JsObject newTarget);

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
    prototype.nonEnumerable = {'constructor'};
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

/// The script ran out of its instruction budget.
final class FuelExhausted implements Exception {
  const FuelExhausted();

  @override
  String toString() => 'Script took too long';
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
