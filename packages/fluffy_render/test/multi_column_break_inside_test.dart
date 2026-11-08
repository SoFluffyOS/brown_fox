import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A block with break-inside: avoid, avoid-column, or the legacy
// page-break-inside: avoid, is kept whole in one column of a multi-column
// container, its lines with it, and the columns grow to hold it, as Chrome
// keeps it. Each line is a 10 by 20 box and a break; the sizes are headless
// Chrome's.
void main() {
  const css =
      'body { margin: 0 } '
      '.c { font-size: 0; width: 200px; column-gap: 16px; columns: 2 } '
      '.b { display: inline-block; width: 10px; height: 20px; '
      'vertical-align: top }';

  final lines = [
    for (var index = 0; index < 6; index++) '<span class="b"></span><br>',
  ].join();

  for (final rule in [
    'break-inside:avoid',
    'break-inside:avoid-column',
    'page-break-inside:avoid',
  ]) {
    test('$rule keeps the block whole', () {
      final doc = layoutHtml(
        '<div class="c" id="c"><div id="w" style="$rule">$lines</div></div>',
        css: css,
      );
      final wrapper = doc.boxOf('w');
      expect(doc.boxOf('c').height, 120);
      expect((wrapper.x, wrapper.width, wrapper.height), (0, 92, 120));
    });
  }
}
