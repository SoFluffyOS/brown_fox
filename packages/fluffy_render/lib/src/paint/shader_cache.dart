import 'dart:collection';
import 'dart:ui' as ui;

/// Gradient shaders kept between frames, so a page full of gradient
/// backgrounds does not build and upload them again on every scroll step.
/// A shader is built in the local space of its box, so it is good wherever
/// the box moves; only its size and current color matter. Least recently
/// used goes first and is disposed.
final class ShaderCache {
  ShaderCache({this.capacity = 256});

  final int capacity;
  final LinkedHashMap<int, _Entry> _entries = LinkedHashMap();

  /// Shaders currently held.
  int get length => _entries.length;

  /// The shader for [layer] at [width] by [height] with [color] as the
  /// current color, from [build] on a miss. A `null` from [build] is not
  /// kept.
  ui.Shader? lookup(
    Object layer,
    double width,
    double height,
    int color,
    ui.Shader? Function() build,
  ) {
    final key = Object.hash(layer, width, height, color);
    final entry = _entries.remove(key);
    if (entry != null && entry.matches(layer, width, height, color)) {
      _entries[key] = entry;
      return entry.shader;
    }
    entry?.shader.dispose();
    final shader = build();
    if (shader == null) return null;
    _entries[key] = _Entry(layer, width, height, color, shader);
    if (_entries.length > capacity) {
      final oldest = _entries.keys.first;
      _entries.remove(oldest)?.shader.dispose();
    }
    return shader;
  }

  void clear() {
    for (final entry in _entries.values) {
      entry.shader.dispose();
    }
    _entries.clear();
  }
}

final class _Entry {
  _Entry(this.layer, this.width, this.height, this.color, this.shader);

  final Object layer;
  final double width;
  final double height;
  final int color;
  final ui.Shader shader;

  bool matches(Object other, double w, double h, int c) =>
      identical(layer, other) && width == w && height == h && color == c;
}
