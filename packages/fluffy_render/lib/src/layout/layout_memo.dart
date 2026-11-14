import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/layout_store.dart';

/// A second layout of each flex and grid item, beside the one its lanes
/// hold.
///
/// A flex or grid container lays an item out more than once in a pass: it
/// measures it, then stretches or flexes it. With one cached layout a box,
/// each of those finds the other's constraints in the cache and lays the
/// whole item out again, so an item nested n containers deep was laid out
/// 2^n times (basecamp.com's hero, grids eight deep, laid out 22,572 boxes
/// for 3,922 nodes in one read of its height). Chrome keeps a layout and a
/// measure result a box for the same reason.
///
/// The record kept is what the layout gave the box itself: its size,
/// margins, baselines, offset, reaches and flags, and the constraints it
/// was laid out at. What the box holds stays as the lanes' layout placed
/// it. A call that finds the kept record swaps it with the lanes' and
/// leaves the box detached, its own lanes from one layout and its content
/// from the other, until a call finds the other record again or the
/// outermost flex or grid container open lays the box out again as it ends
/// ([settle]). Until then only the box's own lanes are read: its container
/// places it, and the boxes around read its size and reaches.
final class LayoutMemo {
  LayoutMemo(this.engine);

  final LayoutEngine engine;

  /// The lanes' record was laid out by a call that may keep it.
  static const int lanesKept = 1;

  /// The lanes' record was laid out with its height taken as clamped, as a
  /// flex column lays an item out (`BlockLayouter.heightWithoutPercents`).
  static const int lanesClamped = 2;

  /// The same for the kept record.
  static const int memoClamped = 4;

  /// The box's own lanes are not the layout of what it holds.
  static const int detached = 8;

  /// The kept record holds what the lanes' one does: one was resized from
  /// the other, which lays nothing inside out again.
  static const int sameContent = 16;

  /// Boxes left detached since each open container's layout began.
  final List<int> _detached = [];

  /// How many container layouts are open, each of which settles the boxes
  /// detached while it ran.
  int _open = 0;

  /// The box [settle] lays out again, which its own cached layout must not
  /// answer.
  int _forced = DocumentArena.noNode;

  /// Whether a call laying an item out now may keep or take a record: a
  /// container is open to settle what it leaves detached.
  bool get isOpen => _open > 0;

  /// Whether [node] is the box [settle] is laying out again.
  bool isForced(int node) => node == _forced;

  /// Opens a container's layout; returns what [settle] needs.
  int open() {
    _open++;
    return _detached.length;
  }

  /// Answers a layout of [node] at these constraints from its kept record,
  /// swapping it with the lanes', when they match it. Returns whether it
  /// did.
  bool recall(
    int node,
    double containingWidth,
    double? forcedWidth,
    double? forcedHeight,
    double? containingHeight,
    bool shrinkToFit,
    bool clamped,
  ) {
    final store = engine.store;
    final kept = store.memoBytes[node * LayoutStore.memoByteFields];
    if (kept & LayoutStore.cacheValid == 0) return false;
    if (store.cacheFlags[node] & LayoutStore.cacheValid == 0) return false;
    if (engine.arena.dirtyFlags[node] & DirtyFlags.layout != 0) return false;
    if (engine.deferral.isPartial(node)) return false;
    final state = store.memoState[node];
    if ((state & memoClamped != 0) != clamped) return false;
    if ((kept & LayoutStore.cacheShrink != 0) != shrinkToFit) return false;
    final key = node * LayoutStore.memoKeyFields;
    final keys = store.memoKey;
    final anyWidth = kept & LayoutStore.cacheWidthFree != 0;
    final matches =
        (anyWidth || _same(keys[key], containingWidth)) &&
        _same(keys[key + 1], forcedWidth) &&
        _same(keys[key + 2], forcedHeight) &&
        _same(keys[key + 3], containingHeight);
    if (!matches) return false;
    _swap(node);
    if (store.memoState[node] & detached != 0) _detached.add(node);
    return true;
  }

  /// Called as a full layout of [node] starts: keeps the lanes' record when
  /// it still holds, unless the box is detached, whose kept record is the
  /// one its content was laid out for.
  void beforeLayout(int node) {
    final store = engine.store;
    final state = store.memoState[node];
    final holds =
        store.cacheFlags[node] & LayoutStore.cacheValid != 0 &&
        engine.arena.dirtyFlags[node] & DirtyFlags.layout == 0;
    if (!holds) {
      _drop(node);
      return;
    }
    if (state & detached != 0) return;
    final keeps = state & lanesKept != 0 && !engine.deferral.isPartial(node);
    if (!keeps) {
      _drop(node);
      return;
    }
    _keep(node);
  }

