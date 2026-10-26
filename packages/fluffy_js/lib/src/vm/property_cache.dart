import 'package:fluffy_js/src/vm/rope.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// What one property access in bytecode remembered about the objects it
/// saw: for each receiver [shape] (and prototype, for inherited properties)
/// where the value is. A read or write whose receiver matches one of them
/// skips the lookup.
///
/// Four things can be remembered:
/// * an own property: [shape] and [slot];
/// * an inherited one: also the receiver's [proto], the [holder] that owns
///   it and the [epoch] the prototype chain was last known unchanged in;
/// * a property no object on the chain has, which reads as `undefined`: an
///   inherited one held by [nowhere];
/// * a new property a write adds: [added], the shape after adding it.
///
/// A site that sees several kinds of object (DOM nodes of different element
/// classes share a shape but not a prototype; props objects differ in
/// shape) keeps up to [maxEntries] of them in a chain through [next], the
/// first one checked inline.
final class PropertyCache {
  PropertyCache() : isSeed = false;

  /// An entry a template keeps for its realm copies to start from. Copies
  /// share it, so a site copies it before changing it; see [copy].
  PropertyCache.seed() : isSeed = true;

  final bool isSeed;

  Shape? shape;
  JsObject? proto;
  JsObject? holder;
  Shape? added;
  int slot = 0;
  int epoch = 0;

  /// Another remembered receiver, tried when this one does not match.
  PropertyCache? next;

  /// How often the site met a receiver with no room left to remember it; a
  /// site that keeps meeting new ones stops remembering.
  int misses = 0;

  static const int _maxMisses = 8;

  /// Most receivers one site remembers.
  static const int maxEntries = 8;

  bool get isMegamorphic => misses > _maxMisses;

  /// A chain of entries of its own that remembers what this one does.
  PropertyCache copy() {
    final head = PropertyCache().._take(this);
    var tail = head;
    for (var entry = next; entry != null; entry = entry.next) {
      tail = tail.next = PropertyCache().._take(entry);
    }
    return head;
  }

  void _take(PropertyCache other) {
    shape = other.shape;
    proto = other.proto;
    holder = other.holder;
    added = other.added;
    slot = other.slot;
    epoch = other.epoch;
    misses = other.misses;
  }

  /// The entry of this chain to remember a receiver of [receiver] shape and
  /// [receiverProto] in: the one that already describes it, a fresh one, or
  /// `null` when the chain is full. [own] entries match any prototype.
  PropertyCache? entryFor(
    Shape receiver,
    JsObject? receiverProto, {
    required bool own,
  }) {
    if (shape == null) return this;
    var count = 0;
    PropertyCache? last;
    for (PropertyCache? entry = this; entry != null; entry = entry.next) {
      final sameReceiver =
          identical(entry.shape, receiver) &&
          (own || identical(entry.proto, receiverProto));
      if (sameReceiver) return entry;
      count++;
      last = entry;
    }
    if (count >= maxEntries || last == null) {
      misses++;
      return null;
    }
    return last.next = PropertyCache();
  }

  void rememberOwn(Shape owner, int position) {
    shape = owner;
    proto = null;
    holder = null;
    added = null;
    slot = position;
  }

  void rememberInherited(
    Shape receiver,
    JsObject receiverProto,
    JsObject owner,
    int position,
  ) {
    shape = receiver;
    proto = receiverProto;
    holder = owner;
    added = null;
    slot = position;
    epoch = Shape.epoch;
  }

  /// What holds the properties no object on a receiver's chain has: one
  /// slot that reads `undefined`, so the cached read of an absent property
  /// is the inherited read it looks like. Writes never go through it.
  static final JsObject nowhere = JsObject()
    ..slots = List<Object?>.filled(1, undefined);

  void rememberAbsent(Shape receiver, JsObject? receiverProto) {
    shape = receiver;
    proto = receiverProto;
    holder = nowhere;
    added = null;
    slot = 0;
    epoch = Shape.epoch;
  }

  void rememberAdd(Shape before, Shape after, JsObject? receiverProto) {
    shape = before;
    proto = receiverProto;
    holder = null;
    added = after;
    slot = before.count;
    epoch = Shape.epoch;
  }

  /// The value of the remembered property on [target], or [missing] when the
  /// cache does not apply. An accessor comes back as it is stored.
  Object? read(JsObject target) {
    if (identical(target.propShape, shape)) {
      final owner = holder;
      if (owner == null) {
        if (added == null) return target.slots[slot];
      } else if (epoch == Shape.epoch && identical(target.proto, proto)) {
        return owner.slots[slot];
      }
    }
    final rest = next;
    if (rest == null) return missing;
    return rest._readChain(target);
  }

  /// [read] over this entry and the ones after it, for a site that saw
  /// several kinds of receiver.
  Object? _readChain(JsObject target) {
    final receiverShape = target.propShape;
    for (PropertyCache? entry = this; entry != null; entry = entry.next) {
      if (!identical(receiverShape, entry.shape)) continue;
      final owner = entry.holder;
      if (owner == null) {
        if (entry.added == null) return target.slots[entry.slot];
        continue;
      }
      final valid =
          entry.epoch == Shape.epoch && identical(target.proto, entry.proto);
      if (valid) return owner.slots[entry.slot];
    }
    return missing;
  }

  /// Stores [value] the way the remembered write did and tells whether the
  /// cache applied.
  bool write(JsObject target, Object? value) {
    for (PropertyCache? entry = this; entry != null; entry = entry.next) {
      if (!identical(target.propShape, entry.shape)) continue;
      if (target.isLocked) return false;
      final after = entry.added;
      if (after == null) {
        if (entry.holder != null) continue;
        final list = target.slots;
        if (list[entry.slot] is Accessor) return false;
        list[entry.slot] = value;
        return true;
      }
      if (entry.epoch != Shape.epoch || !identical(target.proto, entry.proto)) {
        continue;
      }
      target.appendSlot(after, value);
      return true;
    }
    return false;
  }

  /// The accessor the remembered write would run on [target], an own one or
  /// one a prototype holds, or `null` when the cache does not apply.
  Accessor? accessorFor(JsObject target) {
    if (target.isLocked) return null;
    for (PropertyCache? entry = this; entry != null; entry = entry.next) {
      if (!identical(target.propShape, entry.shape)) continue;
      if (entry.added != null) continue;
      final owner = entry.holder;
      final Object? stored;
      if (owner == null) {
        stored = target.slots[entry.slot];
      } else {
        final stale =
            entry.epoch != Shape.epoch || !identical(target.proto, entry.proto);
        if (stale) continue;
        stored = owner.slots[entry.slot];
      }
      return switch (stored) {
        final RopeProperty _ => null,
        final Accessor accessor => accessor,
        _ => null,
      };
    }
    return null;
  }

  /// Adds the property [added] describes to a fresh [target], for object
  /// literals, which define their properties without looking for setters.
  bool define(JsObject target, Object? value) {
    for (PropertyCache? entry = this; entry != null; entry = entry.next) {
      final after = entry.added;
      if (after == null || !identical(target.propShape, entry.shape)) continue;
      target.appendSlot(after, value);
      return true;
    }
    return false;
  }
}
