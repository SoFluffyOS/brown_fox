import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/document/document.dart';

/// Where a sticky box was recorded: the origin of the box holding it, its
/// own box and offset, and what the boxes scrolling inside it showed.
typedef MovingPlace = ({
  double parentX,
  double parentY,
  double x,
  double y,
  double width,
  double height,
  double offsetX,
  double offsetY,
  int scrolls,
});

/// What is known of one sticky box: where it was, for how many frames in a
/// row nothing in it changed, and its recording once it was made.
final class _MovingState {
  _MovingState(this.place);

  final MovingPlace place;
  var frames = 0;
  var recorded = false;
  ui.Picture? picture;

  void dispose() => picture?.dispose();
}

/// Recordings of sticky boxes, each kept while nothing it depends on
/// changed: its place, the boxes scrolling inside it, and the nodes under
/// it, which the document's arena reports as it flags them dirty. A change
/// elsewhere on the page keeps them, as developer.mozilla.org's table of
/// contents marking the section in view keeps its other sidebar's recording.
///
/// The changes it cannot place, such as fonts loading, nodes the parser
/// adds, every cached layout dropped or the painter's [key] changing, drop
/// every recording.
final class MovingRecordings {
  MovingRecordings(this.document);

  final FluffyDocument document;

  final Map<int, _MovingState> _states = {};

  /// Nodes flagged dirty since the last frame, while there are states.
  final List<int> _dirtied = [];
  var _overflowed = false;

  /// More nodes flagged between two frames than this drops every recording:
  /// a change that large is a load or a restyle, not a box changing.
  static const int maxDirtied = 4096;

  late final void Function(int node) _listener = _noteDirty;

  Object? _key;

  /// What the page held at the last frame that the dirty nodes cannot tell:
  /// see [_pageKey].
  Object? _pageAtFrame;

  /// Recordings made, for tests and profiling.
  int recordings = 0;

  void _noteDirty(int node) {
    if (_overflowed) return;
    if (_dirtied.length >= maxDirtied) {
      _overflowed = true;
      _dirtied.clear();
      return;
    }
    if (_dirtied.isNotEmpty && _dirtied.last == node) return;
    _dirtied.add(node);
  }

  /// What changes a page's look without flagging the nodes it changes:
  /// nodes the parser adds, every cached layout dropped, fonts arriving, a
  /// canvas drawn on, scrolling inside boxes or across the page, and the
  /// sheets changing.
  Object _pageKey() {
    final engine = document.layout;
    var scrolls = 0;
    for (final MapEntry(key: scroller, value: offset)
        in engine.scrollOffsets.entries) {
      scrolls = Object.hash(scrolls, scroller, offset);
    }
    return (
      document.arena.length,
      engine.store.epoch,
      engine.text.fonts.version,
      switch (document.liveContent) {
        true => document.changeCount,
        false => 0,
      },
      scrolls,
      engine.scrolledAcross,
      engine.styles.sheetsVersion,
    );
  }

  /// Whether everything that changed since the last frame lies inside
  /// [boxes], the fixed and sticky boxes a recording of the rest of the
  /// page left out, and the sticky ones among them stand where they stood:
  /// that recording then still holds. A change nothing flagged counts as
  /// one that may lie anywhere.
  bool changeStaysIn(Set<int> boxes) {
    if (_overflowed || _dirtied.isEmpty || boxes.isEmpty) return false;
    if (!identical(document.arena.onDirty, _listener)) return false;
    if (_pageKey() != _pageAtFrame) return false;
    final arena = document.arena;
    final engine = document.layout;
    final store = engine.store;
    final touched = <int>{};
    for (final node in _dirtied) {
      var cursor = node;
      while (cursor != DocumentArena.noNode && !boxes.contains(cursor)) {
        cursor = arena.flatParent(cursor);
      }
      if (cursor == DocumentArena.noNode) return false;
      touched.add(cursor);
    }
    for (final box in touched) {
      if (engine.style(box).position != Kw.sticky) continue;
      final place = _states[box]?.place;
      if (place == null) return false;
      final stays =
          place.x == engine.x(box) &&
          place.y == engine.y(box) &&
          place.width == engine.width(box) &&
          place.height == engine.height(box) &&
          place.offsetX == store.offsetX[box] &&
          place.offsetY == store.offsetY[box];
      if (!stays) return false;
    }
    return true;
  }

  /// Starts a frame whose caller names its state [callerKey]: drops what
  /// changed since the last one.
  void beginFrame(Object? callerKey) {
    final arena = document.arena;
    final engine = document.layout;
    _pageAtFrame = _pageKey();
    // Scrolling inside a box drops only the recordings of the boxes it is
    // in, by their places.
    final key = (
      callerKey,
      arena.length,
      engine.store.epoch,
      engine.text.fonts.version,
      switch (document.liveContent) {
        true => document.changeCount,
        false => 0,
      },
    );
    final listening = identical(arena.onDirty, _listener);
    if (key != _key || !listening || _overflowed) {
      forget();
      _key = key;
    }
    if (_states.isNotEmpty) _dropDirtied();
    _dirtied.clear();
    _overflowed = false;
    arena.onDirty = _listener;
  }

  void _dropDirtied() {
    final arena = document.arena;
    for (final node in _dirtied) {
      var cursor = node;
      while (cursor != DocumentArena.noNode) {
        if (_states.remove(cursor) case final state?) state.dispose();
        cursor = arena.flatParent(cursor);
      }
      if (_states.isEmpty) return;
    }
  }

  /// The recording of the sticky box [node] at [place], if it is made and
  /// still holds; otherwise counts the frame, and once nothing in the box
  /// changed for [settleFrames] frames makes it with [record]. `null` means
  /// the box is to be painted this frame.
  ui.Picture? recordingOf(
    int node,
    MovingPlace place, {
    required int settleFrames,
    required ui.Picture? Function() record,
  }) {
    var state = _states[node];
    if (state == null || state.place != place) {
      state?.dispose();
      state = _MovingState(place);
      _states[node] = state;
    }
    if (state.recorded) return state.picture;
    state.frames++;
    if (state.frames <= settleFrames) return null;
    state
      ..recorded = true
      ..picture = record();
    if (state.picture != null) recordings++;
    return state.picture;
  }

  /// A hash of how far the boxes scrolling inside [node] are scrolled.
  int scrollsInside(int node) {
    final offsets = document.layout.scrollOffsets;
    if (offsets.isEmpty) return 0;
    final arena = document.arena;
    var hash = 0;
    for (final MapEntry(key: scroller, value: offset) in offsets.entries) {
      var cursor = scroller;
      while (cursor != DocumentArena.noNode && cursor != node) {
        cursor = arena.flatParent(cursor);
      }
      if (cursor != node) continue;
      hash = Object.hash(hash, scroller, offset);
    }
    return hash;
  }

  /// Drops every recording.
  void forget() {
    for (final state in _states.values) {
      state.dispose();
    }
    _states.clear();
  }

  void dispose() {
    forget();
    final arena = document.arena;
    if (identical(arena.onDirty, _listener)) arena.onDirty = null;
  }
}
