import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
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

  /// Starts a frame whose caller names its state [callerKey]: drops what
  /// changed since the last one.
  void beginFrame(Object? callerKey) {
    final arena = document.arena;
    final engine = document.layout;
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
