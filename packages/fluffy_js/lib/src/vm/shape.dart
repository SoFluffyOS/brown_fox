/// Which family of objects a [Shape] belongs to. Objects of different kinds
/// never share a shape, so a cached lookup that matched a shape also matched
/// how the object's class treats the key.
abstract final class ShapeKind {
  /// Ordinary objects: the own properties are exactly what the shape lists.
  static const int plain = 0;

  /// Arrays, which answer `length` and index keys themselves.
  static const int array = 1;

  /// Functions, which answer `name`, `length` and `prototype` themselves.
  static const int function = 2;

  /// Objects whose class answers any key itself (proxies, DOM collections,
  /// the global object). Lookups on them are never cached.
  static const int exotic = 3;
}

/// Whether [key] is an array index, which `ownKeys` lists first and in order.
bool isIndexKey(String key) {
  if (key.isEmpty || key.length > 9) return false;
  final first = key.codeUnitAt(0);
  if (first == 0x30) return key.length == 1;
  for (var index = 0; index < key.length; index++) {
    final unit = key.codeUnitAt(index);
    if (unit < 0x30 || unit > 0x39) return false;
  }
  return true;
}

/// Internal slots and symbol-keyed properties are not string keys.
bool isHiddenKey(String key) {
  if (key.isEmpty) return false;
  final first = key.codeUnitAt(0);
  if (first == 0) return true;
  return first == 0x40 && key.length > 1 && key.codeUnitAt(1) == 0x40;
}

