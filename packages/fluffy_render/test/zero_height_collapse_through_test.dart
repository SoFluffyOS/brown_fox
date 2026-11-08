import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An empty block of a set height of 0 lets its margins collapse through it
// as one of auto height does (CSS 2.1 8.3.1: zero or auto height), so the
// margins before and after it meet, as Chrome collapses them (aljazeera's
// loading cards: an empty `height: 0` heading put 20px more between its
// neighbours). The numbers are headless Chrome's.
void main() {
  const css =
      'body { margin: 0 } '
      '.c { width: 300px; padding-top: 1px } '
      '.a { height: 25px; margin-bottom: 20px } '
      '.p { height: 15px; margin-top: 16px }';

  for (final (name, style, top) in [
    ('height: 0', 'height:0', 46.0),
    ('height: 0 and a top margin', 'height:0;margin-top:30px', 56.0),
    (
      'height: 0 with border-box sizing',
      'height:0;box-sizing:border-box',
      46.0,
    ),
  ]) {
    test('$name collapses through', () {
      final doc = layoutHtml(
        '<div class="c"><div class="a"></div>'
        '<div id="z" style="$style;margin-bottom:20px"></div>'
        '<div id="p" class="p"></div></div>',
        css: css,
      );
      expect(doc.boxOf('p').y, top);
    });
  }

  test('a min-height keeps it from collapsing through', () {
    final doc = layoutHtml(
      '<div class="c"><div class="a"></div>'
      '<div style="height:0;min-height:1px;margin-bottom:20px"></div>'
      '<div id="p" class="p"></div></div>',
      css: css,
    );
    expect(doc.boxOf('p').y, 67);
  });
}
