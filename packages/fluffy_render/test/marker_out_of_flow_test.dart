import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// When an outside marker reaches higher than the first line of its item,
// Chrome moves that line down rather than making it taller from its top.
// Floats and absolutely positioned boxes met on the line move down with
// it. In 16px/20px Ahem the text reaches 15 above the baseline, and a 40px
// marker reaches 22, so the line moves down 7.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument layout(String item) => layoutHtml(
    '<!DOCTYPE html><ul><li id="li">$item</li></ul>',
    css:
        'body { margin: 0 } ul { margin: 0; padding-left: 40px; '
        'font: 16px/20px Ahem } li::marker { font-size: 40px } '
        '.a { position: absolute; width: 4px; height: 4px } '
        '.f { float: left; width: 20px; height: 10px }',
  );

  test('an absolutely positioned box on the line moves down with it', () {
    final doc = layout('<span class="a" id="t"></span>x');
    expect(doc.boxOf('t').y, 7);
    expect(doc.boxOf('li').height, 27);
  });

  test('a float before the text or on the line moves down with it', () {
    expect(layout('<span class="f" id="t"></span>x').boxOf('t').y, 7);
    expect(layout('x<span class="f" id="t"></span>').boxOf('t').y, 7);
  });

  test('a line taller than the marker does not move', () {
    final doc = layout(
      '<span id="t" style="display:inline-block;height:30px;width:5px">'
      '</span>x',
    );
    expect(doc.boxOf('t').y, 0);
    expect(doc.boxOf('li').height, 35);
  });

  test('a box in an item with no line stands under the marker line', () {
    final doc = layout('<span class="a" id="t"></span>');
    expect(doc.boxOf('t').y, 7);
    expect(doc.boxOf('li').height, 27);
  });
}
