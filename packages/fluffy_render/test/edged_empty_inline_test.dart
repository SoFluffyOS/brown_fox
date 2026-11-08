import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An inline box with nothing in it but a margin, border or padding at its
// start or end makes a line between two blocks, as Chrome makes one (CSS
// 2.1 treats a line as empty only when its inline boxes have no inline
// margins, borders or paddings); one without them takes no room. The
// sizes are headless Chrome's.
void main() {
  const css = 'body { margin: 0; font: 16px/20px sans-serif }';

  String page(String span) =>
      '<div id="c"><div style="height:30px"></div>$span<div id="b">b</div>'
      '</div>';

  for (final (name, span) in [
    ('padding', '<span style="padding:0 4px"></span>'),
    ('border', '<span style="border-left:1px solid"></span>'),
    ('margin', '<span style="margin-right:3px"></span>'),
  ]) {
    test('an empty inline box with an inline $name makes a line', () {
      final doc = layoutHtml(page(span), css: css);
      expect(doc.boxOf('b').y, 50);
      expect(doc.boxOf('c').height, 70);
    });
  }

  test('an empty inline box with only vertical padding makes none', () {
    final doc = layoutHtml(
      page('<span style="padding:4px 0;border-top:2px solid"></span>'),
      css: css,
    );
    expect(doc.boxOf('b').y, 30);
    expect(doc.boxOf('c').height, 50);
  });
}
