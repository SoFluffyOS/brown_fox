import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';

/// The top margin [node] ends up with once the margins of the first children
/// that collapse into it are counted. Float placement needs it before the
/// block is laid out, because that margin moves the block's border edge, and
/// every float inside it starts there.
double collapsedTopMargin(
  LayoutEngine engine,
  int node,
  double ownMargin,
  double width,
) {
  var positive = math.max(ownMargin, 0.0);
  var negative = math.min(ownMargin, 0.0);
  var current = node;
  while (true) {
    final style = engine.style(current);
    if (!_joinsFirstChild(style)) break;
    final box = BoxMetrics(style, width);
    if (box.borderTop + box.paddingTop > 0) break;
    final first = _firstBlockChild(engine, current);
    if (first == DocumentArena.noNode) break;
    final margin = BoxMetrics(engine.style(first), width).marginTop;
    positive = math.max(positive, margin);
    negative = math.min(negative, margin);
    current = first;
  }
  return positive + negative;
}

/// The first in-flow block child of [node] when nothing but floats,
/// out-of-flow boxes and blank text comes before it.
int firstBlockChild(LayoutEngine engine, int node) =>
    _firstBlockChild(engine, node);

/// The last in-flow block child of [node] when nothing but floats,
/// out-of-flow boxes and blank text comes after it.
int lastBlockChild(LayoutEngine engine, int node) {
  final arena = engine.arena;
  if (arena.pseudoNodes.isNotEmpty &&
      arena.pseudoOf(node, before: false) != DocumentArena.noNode) {
    return DocumentArena.noNode;
  }
  var result = DocumentArena.noNode;
  var child = arena.flatFirstChild(node);
  while (child != DocumentArena.noNode) {
    final next = arena.flatNextSibling(child);
    if (!arena.isElement(child)) {
      if (!engine.isCollapsibleBlank(child)) result = DocumentArena.noNode;
      child = next;
      continue;
    }
    switch (engine.classify(child)) {
      case FlowKind.skip || FlowKind.outOfFlow || FlowKind.floated:
        break;
      case FlowKind.inline:
        result = DocumentArena.noNode;
      case FlowKind.block:
        result = child;
    }
    child = next;
  }
  return result;
}

bool _joinsFirstChild(ComputedStyle style) {
  final display = style.display;
  final isFlow = display == Kw.block || display == Kw.listItem;
  return isFlow && !style.clipsContent;
}

/// The first in-flow block child of [node] when nothing but floats,
/// out-of-flow boxes and blank text comes before it.
int _firstBlockChild(LayoutEngine engine, int node) {
  final arena = engine.arena;
  final hasPseudo = arena.pseudoNodes.isNotEmpty;
  if (hasPseudo && arena.pseudoOf(node, before: true) != DocumentArena.noNode) {
    return DocumentArena.noNode;
  }
  var child = arena.flatFirstChild(node);
  while (child != DocumentArena.noNode) {
    final next = arena.flatNextSibling(child);
    if (!arena.isElement(child)) {
      if (!engine.isCollapsibleBlank(child)) return DocumentArena.noNode;
      child = next;
      continue;
    }
    switch (engine.classify(child)) {
      case FlowKind.skip || FlowKind.outOfFlow || FlowKind.floated:
        child = next;
      case FlowKind.inline:
        return DocumentArena.noNode;
      case FlowKind.block:
        final cleared = engine.style(child).clearSide != Kw.none;
        if (cleared) return DocumentArena.noNode;
        return child;
    }
  }
  return DocumentArena.noNode;
}
