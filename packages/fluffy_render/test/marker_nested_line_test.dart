import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An outside list marker stands on the first baseline its item holds,
// wherever that line is. When the marker reaches higher above that baseline
// than the line stands below the top of the item's block that holds it,
// Chrome moves that block down by the difference. The block moves, not the
// line inside it. In 16px/20px Ahem the text reaches 15
// above the baseline and 5 below, and a 40px marker reaches 22 above it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument layout(String body, {String css = ''}) => layoutHtml(
    '<!DOCTYPE html>$body',
    css:
        'body { margin: 0 } ul { margin: 0; padding-left: 40px; '
        'font: 16px/20px Ahem } p { margin: 0 } '
        '.big li::marker { font-size: 40px } $css',
  );

  test('a tall marker moves the block holding the first line down', () {
    final doc = layout(
      '<ul class="big"><li id="a"><p id="p">x</p><p id="q">y</p></li></ul>',
    );
    expect(doc.boxOf('p').y, 7);
    expect(doc.boxOf('q').y, 27);
    expect(doc.boxOf('a').height, 47);
  });

  test('the border and padding above the line count', () {
    final doc = layout(
      '<ul class="big"><li id="a"><div id="d" '
      'style="border:1px solid;padding:2px">x</div></li></ul>',
    );
    // The line's baseline is 1 + 2 + 15 = 18 below the block's top.
    expect(doc.boxOf('d').y, 4);
    expect(doc.boxOf('a').height, 30);
  });

  test('a line of smaller text in a block stands under a plain marker', () {
    final doc = layout(
      '<ul><li id="a"><p id="p" style="font-size:8px">x</p></li></ul>',
    );
    // 8px Ahem in a 20px line has its baseline 6 + 6 = 12 down.
    expect(doc.boxOf('p').y, 3);
    expect(doc.boxOf('a').height, 23);
  });

  test('the item own line after an empty block is raised too', () {
    final doc = layout(
      '<ul class="big"><li id="a"><div style="height:6px"></div>x</li></ul>',
    );
    expect(doc.boxOf('a').height, 33);
  });
}
