import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/margin_escape.dart';

/// In quirks mode the margin a browser gives a paragraph, heading or list by
/// default does not apply above the first or below the last block in a body
/// or table cell.
abstract final class QuirkMargins {
  /// Zeroes the margins of [metrics] that quirks mode drops from [node].
  static void apply(
    LayoutEngine engine,
    int node,
    ComputedStyle style,
    BoxMetrics metrics,
  ) {
    if (!engine.styles.quirksMode) return;
    final defaultEms = _defaultEms(engine.arena.tagAtom[node]);
    if (defaultEms == 0) return;
    final arena = engine.arena;
    final parent = arena.flatParent(node);
    if (parent == DocumentArena.noNode) return;
    final parentTag = arena.tagAtom[parent];
    final inQuirkContainer =
        parentTag == Atoms.body ||
        parentTag == Atoms.td ||
        parentTag == Atoms.th;
    if (!inQuirkContainer) return;
    final fromUserAgent = defaultEms * style.fontSize;
    final dropsTop =
        metrics.marginTop > 0 &&
        (metrics.marginTop - fromUserAgent).abs() < 0.01 &&
        firstBlockChild(engine, parent, skipEmpty: true) == node;
    if (dropsTop) metrics.marginTop = 0;
    final dropsBottom =
        metrics.marginBottom > 0 &&
        (metrics.marginBottom - fromUserAgent).abs() < 0.01 &&
        lastBlockChild(engine, parent, skipEmpty: true) == node;
    if (dropsBottom) metrics.marginBottom = 0;
  }

  /// The vertical margin the browser's own style gives a [tag], in ems.
  static double _defaultEms(int tag) => switch (tag) {
    Atoms.p ||
    Atoms.ul ||
    Atoms.ol ||
    Atoms.dl ||
    Atoms.blockquote ||
    Atoms.pre ||
    Atoms.h3 => 1,
    Atoms.h1 => 0.67,
    Atoms.h2 => 0.83,
    Atoms.h4 => 1.33,
    Atoms.h5 => 1.67,
    Atoms.h6 => 2.33,
    _ => 0,
  };
}
