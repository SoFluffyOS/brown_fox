import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An absolutely positioned box with neither left nor right shrinks to fit
// the room its containing block has right of its static position, as
// Chrome sizes it: it took the whole width and ran past the block
// (ghpricing's hidden testimonial texts, 1248px wide where Chrome has
// 624). The sizes are headless Chrome's.
void main() {
  const css =
      'body { margin: 0; font: 16px/20px sans-serif } '
      '.cb { position: relative; width: 300px; height: 100px } '
      '.ab { position: absolute }';
  const text = 'word word word word word word word word word word word word';

  test('static position 100px in: 200px of room', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><div class="cb"><div style="padding-left:100px">'
      '<div id="a" class="ab">$text</div></div></div>',
      css: css,
    );
    expect((doc.boxOf('a').x, doc.boxOf('a').width), (100, 200));
  });

  test('a right inset still measures from the edges', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><div class="cb"><div style="margin-left:50px">'
      '<div id="a" class="ab" style="right:0">$text</div></div></div>',
      css: css,
    );
    expect(doc.boxOf('a').width, 300);
  });
}
