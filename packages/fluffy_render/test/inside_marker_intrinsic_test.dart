import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An inside list marker (a summary's disclosure triangle, a bullet with
// list-style-position: inside) takes room at the start of the first line,
// and a shrink-to-fit box around it counts that room, as Chrome counts it:
// the box was as wide as the text alone, so the text wrapped under the
// marker (openprops' "CSS" and "PostCSS" summaries, two lines each). The
// marker widths are Chrome's: 1.06em for a disclosure triangle, and for a
// bullet an em and a pixel past a third of the font's whole-pixel ascent:
// 21px in 16px Ahem, whose ascent is 13.
void main() {
  const css =
      'body { margin: 0; font: 16px/24px sans-serif } '
      '.s { display: inline-block; vertical-align: top } '
      'ul { list-style-position: inside; margin: 0; padding: 0 }';

  test('a summary in a shrink-to-fit box stays on one line', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><div class="s" id="a"><details><summary>CSS</summary>'
      'x</details></div><div class="s" id="t">CSS</div>',
      css: css,
    );
    expect(doc.boxOf('a').width, closeTo(doc.boxOf('t').width + 16.96, 0.01));
    expect(doc.boxOf('a').height, 24);
  });

  test('an inside bullet in a shrink-to-fit box stays on one line', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><div class="s" id="a"><ul><li>CSS</li></ul></div>'
      '<div class="s" id="t">CSS</div>',
      css: css,
    );
    expect(doc.boxOf('a').width, closeTo(doc.boxOf('t').width + 21, 0.01));
    expect(doc.boxOf('a').height, 24);
  });
}
