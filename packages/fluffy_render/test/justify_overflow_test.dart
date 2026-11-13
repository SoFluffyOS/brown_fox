import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

ui.Rect _bounds(FluffyDocument page, String id) => ClientRects(
  page.layout,
).of(page.byId(id)).reduce((all, rect) => all.expandToInclude(rect));

/// A justified paragraph holding a word wider than its block still
/// justifies every line it wraps in the block, and leaves the wide word's
/// line and its last line as they are, as in Chrome (probe t1002 o / p).
/// Ahem letters and spaces are 10px wide on 10px lines; the block is 100px
/// wide, 100px from the left.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const block =
      'font:10px/10px Ahem;width:100px;margin-left:100px;text-align:justify';

  /// The bounds of the first line's `XX XX`, the 150px word, the third
  /// line's `XX XX XX` and the last line's `XX XX XX`, in a block of
  /// [style].
  List<ui.Rect> rects(String style) {
    final page = layoutHtml(
      '<div style="$block;$style"><span id="a">XX XX</span> '
      '<span id="w">XXXXXXXXXXXXXXX</span> <span id="b">XX XX XX</span> '
      '<span id="c">XX XX XX</span></div>',
      css: 'body { margin: 0 }',
    );
    return [
      for (final id in ['a', 'w', 'b', 'c']) _bounds(page, id),
    ];
  }

  void expectEdges(List<ui.Rect> actual, List<(double, double)> expected) {
    for (var index = 0; index < expected.length; index++) {
      final (left, right) = expected[index];
      expect(actual[index].left, closeTo(left, 0.01), reason: 'left $index');
      expect(actual[index].right, closeTo(right, 0.01), reason: 'right $index');
    }
  }

  test('the wrapped lines around a wide word are justified', () {
    expectEdges(rects(''), [(100, 200), (100, 250), (100, 200), (100, 180)]);
  });

  test('right to left too, the wide word overflowing left', () {
    expectEdges(rects('direction:rtl'), [
      (100, 200),
      (50, 200),
      (100, 200),
      (120, 200),
    ]);
  });
}
