import 'package:fluffy_js/src/vm/values.dart';

/// What one property access in bytecode remembered about the last object it
/// saw: the receiver's [shape], and from that where the value is. A read or
/// write whose receiver has the same shape skips the lookup.
///
/// Three things can be remembered:
/// * an own property: [shape] and [slot];
/// * an inherited one: also the receiver's [proto], the [holder] that owns
///   it and the [epoch] the prototype chain was last known unchanged in;
/// * a new property a write adds: [next], the shape after adding it.
final class PropertyCache {
  Shape? shape;
  JsObject? proto;
  JsObject? holder;
  Shape? next;
  int slot = 0;
  int epoch = 0;

  /// How often the site changed what it remembered; a site that keeps
  /// changing stops caching.
  int misses = 0;

  static const int _maxMisses = 8;

  bool get isMegamorphic => misses > _maxMisses;

  void _retarget(Shape newShape) {
    final old = shape;
    if (old != null && !identical(old, newShape)) misses++;
    shape = newShape;
  }

  void rememberOwn(Shape owner, int position) {
    _retarget(owner);
    proto = null;
    holder = null;
    next = null;
    slot = position;
  }

  void rememberInherited(
    Shape receiver,
    JsObject receiverProto,
    JsObject owner,
    int position,
  ) {
    _retarget(receiver);
    proto = receiverProto;
    holder = owner;
    next = null;
    slot = position;
    epoch = Shape.epoch;
  }

  void rememberAdd(Shape before, Shape after, JsObject? receiverProto) {
    _retarget(before);
    proto = receiverProto;
    holder = null;
    next = after;
    slot = before.count;
    epoch = Shape.epoch;
  }

  /// The value of the remembered property on [target], or [missing] when the
  /// cache does not apply. An accessor comes back as it is stored.
  Object? read(JsObject target) {
    if (!identical(target.propShape, shape)) return missing;
    final owner = holder;
    if (owner == null) return target.slots[slot];
    if (epoch != Shape.epoch || !identical(target.proto, proto)) return missing;
    return owner.slots[slot];
  }

  /// Stores [value] the way the remembered write did and tells whether the
  /// cache applied.
  bool write(JsObject target, Object? value) {
    if (!identical(target.propShape, shape) || target.isLocked) return false;
    final after = next;
    if (after == null) {
      final list = target.slots;
      if (list[slot] is Accessor) return false;
      list[slot] = value;
      return true;
    }
    if (epoch != Shape.epoch || !identical(target.proto, proto)) return false;
    target.appendSlot(after, value);
    return true;
  }

  /// Adds the property [after] describes to a fresh [target], for object
  /// literals, which define their properties without looking for setters.
  bool define(JsObject target, Object? value) {
    final after = next;
    if (after == null || !identical(target.propShape, shape)) return false;
    target.appendSlot(after, value);
    return true;
  }
}
