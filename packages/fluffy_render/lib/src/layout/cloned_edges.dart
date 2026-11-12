import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/layout_store.dart';

/// The edges of inline boxes under `box-decoration-break: clone`, which
/// Chrome draws whole on every line a box is broken over. Each line that a
/// piece of the box starts has room for its start; the end of a piece that
/// a line break ends does not count when the line is fitted, as in Chrome,
/// and stands past the line where the words fill it, so it is not written.
///
/// The text engine knows nothing of the starts, so the paragraph is written
/// again with them as room glued to the text after each place a line starts
/// inside such a box, until the lines start where they were written.
final class ClonedEdges {
  ClonedEdges([this.breaks = const {}]);

  /// Where lines start inside cloned boxes, as offsets into the paragraph
  /// written without these edges.
  final Set<int> breaks;

  final List<({ComputedStyle style, double start})> _open = [];

  /// The paragraph offsets of the characters written for the edges, in
  /// order.
  final List<int> written = [];

  /// The cloned boxes whose edges were written as room.
  final Set<int> nodes = {};

  /// Whether text written now may need edges written into it.
  bool get isActive => breaks.isNotEmpty && _open.isNotEmpty;

  /// How many characters the edges added so far.
  int get shift => written.length;

  /// The edges written from paragraph offset [begin] on, counted from it.
  List<int> roomsSince(int begin) {
    if (written.isEmpty || written.last < begin) return const [];
    return [
      for (final at in written)
        if (at >= begin) at - begin,
    ];
  }

  /// Opens the cloned box [node] in [style], whose start edge is [start]
  /// across.
  void open(int node, ComputedStyle style, double start) {
    nodes.add(node);
    _open.add((style: style, start: start));
  }

  void close() => _open.removeLast();

  /// The starts of the open boxes, outermost first.
  Iterable<(ComputedStyle, double)> get starts sync* {
    for (final box in _open) {
      if (box.start > 0) yield (box.style, box.start);
    }
  }

  /// Where lines of [paragraph] start inside the boxes of [nodes], as
  /// offsets into the paragraph written without the edges at [written].
  static Set<int> lineStarts(
    ui.Paragraph paragraph,
    List<InlineBoxRange> boxes,
    Set<int> nodes,
    List<int> written,
  ) {
    final starts = <int>{};
    for (final box in boxes) {
      if (!nodes.contains(box.node) || box.end - box.start < 2) continue;
      final first = paragraph.getLineNumberAt(box.start);
      final last = paragraph.getLineNumberAt(box.end - 1);
      if (first == null || last == null || first == last) continue;
      var line = first;
      for (var offset = box.start + 1; offset < box.end; offset++) {
        final at = paragraph.getLineNumberAt(offset);
        if (at == null || at <= line) continue;
        line = at;
        starts.add(offset - _countBefore(written, offset));
      }
    }
    return starts;
  }

  static int _countBefore(List<int> sorted, int offset) {
    var low = 0;
    var high = sorted.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (sorted[middle] < offset) {
        low = middle + 1;
        continue;
      }
      high = middle;
    }
    return low;
  }
}
