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
