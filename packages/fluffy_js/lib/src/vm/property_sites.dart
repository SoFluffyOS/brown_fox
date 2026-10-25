part of 'interpreter.dart';

/// Whether the class behind [kind] answers [key] itself instead of through
/// the shape, which makes a cached slot for it wrong.
bool _classAnswers(int kind, String key) => switch (kind) {
  ShapeKind.plain => false,
  ShapeKind.array => key == 'length' || isIndexKey(key),
  ShapeKind.function => key == 'name' || key == 'length' || key == 'prototype',
  _ => true,
};

/// The slow paths of property reads and writes at a site with a cache: they
/// do the ordinary operation and then remember what they learned.
extension PropertySites on Interpreter {
  /// `target.key` at a site; the cache was tried and did not apply.
  Object? readSite(
    Object? target,
    String key,
    List<PropertyCache?> caches,
    int index,
  ) {
    // Remembered before the read, so a getter that reads the same site again
    // finds the cache and runs in a frame instead of nesting on the Dart
    // stack.
    if (target is JsObject) {
      _rememberRead(target, key, caches, index);
    } else if (target is String && _stringProtoAnswers(key)) {
      // A string's methods live on `String.prototype`, whose shape the
      // cache checks in place of the string's.
      _rememberRead(stringProto, key, caches, index);
    }
    return getProp(target, key);
  }

  /// Whether `String.prototype` answers [key] for a string, which answers
  /// `length` and its indices itself.
  bool _stringProtoAnswers(String key) {
    if (key.isEmpty || key == 'length') return false;
    final first = key.codeUnitAt(0);
    return first < 0x30 || first > 0x39;
  }

  /// What reading an accessor [found] on [target] yields.
  Object? readAccessor(Accessor found, Object? target) {
    final getter = found.getter;
    if (getter == null) return undefined;
    return callFunction(getter, target, const []);
  }

  void _rememberRead(
    JsObject target,
    String key,
    List<PropertyCache?> caches,
    int index,
  ) {
    final existing = caches[index];
    if (existing != null && existing.isMegamorphic) return;
    final shape = target.propShape;
    if (shape.isDictionary || _classAnswers(shape.kind, key)) return;
    final own = shape.indexOf(key);
    final cache = existing ?? (caches[index] = PropertyCache());
    if (own >= 0) {
      cache.entryFor(shape, null, own: true)?.rememberOwn(shape, own);
      return;
    }
    final first = target.proto;
    JsObject? cursor = first;
    while (cursor != null) {
      final current = cursor.propShape;
      if (_classAnswers(current.kind, key)) return;
      if (current.isDictionary) {
        if (cursor.rawHas(key)) return;
      } else {
        final found = current.indexOf(key);
        if (found >= 0 && first != null) {
          _watchChain(first, cursor);
          cache
              .entryFor(shape, first, own: false)
              ?.rememberInherited(shape, first, cursor, found);
          return;
        }
      }
      cursor = cursor.proto;
    }
  }

  /// Makes every object from [first] to [last] on a prototype chain tell the
  /// caches when it changes.
  void _watchChain(JsObject first, JsObject last) {
    JsObject? cursor = first;
    while (cursor != null) {
      cursor.watch();
      if (identical(cursor, last)) return;
      cursor = cursor.proto;
    }
  }

  /// `target.key = value` at a site; the cache was tried and did not apply.
  void writeSite(
    Object? target,
    String key,
    Object? value,
    List<PropertyCache?> caches,
    int index, {
    required bool strict,
  }) {
    if (target is! JsObject) {
      setProp(target, key, value, strict: strict);
      return;
    }
    // A setter is remembered before it runs, so a setter that assigns the
    // same site again finds the cache and runs in a frame of its own.
    if (_rememberSetter(target, key, caches, index)) {
      setProp(target, key, value, strict: strict);
      return;
    }
    final before = target.propShape;
    setProp(target, key, value, strict: strict);
    final existing = caches[index];
    if (existing != null && existing.isMegamorphic) return;
    final after = target.propShape;
    if (before.isDictionary ||
        after.isDictionary ||
        _classAnswers(before.kind, key)) {
      return;
    }
    if (identical(before, after)) {
      final position = before.indexOf(key);
      if (position >= 0) {
        (existing ?? (caches[index] = PropertyCache()))
            .entryFor(before, null, own: true)
            ?.rememberOwn(before, position);
        return;
      }
      _rememberInheritedSetter(target, key, caches, index, existing);
      return;
    }
    if (!identical(after.parent, before) || after.key != key) return;
    final first = target.proto;
    JsObject? cursor = first;
    while (cursor != null) {
      if (_classAnswers(cursor.propShape.kind, key)) return;
      cursor = cursor.proto;
    }
    if (first != null) _watchChain(first, _lastOf(first));
    (existing ?? (caches[index] = PropertyCache()))
        .entryFor(before, first, own: false)
        ?.rememberAdd(before, after, first);
  }

  /// Remembers the setter a write to [key] on [target] is about to run, and
  /// returns whether there was one.
  bool _rememberSetter(
    JsObject target,
    String key,
    List<PropertyCache?> caches,
    int index,
  ) {
    final existing = caches[index];
    if (existing != null && existing.isMegamorphic) return false;
    final shape = target.propShape;
    if (shape.isDictionary || _classAnswers(shape.kind, key)) return false;
    final own = shape.indexOf(key);
    if (own < 0) {
      return _rememberInheritedSetter(target, key, caches, index, existing);
    }
    if (target.slots[own] is! Accessor) return false;
    (existing ?? (caches[index] = PropertyCache()))
        .entryFor(shape, null, own: true)
        ?.rememberOwn(shape, own);
    return true;
  }

  /// A write that found a setter on a prototype: remembers where it is, so
  /// the next write on an object of the same shape can call it directly.
  /// Returns whether it found one.
  bool _rememberInheritedSetter(
    JsObject target,
    String key,
    List<PropertyCache?> caches,
    int index,
    PropertyCache? existing,
  ) {
    final shape = target.propShape;
    final first = target.proto;
    JsObject? cursor = first;
    while (cursor != null) {
      final current = cursor.propShape;
      final unknowable =
          _classAnswers(current.kind, key) || current.isDictionary;
      if (unknowable) return false;
      final found = current.indexOf(key);
      if (found >= 0 && first != null) {
        if (cursor.slots[found] is! Accessor) return false;
        _watchChain(first, cursor);
        (existing ?? (caches[index] = PropertyCache()))
            .entryFor(shape, first, own: false)
            ?.rememberInherited(shape, first, cursor, found);
        return true;
      }
      cursor = cursor.proto;
    }
    return false;
  }

  JsObject _lastOf(JsObject first) {
    var cursor = first;
    while (true) {
      final next = cursor.proto;
      if (next == null) return cursor;
      cursor = next;
    }
  }

  /// `{key: value}` in an object literal at a site, after the cache failed.
  void defineSite(
    JsObject target,
    String key,
    Object? value,
    List<PropertyCache?> caches,
    int index,
  ) {
    final before = target.propShape;
    target.put(key, value);
    final existing = caches[index];
    if (existing != null && existing.isMegamorphic) return;
    final after = target.propShape;
    if (before.isDictionary || after.isDictionary) return;
    if (!identical(after.parent, before) || after.key != key) return;
    (existing ?? (caches[index] = PropertyCache()))
        .entryFor(before, null, own: true)
        ?.rememberAdd(before, after, null);
  }
}
