import 'dart:typed_data';

import 'package:fluffy_css/src/cascade/computed_style.dart';
import 'package:fluffy_css/src/values/values.dart';

/// Deduplicates computed styles: ten thousand elements with the same look
/// share a handful of [ComputedStyle]s, and an element stores only an index.
final class StylePool {
  StylePool() {
    final kinds = Uint8List(Prop.count);
    final first = Float64List(Prop.count);
    final second = Float64List(Prop.count);
    for (var prop = 0; prop < Prop.count; prop++) {
      final initial = PropertyTable.infos[prop].initial;
      kinds[prop] = initial.kind;
      switch (initial.kind) {
        case ValueKind.length:
          // A font size keeps where it came from in its number lane.
          first[prop] = switch (prop == Prop.fontSize) {
            true => initial.number,
            false => initial.percent,
          };
          second[prop] = initial.px;
        default:
          first[prop] = initial.number;
      }
    }
    initialId = intern(kinds, first, second);
  }

  static final Uint8List _layoutProps = _buildLayoutProps();

  final List<ComputedStyle> _styles = [];
  final Map<int, List<int>> _buckets = {};

  /// Id of the all-initial style, which every node starts with.
  late final int initialId;

  int get length => _styles.length;

  ComputedStyle operator [](int id) => _styles[id];

  /// The id of the style with these lanes, adding it on first sight. The
  /// lanes are copied only when the style is new.
  int intern(Uint8List kinds, Float64List first, Float64List second) {
    var hash = 0x811C9DC5;
    var layout = 0x811C9DC5;
    for (var prop = 0; prop < Prop.count; prop++) {
      final mixed = _mix(
        _mix(_mix(0, kinds[prop]), first[prop].hashCode),
        second[prop].hashCode,
      );
      hash = _mix(hash, mixed);
      if (_layoutProps[prop] != 0) layout = _mix(layout, mixed);
    }
    final bucket = _buckets.putIfAbsent(hash, () => []);
    for (final candidate in bucket) {
      if (_matches(_styles[candidate], kinds, first, second)) return candidate;
    }
    final style = ComputedStyle(
      Uint8List.fromList(kinds),
      Float64List.fromList(first),
      Float64List.fromList(second),
      hash,
      layout,
    );
    final id = _styles.length;
    _styles.add(style);
    bucket.add(id);
    return id;
  }

  final Map<(int, List<int>), int> _permuted = {};

  /// The id of the style with the lanes of style [id] taken as [from] says
  /// (lane `prop` from lane `from[prop]`), kept per style and table.
  int permuted(int id, List<int> from) {
    final key = (id, from);
    if (_permuted[key] case final known?) return known;
    final kinds = Uint8List(Prop.count);
    final first = Float64List(Prop.count);
    final second = Float64List(Prop.count);
    _styles[id].copyLanes(kinds, first, second, from);
    return _permuted[key] = intern(kinds, first, second);
  }

  /// The id of the style [id] with its borders as [sides] say, in the order
  /// top, right, bottom, left: each a width and the style and colour of the
  /// border [from] has on side [fromSide] (0 to 3 in the same order), or
  /// `null` for no border. For boxes that draw a border not their own, as a
  /// cell of a table with collapsed borders draws half of one it shares.
  int withBorders(int id, List<BorderSide?> sides) {
    final kinds = Uint8List(Prop.count);
    final first = Float64List(Prop.count);
    final second = Float64List(Prop.count);
    final base = _styles[id];
    base.copyLanes(kinds, first, second, _identity);
    final none = _styles[initialId];
    for (var side = 0; side < 4; side++) {
      final width = Prop.borderTopWidth + side;
      final style = Prop.borderTopStyle + side;
      final color = Prop.borderTopColor + side;
      final border = sides[side];
      if (border == null || border.width <= 0) {
        first[width] = none.numberOf(width);
        second[width] = 0;
        kinds[style] = none.kindOf(style);
        first[style] = none.numberOf(style);
        second[style] = none.pxOf(style);
        continue;
      }
      final from = border.from;
      final fromStyle = Prop.borderTopStyle + border.fromSide;
      final fromColor = Prop.borderTopColor + border.fromSide;
      second[width] = border.width;
      kinds[style] = from.kindOf(fromStyle);
      first[style] = from.numberOf(fromStyle);
      second[style] = from.pxOf(fromStyle);
      kinds[color] = from.kindOf(fromColor);
      first[color] = from.numberOf(fromColor);
      second[color] = from.pxOf(fromColor);
    }
    return intern(kinds, first, second);
  }

  static final List<int> _identity = [
    for (var prop = 0; prop < Prop.count; prop++) prop,
  ];

  static bool _matches(
    ComputedStyle style,
    Uint8List kinds,
    Float64List first,
    Float64List second,
  ) {
    for (var prop = 0; prop < Prop.count; prop++) {
      if (style.kindOf(prop) != kinds[prop] ||
          style.numberOf(prop) != first[prop] ||
          style.pxOf(prop) != second[prop]) {
        return false;
      }
    }
    return true;
  }

  static int _mix(int hash, int value) =>
      ((hash ^ value) * 0x01000193) & 0x7FFFFFFF;

  static Uint8List _buildLayoutProps() {
    final lanes = Uint8List(Prop.count);
    for (var prop = 0; prop < Prop.count; prop++) {
      if (PropertyTable.infos[prop].affectsLayout) lanes[prop] = 1;
    }
    return lanes;
  }
}

/// One side of a box's border: [width] wide, in the style and colour that
/// [from] has on its side [fromSide].
final class BorderSide {
  const BorderSide(this.width, this.from, this.fromSide);

  final double width;
  final ComputedStyle from;
  final int fromSide;
}
