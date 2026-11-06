import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// The first formatted line is written in the `text-transform` of its
/// `::first-line` style, and the lines after it are not. Ahem draws "p" as
/// a box below the baseline only and "P" as a whole em box, so a capital
/// shows ink above the baseline.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the first line is in capitals, the next line is not', () async {
    final doc = layoutHtml(
      '<p id="p" style="width:50px;font:20px/20px Ahem;margin:0;color:#000">'
      'pp pp</p>',
      css: '#p::first-line { text-transform: uppercase }',
    );
    final pixels = await renderPixels(doc, width: 60, height: 40);
    // Above the baseline of each line, 16px down its 20px.
    expect(pixels.inkIn(0, 2, 40, 14), greaterThan(300));
    expect(pixels.inkIn(0, 22, 40, 34), 0);
    expect(pixels.inkIn(0, 37, 40, 40), greaterThan(60));
  });
}
