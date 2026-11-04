import 'package:fluffy_js/src/vm/rope.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// The storage of one global property. Bytecode that names a global keeps the
/// slot after the first lookup and reads and writes it without hashing the
/// name again.
final class GlobalSlot {
  GlobalSlot(this.value);

  /// The property value: an [Accessor] for a getter or setter, or a [JsRope]
  /// while a `+=` loop builds a string.
  Object? value;

  /// Cleared when the property is deleted, which makes cached copies stale.
  bool live = true;
}

/// The global object. Every own property sits in a [GlobalSlot] inside
/// the raw property store, so a slot stays valid for as long as the property exists.
final class JsGlobalObject extends JsObject {
  JsGlobalObject(super.proto) {
    propShape = Shape.exotic;
    useDictionary();
  }

  /// The slot of own property [key], or `null`.
  GlobalSlot? slotOf(String key) {
    final stored = rawGet(key);
    if (stored is GlobalSlot) return stored;
    return null;
  }

  @override
  Object? rawOwn(String key) => slotOf(key)?.value;

  @override
  Object? getOwn(String key) => _plain(slotOf(key)?.value);

  /// Answers a name nothing on the object or its prototypes has, with
  /// [missing] for none: the window's named properties, which the DOM layer
  /// keeps on a prototype that the chain walk of a plain object passes over.
  Object? Function(String key)? namedProperty;

  @override
  Object? lookup(String key) {
    final slot = slotOf(key);
    if (slot != null) return _plain(slot.value);
    final parent = proto;
    if (parent == null) return missing;
    final inherited = parent.lookup(key);
    if (!identical(inherited, missing)) return inherited;
    return switch (namedProperty) {
      null => missing,
      final named => named(key),
    };
  }

  @override
  void put(String key, Object? value) {
    final slot = slotOf(key);
    if (slot != null) {
      slot.value = value;
      return;
    }
    rawSet(key, GlobalSlot(value));
  }

  @override
  bool delete(String key) {
    if (frozen) return false;
    final removed = rawRemove(key);
    if (removed is GlobalSlot) removed.live = false;
    return true;
  }

  static Object? _plain(Object? value) => switch (value) {
    final JsRope rope => rope.flatten(),
    _ => value,
  };
}
