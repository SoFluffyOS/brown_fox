import 'dart:ui' as ui;

import 'package:fluffy_render/src/interaction/text_finder.dart';
import 'package:flutter/foundation.dart';

/// The matches of a find that the view paints over the page, with the one
/// the user is on. Whoever runs the search fills it; the view only draws.
final class FindHighlights extends ChangeNotifier {
  List<FindMatch> _matches = const [];
  var _current = -1;
  (double, double)? _layout;

  /// Called when the page was laid out differently from when the matches
  /// were found, so their rectangles no longer fit and need finding again.
  void Function()? onStale;

  List<FindMatch> get matches => _matches;

  /// The index of the match in focus, or `-1` when there are none.
  int get current => _current;

  /// Shows [matches], with [current] in focus. [layout] says which layout
  /// they were found in (see [layoutChanged]).
  void show(List<FindMatch> matches, int current, {(double, double)? layout}) {
    _matches = matches;
    _current = switch (matches.isEmpty) {
      true => -1,
      false => current.clamp(0, matches.length - 1),
    };
    if (layout != null) _layout = layout;
    notifyListeners();
  }

  void focus(int index) {
    if (_matches.isEmpty || index == _current) return;
    _current = index.clamp(0, _matches.length - 1);
    notifyListeners();
  }

  void clear() {
    if (_matches.isEmpty && _current < 0) return;
    _matches = const [];
    _current = -1;
    _layout = null;
    notifyListeners();
  }

  /// The view tells which layout it just made: the width in page units and
  /// the zoom. If matches exist and it differs from theirs, they are stale.
  void layoutChanged((double, double) layout) {
    if (_matches.isEmpty) return;
    final known = _layout;
    if (known == null) {
      _layout = layout;
      return;
    }
    if (known == layout) return;
    _layout = layout;
    onStale?.call();
  }

  /// The rectangle of the match in focus, or `null`.
  ui.Rect? get currentBounds => switch (_current) {
    < 0 => null,
    final index => _matches[index].bounds,
  };
}
