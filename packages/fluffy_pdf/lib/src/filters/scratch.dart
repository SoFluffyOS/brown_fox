/// A large object that is needed again and again, but never for long.
///
/// Dart lets tens of megabytes of garbage pile up before it collects any. An
/// object in here is used again until that happens, and is not kept beyond.
final class Scratch<T extends Object> {
  WeakReference<T>? _object;

  /// The object that was put back last, if it still exists. It is the caller's
  /// alone until [put].
  T? take() {
    final object = _object?.target;
    _object = null;
    return object;
  }

  /// Leaves [object] for the next one that needs it.
  void put(T object) => _object = WeakReference(object);
}
