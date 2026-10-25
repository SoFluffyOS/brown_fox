import 'package:fluffy_render/src/layout/transform_list.dart';

/// The transform and opacity a running animation gives one box.
final class AnimatedValues {
  AnimatedValues();

  /// The animated transform list, or `null` when the transform is not
  /// animated and the computed style's applies.
  TransformList? transform;

  /// The animated opacity, or `null` when the computed style's applies.
  double? opacity;
}

/// Values of animations that only painting shows, `transform` and
/// `opacity`, as they are on this frame.
///
/// An animation of these moves no box and changes no other style, so it is
/// ticked here instead of through the cascade, and painting and hit testing
/// read these values ahead of the computed style. The computed style is
/// brought up to date only when script reads it.
final class AnimatedPaint {
  final Map<int, AnimatedValues> _values = {};

  bool get isEmpty => _values.isEmpty;

  /// The animated values of [node], or `null` when none of its paint is
  /// animated.
  AnimatedValues? of(int node) => switch (_values.isEmpty) {
    true => null,
    false => _values[node],
  };

  /// The values of [node], made on first use.
  AnimatedValues valuesOf(int node) =>
      _values.putIfAbsent(node, AnimatedValues.new);

  void remove(int node) => _values.remove(node);

  void clear() => _values.clear();
}
