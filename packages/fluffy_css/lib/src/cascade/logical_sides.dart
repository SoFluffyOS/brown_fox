import 'package:fluffy_css/src/values/values.dart';

/// Where flow-relative properties land: the physical side or axis a side
/// or axis of an element's lines stands on in its writing mode and
/// direction.
abstract final class LogicalSides {
  /// The first of each group of four properties set per side, in top,
  /// right, bottom, left order.
  static const List<int> _groups = [
    Prop.top,
    Prop.marginTop,
    Prop.paddingTop,
    Prop.borderTopWidth,
    Prop.borderTopStyle,
    Prop.borderTopColor,
  ];

  static const int _top = 0;
  static const int _right = 1;
  static const int _bottom = 2;
  static const int _left = 3;

  /// The physical property a flow-relative one stands for in writing
  /// [mode] from the right with [rtl], given [prop], what it stands for in
  /// horizontal lines from the left: the top as the block start, the left
  /// as the inline start, the width as the inline size.
  static int physical(int prop, int mode, {required bool rtl}) {
    final vertical = mode != Kw.horizontalTb;
    switch (prop) {
      case Prop.width || Prop.height || Prop.minWidth || Prop.minHeight:
      case Prop.maxWidth || Prop.maxHeight:
        if (!vertical) return prop;
        // Each size pair is the width then the height.
        final isWidth = (prop - Prop.width).isEven;
        return switch (isWidth) {
          true => prop + 1,
          false => prop - 1,
        };
    }
    for (final first in _groups) {
      final side = prop - first;
      if (side < 0 || side > 3) continue;
      return first + _sideOf(side, mode, rtl: rtl);
    }
    for (final first in _corners) {
      final corner = prop - first;
      if (corner < 0 || corner > 3) continue;
      return first + _cornerOf(corner, mode, rtl: rtl);
    }
    return prop;
  }

  /// The first of each group of four corner radii, in top left, top right,
  /// bottom right, bottom left order.
  static const List<int> _corners = [
    Prop.borderTopLeftRadius,
    Prop.borderTopLeftRadiusY,
  ];

  /// The physical corner, 0 to 3 from the top left round, of the
  /// flow-relative [corner] given as its corner in horizontal lines from
  /// the left: where the physical sides of its two sides meet.
  static int _cornerOf(int corner, int mode, {required bool rtl}) {
    final vertical = switch (corner) {
      0 || 1 => _top,
      _ => _bottom,
    };
    final horizontal = switch (corner) {
      0 || 3 => _left,
      _ => _right,
    };
    final first = _sideOf(vertical, mode, rtl: rtl);
    final second = _sideOf(horizontal, mode, rtl: rtl);
    final across = switch (first) {
      _top || _bottom => (first, second),
      _ => (second, first),
    };
    return switch (across) {
      (_top, _left) => 0,
      (_top, _) => 1,
      (_, _right) => 2,
      _ => 3,
    };
  }

  /// The physical side, top, right, bottom or left as 0 to 3, of the
  /// flow-relative [side] given as its side in horizontal lines from the
  /// left.
  static int _sideOf(int side, int mode, {required bool rtl}) {
    final blockStart = switch (mode) {
      Kw.verticalRl || Kw.sidewaysRl => _right,
      Kw.verticalLr || Kw.sidewaysLr => _left,
      _ => _top,
    };
    final inlineStart = switch (mode) {
      Kw.horizontalTb when rtl => _right,
      Kw.horizontalTb => _left,
      Kw.sidewaysLr when rtl => _top,
      Kw.sidewaysLr => _opposite(_top),
      _ when rtl => _opposite(_top),
      _ => _top,
    };
    return switch (side) {
      _top => blockStart,
      _right => _opposite(inlineStart),
      _left => inlineStart,
      _ => _opposite(blockStart),
    };
  }

  static int _opposite(int side) => (side + 2) % 4;
}
