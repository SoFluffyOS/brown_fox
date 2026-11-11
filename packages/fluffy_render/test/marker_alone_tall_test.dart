import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A list item with no line and no block in it gives its outside marker a
// line of its own. Chrome makes that line as tall as the marker reaches
// above the baseline, plus the text's depth below it. An item holding a
// block, even an empty one, keeps the item's own line height for it. In
// 16px/20px Ahem the text reaches 15 above the baseline and 5 below, and a
// 40px marker reaches 22 above it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an item with no line gives a tall marker a line as tall', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><ul><li id="a"></li><li id="b"> </li>'
      '<li id="c"><div></div></li></ul>',
      css:
          'body { margin: 0 } ul { margin: 0; padding-left: 40px; '
          'font: 16px/20px Ahem } li::marker { font-size: 40px }',
    );
    expect(doc.boxOf('a').height, 27);
    expect(doc.boxOf('b').height, 27);
    expect(doc.boxOf('c').height, 20);
  });
}
