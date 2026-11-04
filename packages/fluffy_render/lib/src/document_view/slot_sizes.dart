import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/layout.dart';

/// What lays out the widgets standing in for elements: the render object
/// that holds them.
abstract interface class SlotLayouter {
  /// The size of the slot of [node] for layout to place, or `null` when
  /// [node] has none.
  ReplacedBox? measureSlot(int node);

  /// Whether [node] is a block slot, which fills the width of its line.
  bool isBlockSlot(int node);

  /// The height of the block slot of [node] laid out [width] wide.
  double? slotHeightAt(int node, double width);

  /// The baseline of the inline slot of [node], below its top.
  double? slotBaseline(int node);
}

/// Sizes the elements a host draws widgets for as replaced boxes, and every
/// other element as [ReplacedSizes] does.
final class SlotSizes extends ReplacedSizes {
  SlotSizes();

  /// The render object laying the widgets out, once there is one.
  SlotLayouter? layouter;

  @override
  ReplacedBox? measure(DocumentArena arena, int node, ComputedStyle style) {
    if (layouter?.measureSlot(node) case final box?) return box;
    return super.measure(arena, node, style);
  }

  @override
  bool fillsContainer(DocumentArena arena, int node) =>
      (layouter?.isBlockSlot(node) ?? false) ||
      super.fillsContainer(arena, node);

  @override
  double? heightAt(DocumentArena arena, int node, double width) =>
      layouter?.slotHeightAt(node, width);

  @override
  double? baselineOf(DocumentArena arena, int node) =>
      layouter?.slotBaseline(node);
}
