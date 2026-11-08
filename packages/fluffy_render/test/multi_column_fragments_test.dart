import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A block with a background, border and padding is split between the
// columns of a multi-column container as Chrome slices it: its lines go on
// in the next column, each column shows its stretch of the box, the first
// alone with the top border and the last alone with the bottom one, and the
// columns balance with its edges counted. Each line is a 10 by 20 box and a
// break; sizes and colours are headless Chrome's.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css =
      'body { margin: 0 } '
      '.c { font-size: 0; width: 200px; column-gap: 16px; columns: 2 } '
      '.b { display: inline-block; width: 10px; height: 20px; '
      'vertical-align: top; background: #888888 } '
      '.w { background: #ccffcc; border: 2px solid #008800; padding: 5px }';

  final lines = [
    for (var index = 0; index < 6; index++) '<span class="b"></span><br>',
  ].join();

  test('the box is cut between the columns and sliced', () async {
    final doc = layoutHtml(
      '<div class="c" id="c"><div class="w" id="w">$lines</div></div>',
      css: css,
      width: 220,
      height: 100,
    );
    expect(doc.boxOf('c').height, 67);
    final wrapper = doc.boxOf('w');
    expect((wrapper.width, wrapper.height), (200, 67));
    final px = await renderPixels(doc, width: 220, height: 100);
    // The first column: the top border, no bottom one.
    expect(px.at(50, 0), 0xFF008800);
    expect(px.at(50, 66), 0xFFCCFFCC);
    // The second: no top border, the bottom one.
    expect(px.at(150, 0), 0xFFCCFFCC);
    expect(px.at(150, 66), 0xFF008800);
    // Its sides in both.
    expect(px.at(0, 30), 0xFF008800);
    expect(px.at(108, 30), 0xFF008800);
  });
}
