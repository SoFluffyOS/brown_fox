import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

ui.Rect _bounds(FluffyDocument page, String id) => ClientRects(
  page.layout,
).of(page.byId(id)).reduce((all, rect) => all.expandToInclude(rect));

/// The lines of a paragraph holding a word wider than its block stand in
/// the block as `text-align` puts them, not in the wider width the
/// paragraph is laid out at, and the wide line starts at the block's start
/// edge, as in Chrome (probe t992). Ahem letters are 10px wide on 10px
/// lines; the block is 100px wide, 100px from the left.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const block = 'font:10px/10px Ahem;width:100px;margin-left:100px';

  /// The left edges of the first line's `XX XX`, the 150px word and the
  /// last line's `XXX` in a block of [style].
  List<double> lefts(String style) {
    final page = layoutHtml(
      '<div style="$block;$style"><span id="a">XX XX</span> '
      '<span id="w">XXXXXXXXXXXXXXX</span> <span id="b">XXX</span></div>',
      css: 'body { margin: 0 }',
    );
    return [
      for (final id in ['a', 'w', 'b']) _bounds(page, id).left,
    ];
  }

  void expectLefts(List<double> actual, List<double> expected) {
    for (var index = 0; index < expected.length; index++) {
      expect(actual[index], closeTo(expected[index], 0.01), reason: '$index');
    }
  }

  test('rtl short lines stand on the side text-align names', () {
    expectLefts(lefts('direction:rtl;text-align:left'), [100, 50, 100]);
    expectLefts(lefts('direction:rtl;text-align:end'), [100, 50, 100]);
    expectLefts(lefts('direction:rtl;text-align:center'), [125, 50, 135]);
  });

  test('ltr short lines too, the wide line from the left', () {
    expectLefts(lefts('text-align:right'), [150, 100, 170]);
    expectLefts(lefts('text-align:center'), [125, 100, 135]);
  });

  test('a wide inline block of a left-aligned rtl block ends at the right', () {
    final page = layoutHtml(
      '<div dir="rtl" style="$block;text-align:left"><span id="a">XX XX'
      '</span> <span id="i" style="display:inline-block;width:130px;'
      'height:10px"></span> <span id="b">XXX</span></div>',
      css: 'body { margin: 0 }',
    );
    expect(_bounds(page, 'i').left, closeTo(70, 0.01));
    expect(_bounds(page, 'a').left, closeTo(100, 0.01));
  });

  test('rtl right-aligned and ltr left-aligned lines stay', () {
    expectLefts(lefts('direction:rtl'), [150, 50, 170]);
    expectLefts(lefts(''), [100, 100, 100]);
  });
}
