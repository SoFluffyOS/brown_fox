import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An inside marker whose item starts with a block, or holds nothing, has
// no line of text to stand on. Chrome gives it a line of its own above
// the block, as tall as a line of the item's text or the marker, whichever
// reaches further. In 16px/20px Ahem a line is 20 tall, its baseline 15
// down, and a 40px marker reaches 22 above it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument layout(String item, {String css = ''}) => layoutHtml(
    '<!DOCTYPE html><ul><li id="li">$item</li></ul>',
    css:
        'body { margin: 0 } ul { margin: 0; padding-left: 40px; '
        'font: 16px/20px Ahem; list-style-position: inside } '
        'p { margin: 0 } $css',
  );

  test('a block first stands below the marker line', () {
    final doc = layout('<p id="p">x</p>');
    expect(doc.boxOf('p').y, 20);
    expect(doc.boxOf('li').height, 40);
    final margin = layout('<p id="p" style="margin-top:10px">x</p>');
    expect(margin.boxOf('p').y, 30);
  });

  test('a tall marker makes its line as tall', () {
    final doc = layout(
      '<p id="p">x</p>',
      css: 'li::marker { font-size: 40px }',
    );
    expect(doc.boxOf('p').y, 27);
  });

  test('an empty item is a marker line tall', () {
    expect(layout('').boxOf('li').height, 20);
  });

  test('text before the block keeps the marker on its line', () {
    final doc = layout('x<p id="p">y</p>');
    expect(doc.boxOf('p').y, 20);
    expect(doc.boxOf('li').height, 40);
  });
}
