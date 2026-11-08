import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A flex item with `overflow: clip` is no scroll container, so it keeps its
// automatic minimum size, its content's least width, as Chrome keeps it (an
// <img> clips by default, so a picture in a crowded row kept its width); a
// scroll container's minimum is nothing. The widths are headless Chrome's.
void main() {
  const css =
      'body { margin: 0 } '
      '.r { display: flex; width: 100px } '
      '.w { width: 200px; height: 10px }';

  double widthOf(String item) {
    final doc = layoutHtml(
      '<div class="r">$item<div class="w"></div></div>',
      css: css,
    );
    return doc.boxOf('i').width;
  }

  test('overflow: clip keeps its content width', () {
    expect(
      widthOf(
        '<div id="i" style="overflow:clip;width:60px">'
        '<div style="width:60px;height:10px"></div></div>',
      ),
      60,
    );
    expect(
      widthOf(
        '<div id="i" style="overflow-x:clip;width:60px">'
        '<div style="width:60px;height:10px"></div></div>',
      ),
      60,
    );
  });

  test('down to its content when that is narrower than its width', () {
    expect(
      widthOf(
        '<div id="i" style="overflow:clip;width:60px">'
        '<div style="width:40px;height:10px"></div></div>',
      ),
      40,
    );
  });

  test('overflow: hidden shrinks as far as the row asks', () {
    expect(
      widthOf(
        '<div id="i" style="overflow:hidden;width:60px">'
        '<div style="width:60px;height:10px"></div></div>',
      ),
      closeTo(23.08, 0.01),
    );
  });
}
