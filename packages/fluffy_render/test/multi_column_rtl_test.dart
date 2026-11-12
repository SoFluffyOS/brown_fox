import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A right-to-left multi-column container sets its first column at the right
// and the next ones leftwards, as Chrome lays them out. 3 columns 193.33px
// wide, 20px apart, of 20px lines.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument layout(String inner) => layoutHtml(
    '<!DOCTYPE html><div id="c" dir="rtl">$inner</div>',
    css:
        'body { margin: 0 } #c { columns: 3; column-gap: 20px; '
        'width: 620px; font: 10px/20px Ahem } p { margin: 0; '
        'break-inside: avoid }',
  );

  test('the first column stands at the right', () {
    final doc = layout('<p id="a">one</p><p id="b">two</p><p id="d">x</p>');
    expect(doc.boxOf('a').x, closeTo(426.67, 0.01));
    expect(doc.boxOf('b').x, closeTo(213.33, 0.01));
    expect(doc.boxOf('d').x, 0);
    expect(doc.boxOf('c').height, 20);
  });

  test('a paragraph split between columns spans them leftwards', () {
    final doc = layout(
      '<p id="a" style="break-inside:auto">${'line<br>' * 3}line</p>',
    );
    expect(doc.boxOf('a').x, closeTo(213.33, 0.01));
    expect(doc.boxOf('a').width, closeTo(406.67, 0.01));
  });
}
