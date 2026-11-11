import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

String _items(int count, {String style = 'height:20px'}) => [
  for (var index = 0; index < count; index++)
    '<div id="i$index" style="$style">$index</div>',
].join();

String _box(FluffyDocument document, String id) {
  final box = document.layout.borderBoxInDocument(document.byId(id));
  return '${box.left.round()},${box.top.round()} '
      '${box.width.round()}x${box.height.round()}';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('column-count shares the children out in balanced columns', () {
    final document = layoutHtml(
      '<div id="m" style="column-count:3;column-gap:30px">${_items(6)}</div>'
      '<p id="after" style="margin:0;height:5px"></p>',
      width: 300,
    );
    // Each column is (300 - 2 * 30) / 3 = 80 wide and holds two children.
    expect(_box(document, 'i0'), '0,0 80x20');
    expect(_box(document, 'i1'), '0,20 80x20');
    expect(_box(document, 'i2'), '110,0 80x20');
    expect(_box(document, 'i3'), '110,20 80x20');
    expect(_box(document, 'i5'), '220,20 80x20');
    expect(_box(document, 'm'), '0,0 300x40');
    expect(_box(document, 'after'), '0,40 300x5');
  });

  test('column-width makes as many columns as fit, with a 1em gap', () {
    final document = layoutHtml(
      '<div id="m" style="columns:100px">${_items(9)}</div>',
      width: 330,
    );
    // (330 + 10) / (100 + 10) fits 3; each is (330 - 2 * 10) / 3 wide.
    expect(_box(document, 'i3'), '113,0 103x20');
    expect(_box(document, 'i8'), '227,40 103x20');
    expect(_box(document, 'm'), '0,0 330x60');
  });

  test('a child too tall for its column is sliced into the next', () {
    final document = layoutHtml(
      '<div id="m" style="column-count:2;column-gap:0">'
      '<div id="a" style="height:50px"></div>'
      '<div id="b" style="height:10px"></div>'
      '<div id="c" style="height:10px"></div>'
      '<div id="d" style="height:10px"></div></div>',
      width: 200,
    );
    // As in Chrome: the first child spans both columns, 40px of it in the
    // first and 10px in the second, which the others follow.
    expect(_box(document, 'a'), '0,0 200x40');
    expect(_box(document, 'b'), '100,10 100x10');
    expect(_box(document, 'd'), '100,30 100x10');
    expect(_box(document, 'm'), '0,0 200x40');
  });

  test('one column, or none asked for, lays out as a plain block', () {
    final document = layoutHtml(
      '<div id="m" style="columns:400px">${_items(2)}</div>',
      width: 300,
    );
    expect(_box(document, 'i1'), '0,20 300x20');
  });

  test('a margin does not collapse through a multi-column box', () {
    final document = layoutHtml(
      '<div id="m" style="column-count:2">'
      '<div id="a" style="margin-top:15px;height:10px"></div></div>',
      width: 200,
    );
    // The child's margin stays inside the box, which it does not move
    // down and which is at least as tall.
    expect(document.boxOf('m').y, 0);
    expect(document.boxOf('m').height, greaterThanOrEqualTo(15));
  });

  test('every column is painted, past the painter\'s early exit', () async {
    const red = 'height:10px;background:#ff0000';
    final document = layoutHtml(
      '<div style="column-count:2;column-gap:0">'
      '${_items(100, style: red)}</div>',
      width: 200,
      height: 600,
    );
    final pixels = await renderPixels(document, width: 200, height: 600);
    expect(pixels.at(50, 495), 0xFFFF0000);
    expect(pixels.at(150, 5), 0xFFFF0000);
    expect(pixels.at(150, 495), 0xFFFF0000);
    expect(pixels.at(150, 505), 0xFFFFFFFF);
  });

  test('a hit in a later column finds its child', () {
    final document = layoutHtml(
      '<div style="column-count:2;column-gap:0">${_items(4)}</div>',
      width: 200,
    );
    final hits = InteractionController(document);
    expect(hits.hitTest(150, 25, 0), document.byId('i3'));
  });

  test('viewport-first layout lays the columns out whole', () {
    final html =
        '<div style="height:900px"></div>'
        '<div id="m" style="column-count:2">${_items(200)}</div>';
    final lazy = layoutHtml(html, width: 200, height: 300);
    lazy.pump(200, 300, visibleBottom: 300);
    final full = layoutHtml(html, width: 200, height: 300);
    for (final id in ['i0', 'i100', 'i199', 'm']) {
      lazy.layoutFor(lazy.byId(id));
      expect(_box(lazy, id), _box(full, id), reason: id);
    }
  });

  test('inline blocks on lines of their own are shared out between the '
      'columns', () {
    final doc = layoutHtml(
      '<div id="c" style="column-count:2;column-gap:0;width:400px">'
      '<div id="a" style="display:inline-block;width:100%;height:20px"></div> '
      '<div id="b" style="display:inline-block;width:100%;height:20px"></div> '
      '<div id="d" style="display:inline-block;width:100%;height:20px"></div> '
      '<div id="e" style="display:inline-block;width:100%;height:20px"></div>'
      '</div>',
    );
    expect(doc.boxOf('a').x, 0);
    expect(doc.boxOf('d').x, 200);
    expect(doc.boxOf('d').y, doc.boxOf('a').y);
    expect(doc.boxOf('c').height, lessThan(60));
  });
}