  /// Called as [node] is resized to a new height, what it holds staying as
  /// laid out: keeps the record it had, which holds the same content.
  void beforeResize(int node) {
    final store = engine.store;
    final state = store.memoState[node];
    final keeps =
        state & lanesKept != 0 &&
        state & detached == 0 &&
        store.cacheFlags[node] & LayoutStore.cacheValid != 0 &&
        engine.arena.dirtyFlags[node] & DirtyFlags.layout == 0 &&
        !engine.deferral.isPartial(node);
    if (!keeps) {
      _drop(node);
      return;
    }
    _keep(node);
    store.memoState[node] |= sameContent;
  }

  /// Called as a full layout of [node] ends: the lanes hold the layout of
  /// what it holds again.
  void afterLayout(int node, {required bool kept, required bool clamped}) {
    final store = engine.store;
    store.memoState[node] =
        (store.memoState[node] & memoClamped) |
        switch (kept) {
          true => lanesKept,
          false => 0,
        } |
        switch (clamped) {
          true => lanesClamped,
          false => 0,
        };
  }

  /// Whether [node] is detached, which a resize of its height must not
  /// take as laid out.
  bool isDetached(int node) => engine.store.memoState[node] & detached != 0;

  /// Closes the container layout [open] returned [start] for. The outermost
  /// one lays out again, at the constraints its lanes hold, each box left
  /// detached inside it, exactly (no estimates), so what it holds is its
  /// own again. An inner one leaves that to it: a container measured, then
  /// laid out again at its final size, calls its items again too, and those
  /// that find the record their content was laid out for are not laid out
  /// at all.
  void settle(int start) {
    if (_open > 1) {
      _open--;
      return;
    }
    final store = engine.store;
    final block = engine.block;
    final deferral = engine.deferral;
    while (_detached.length > start) {
      final node = _detached.removeLast();
      final state = store.memoState[node];
      if (state & detached == 0) continue;
      final flags = store.cacheFlags[node];
      if (flags & LayoutStore.cacheValid == 0) continue;
      final clamped = state & lanesClamped != 0;
      final added = clamped && block.heightWithoutPercents.add(node);
      final active = deferral.active;
      final clampLeft = engine.clampLeft;
      final saved = _forced;
      deferral.active = false;
      engine.clampLeft = 0;
      _forced = node;
      block.layout(
        node,
        store.cacheWidth[node],
        forcedWidth: _given(store.cacheForcedWidth[node]),
        forcedHeight: _given(store.cacheForcedHeight[node]),
        containingHeight: _given(store.cacheContainingHeight[node]),
        shrinkToFit: flags & LayoutStore.cacheShrink != 0,
        bfcRoot: true,
        memo: true,
      );
      _forced = saved;
      engine.clampLeft = clampLeft;
      deferral.active = active;
      if (added) block.heightWithoutPercents.remove(node);
    }
    _open--;
  }

  static double? _given(double stored) => switch (stored.isNaN) {
    true => null,
    false => stored,
  };

  void _drop(int node) {
    final store = engine.store;
    store.memoBytes[node * LayoutStore.memoByteFields] = 0;
    store.memoState[node] &= ~(memoClamped | detached | sameContent);
    if (store.memoCaptionRoom.isNotEmpty) store.memoCaptionRoom.remove(node);
    if (store.memoEscapingReach.isNotEmpty) {
      store.memoEscapingReach.remove(node);
    }
  }

  /// Copies the lanes' record into the kept one.
  void _keep(int node) {
    final store = engine.store;
    final boxes = engine.arena.layoutBoxes;
    final out = store.memoOut;
    final at = node * LayoutStore.memoOutFields;
    out[at] = boxes[node * 4 + 2];
    out[at + 1] = boxes[node * 4 + 3];
    var index = at + 2;
    for (final lane in _lanes(store)) {
      out[index++] = lane[node];
    }
    final key = node * LayoutStore.memoKeyFields;
    final keys = store.memoKey;
    keys[key] = store.cacheWidth[node];
    keys[key + 1] = store.cacheForcedWidth[node];
    keys[key + 2] = store.cacheForcedHeight[node];
    keys[key + 3] = store.cacheContainingHeight[node];
    final bytes = node * LayoutStore.memoByteFields;
    final memoBytes = store.memoBytes;
    memoBytes[bytes] = store.cacheFlags[node];
    memoBytes[bytes + 1] = store.heightFlags[node];
    memoBytes[bytes + 2] = store.collapsesThrough[node];
    memoBytes[bytes + 3] = store.escapes[node];
    final state = store.memoState[node] & ~(memoClamped | sameContent);
    store.memoState[node] =
        state |
        switch (state & lanesClamped != 0) {
          true => memoClamped,
          false => 0,
        };
    _copyEntry(store.captionRoom, store.memoCaptionRoom, node);
    _copyEntry(store.escapingReach, store.memoEscapingReach, node);
  }