/// [keys] as `ownKeys` lists them: index keys first in numeric order, then
/// the other string keys in insertion order, hidden keys left out.
List<String> orderedKeys(Iterable<String> keys) {
  var hasIndex = false;
  for (final key in keys) {
    if (isIndexKey(key)) {
      hasIndex = true;
      break;
    }
  }
  if (!hasIndex) {
    return [
      for (final key in keys)
        if (!isHiddenKey(key)) key,
    ];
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

/// The keys of a chain of shapes in the order they were added. A shape that
/// extends the newest end of the list shares it with its parent; one that
/// branches off earlier copies the part it needs.
final class ShapeTable {
  ShapeTable(this.keys);

  final List<String> keys;

  /// Key to position, built once a chain grows past [Shape.scanLimit].
  Map<String, int>? index;
}

/// The names and order of an object's own properties, shared by every object
/// built the same way. The values sit in the object's slot list, so reading a
/// property is a slot index once the shape is known.
class Shape {
  Shape._root(this.kind)
    : parent = null,
      key = null,
      count = 0,
      table = ShapeTable(<String>[]),
      needsFilter = false,
      isDictionary = false,
      isPending = false;

  Shape._child(Shape this.parent, String this.key, this.table, this.count)
    : kind = parent.kind,
      needsFilter = parent.needsFilter || isIndexKey(key) || isHiddenKey(key),
      isDictionary = false,
      isPending = false;

  /// A shape for an object that stores its properties in a hash map. It has
  /// no keys of its own and is never cached.
  Shape._dictionary(this.kind, {this.isPending = false})
    : parent = null,
      key = null,
      count = 0,
      table = ShapeTable(<String>[]),
      needsFilter = false,
      isDictionary = true;

  static final Shape plain = Shape._root(ShapeKind.plain);
  static final Shape array = Shape._root(ShapeKind.array);
  static final Shape function = Shape._root(ShapeKind.function);
  static final Shape exotic = Shape._root(ShapeKind.exotic);

  static final List<Shape> _dictionaries = [
    for (var kind = 0; kind < 4; kind++) Shape._dictionary(kind),
  ];

  static final List<Shape> _pending = [
    for (var kind = 0; kind < 4; kind++)
      Shape._dictionary(kind, isPending: true),
  ];

  static final List<Shape> _roots = [plain, array, function, exotic];

  /// A root of its own, so a test can fill it without touching the shared
  /// ones.
  static Shape detachedRoot(int kind) => Shape._root(kind);

  /// The shape of a hash-map object of [kind].
  static Shape dictionary(int kind) => _dictionaries[kind];

  /// The shape of an object of [kind] whose properties are filled in the
  /// first time anything reads, writes or lists them. It counts as a
  /// dictionary, so no cached lookup ever relies on it, and every
  /// dictionary path fills the object first.
  static Shape pending(int kind) => _pending[kind];

  /// The empty shape of [kind].
  static Shape root(int kind) => _roots[kind];

  /// Chains up to this many keys are searched by scanning.
  static const int scanLimit = 8;

  /// Most keys an object keeps in shape form; more become a hash map.
  static const int maxKeys = 128;

  /// The same for prototypes, which carry a whole API.
  static const int maxPrototypeKeys = 512;

  /// Most different keys one shape may be followed by.
  static const int maxTransitions = 4096;

  /// Most keys a script computed (`object[name] = ...`) that one shape may be
  /// followed by. Names from the program text are few; computed ones come
  /// from data and could otherwise give every object a shape of its own.
  static const int maxComputedTransitions = 64;

  /// Bumped whenever a prototype changes in a way that could make a cached
  /// inherited lookup or write wrong: a property added, removed or turned
  /// into an accessor, a prototype replaced. Caches remember the value they
  /// saw and take the slow path when it differs.
  static int epoch = 0;

  final Shape? parent;

  /// The key this shape added to its parent's.
  final String? key;

  /// How many properties an object of this shape has.
  final int count;

  final int kind;
  final ShapeTable table;

  /// Whether some key is an index or hidden, so `ownKeys` must sort or skip.
  final bool needsFilter;

  Shape? _firstChild;
  Map<String, Shape>? _otherChildren;
  int _transitions = 0;
  int _computedTransitions = 0;

  /// Whether the object keeps its properties in a hash map instead.
  final bool isDictionary;

  /// Whether the object's properties are still to be filled in; see
  /// [Shape.pending].
  final bool isPending;

  /// Position of [name] in the slot list, or -1.
  int indexOf(String name) {
    final keys = table.keys;
    final total = count;
    if (total <= scanLimit) {
      for (var index = 0; index < total; index++) {
        if (keys[index] == name) return index;
      }
      return -1;
    }
    final index = table.index ?? _buildIndex();
    final found = index[name];
    if (found == null || found >= total) return -1;
    return found;
  }

  Map<String, int> _buildIndex() {
    final built = <String, int>{};
    final keys = table.keys;
    for (var position = 0; position < keys.length; position++) {
      built[keys[position]] = position;
    }
    return table.index = built;
  }

  /// The keys in order, copied.
  List<String> keyList() => table.keys.sublist(0, count);

  List<String>? _enumerationKeys;

  /// The string keys of an object of this shape as `ownKeys` lists them,
  /// worked out once per shape. Shared, so it cannot be changed.
  List<String> get enumerationKeys =>
      _enumerationKeys ??= List<String>.unmodifiable(switch (needsFilter) {
        true => orderedKeys(table.keys.take(count)),
        false => table.keys.take(count),
      });

  /// The shape after adding [name], or `null` when this one should turn into
  /// a hash map instead: too many keys, or too many different successors.
  Shape? add(String name, int limit, {bool computed = false}) {
    final first = _firstChild;
    if (first != null && first.key == name) return first;
    final others = _otherChildren;
    if (others != null) {
      final known = others[name];
      if (known != null) return known;
    }
    if (count >= limit || _transitions >= maxTransitions) return null;
    if (computed && _computedTransitions >= maxComputedTransitions) return null;
    final ShapeTable next;
    if (table.keys.length == count) {
      next = table;
      table.keys.add(name);
      table.index?[name] = count;
    } else {
      next = ShapeTable(table.keys.sublist(0, count)..add(name));
    }
    final child = Shape._child(this, name, next, count + 1);
    _transitions++;
    if (computed) _computedTransitions++;
    if (first == null) {
      _firstChild = child;
    } else {
      (_otherChildren ??= <String, Shape>{})[name] = child;
    }
    return child;
  }
}
