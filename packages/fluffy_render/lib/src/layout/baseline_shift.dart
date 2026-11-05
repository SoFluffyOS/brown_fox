import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/text/inline_metrics.dart';

/// How far `vertical-align` raises an inline box off its parent's
/// baseline, as Chrome works it out.
abstract final class BaselineShift {
  /// How far [node], in [style], stands above the baseline, or `null` when
  /// it stays on it.
  static double? of(LayoutEngine engine, int node, ComputedStyle style) {
    final kind = style.kindOf(Prop.verticalAlign);
    if (kind == ValueKind.length) {
      // A percentage is of the box's own line height.
      final lineHeight = engine.text.freshBoxes.lineHeight(style);
      final shift = LayoutUnit.truncate(
        style.lengthOf(Prop.verticalAlign, lineHeight),
      );
      return switch (shift == 0) {
        true => null,
        false => shift,
      };
    }
    final keyword = style.keywordOf(Prop.verticalAlign);
    if (keyword != Kw.superscript && keyword != Kw.subscript) return null;
    final parent = engine.arena.flatParent(node);
    final parentSize = switch (parent == DocumentArena.noNode) {
      true => style.fontSize,
      false => engine.style(parent).fontSize,
    };
    // The pixel Chrome adds is one of the screen's.
    final pixel = 1 / LayoutUnit.deviceScale;
    return switch (keyword) {
      Kw.superscript => LayoutUnit.truncate(parentSize / 3 + pixel),
      _ => -LayoutUnit.truncate(parentSize / 5 + pixel),
    };
  }
}
