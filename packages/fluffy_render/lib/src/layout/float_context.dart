import 'dart:math' as math;

import 'package:fluffy_css/fluffy_css.dart';

/// The floats of one block formatting context, as margin boxes in the
/// coordinates of the context's root border box. Tops never decrease, as the
/// float rules require, and everything is plain numbers in flat lists.
final class FloatContext {
  final List<double> _left = [];
  final List<double> _top = [];
  final List<double> _right = [];
  final List<double> _bottom = [];
  final List<bool> _isLeft = [];

  var _lastTop = 0.0;
  var _leftBottom = 0.0;
  var _rightBottom = 0.0;

  int get length => _left.length;

  bool get isEmpty => _left.isEmpty;

  /// The lowest bottom edge of any float.
  double get bottom => math.max(_leftBottom, _rightBottom);

  /// Records a float's margin box.
  void add({
    required double left,
    required double top,
    required double right,
    required double bottom,
    required bool isLeft,
  }) {
    _left.add(left);
    _top.add(top);
    _right.add(right);
    _bottom.add(bottom);
    _isLeft.add(isLeft);
    _lastTop = math.max(_lastTop, top);
    if (bottom <= top) return;
    switch (isLeft) {
      case true:
        _leftBottom = math.max(_leftBottom, bottom);
      case false:
        _rightBottom = math.max(_rightBottom, bottom);
    }
  }

  /// The free span between [minX] and [maxX] for a band starting at [top]
  /// that is [height] tall: the right edge of the left floats that reach
  /// into it and the left edge of the right floats.
  (double, double) span(double top, double height, double minX, double maxX) {
    var left = minX;
    var right = maxX;
    final end = top + math.max(height, 0.01);
    for (var index = 0; index < _left.length; index++) {
      if (_bottom[index] <= top || _top[index] >= end) continue;
      if (_bottom[index] <= _top[index]) continue;
      switch (_isLeft[index]) {
        case true:
          left = math.max(left, _right[index]);
        case false:
          right = math.min(right, _left[index]);
      }
    }
    return (left, right);
  }

  /// The y below the floats a `clear` of [side] must get past, or negative
  /// infinity when it clears nothing.
  double clearBottom(int side) {
    return switch (side) {
      Kw.left => _leftBottom,
      Kw.right => _rightBottom,
      Kw.both => bottom,
      _ => double.negativeInfinity,
    };
  }

  /// The smallest float bottom edge below [y], or `null` when none is.
  double? nextBottomBelow(double y) {
    double? best;
    for (var index = 0; index < _bottom.length; index++) {
      final edge = _bottom[index];
      if (edge <= y || _bottom[index] <= _top[index]) continue;
      if (best == null || edge < best) best = edge;
    }
    return best;
  }

  /// Where a float whose margin box is [width] by [height] goes: against the
  /// side it floats to, at the first y at or below [top] where it fits
  /// between [minX] and [maxX] without overlapping other floats.
  (double, double) place({
    required double top,
    required double width,
    required double height,
    required bool isLeft,
    required double minX,
    required double maxX,
  }) {
    var y = math.max(top, _lastTop);
    while (true) {
      final (left, right) = span(y, height, minX, maxX);
      final untouched = left == minX && right == maxX;
      if (right - left >= width - 0.01 || untouched) {
        return (
          switch (isLeft) {
            true => left,
            false => math.max(left, right - width),
          },
          y,
        );
      }
      final next = nextBottomBelow(y);
      if (next == null) {
        return (
          switch (isLeft) {
            true => left,
            false => math.max(left, right - width),
          },
          y,
        );
      }
      y = next;
    }
  }
}