  /// Swaps the lanes' record of [node] with the kept one.
  void _swap(int node) {
    final store = engine.store;
    final boxes = engine.arena.layoutBoxes;
    final out = store.memoOut;
    final at = node * LayoutStore.memoOutFields;
    final width = boxes[node * 4 + 2];
    final height = boxes[node * 4 + 3];
    boxes[node * 4 + 2] = out[at];
    boxes[node * 4 + 3] = out[at + 1];
    out[at] = width;
    out[at + 1] = height;
    var index = at + 2;
    for (final lane in _lanes(store)) {
      final value = lane[node];
      lane[node] = out[index];
      out[index++] = value;
    }
    final key = node * LayoutStore.memoKeyFields;
    final keys = store.memoKey;
    var offset = 0;
    for (final lane in _keyLanes(store)) {
      final value = lane[node];
      lane[node] = keys[key + offset];
      keys[key + offset] = value;
      offset++;
    }
    final bytes = node * LayoutStore.memoByteFields;
    final memoBytes = store.memoBytes;
    offset = 0;
    for (final lane in _byteLanes(store)) {
      final value = lane[node];
      lane[node] = memoBytes[bytes + offset];
      memoBytes[bytes + offset] = value;
      offset++;
    }
    final state = store.memoState[node];
    store.memoState[node] =
        (state & ~(lanesClamped | memoClamped | detached)) |
        switch (state & memoClamped != 0) {
          true => lanesClamped,
          false => 0,
        } |
        switch (state & lanesClamped != 0) {
          true => memoClamped,
          false => 0,
        } |
        switch (state & (detached | sameContent)) {
          0 => detached,
          _ => 0,
        };
    _swapEntry(store.captionRoom, store.memoCaptionRoom, node);
    _swapEntry(store.escapingReach, store.memoEscapingReach, node);
  }

  /// The lanes of a box's own layout after its size, in the order of
  /// [LayoutStore.memoOut].
  static List<Float32List> _lanes(LayoutStore store) => [
    store.marginTop,
    store.marginBottom,
    store.marginTopNegative,
    store.marginBottomNegative,
    store.marginLeft,
    store.marginRight,
    store.baseline,
    store.lastBaseline,
    store.offsetX,
    store.offsetY,
    store.contentHeight,
    store.flowHeight,
    store.overflowRight,
    store.overflowBottom,
    store.contentRight,
    store.contentBottom,
    store.flowRight,
    store.flowBottom,
  ];

  /// The cache lanes, in the order of [LayoutStore.memoKey].
  static List<Float32List> _keyLanes(LayoutStore store) => [
    store.cacheWidth,
    store.cacheForcedWidth,
    store.cacheForcedHeight,
    store.cacheContainingHeight,
  ];

  /// The byte lanes, in the order of [LayoutStore.memoBytes].
  static List<Uint8List> _byteLanes(LayoutStore store) => [
    store.cacheFlags,
    store.heightFlags,
    store.collapsesThrough,
    store.escapes,
  ];

  static void _copyEntry<T>(Map<int, T> from, Map<int, T> to, int node) {
    switch (from[node]) {
      case final value?:
        to[node] = value;
      case null:
        if (to.isNotEmpty) to.remove(node);
    }
  }

  static void _swapEntry<T>(Map<int, T> lanes, Map<int, T> kept, int node) {
    if (lanes.isEmpty && kept.isEmpty) return;
    final now = lanes.remove(node);
    final other = kept.remove(node);
    if (other != null) lanes[node] = other;
    if (now != null) kept[node] = now;
  }

  static final Float32List _narrow = Float32List(1);

  static bool _same(double stored, double? wanted) {
    if (wanted == null) return stored.isNaN;
    _narrow[0] = wanted;
    return stored == _narrow[0];
  }
}
