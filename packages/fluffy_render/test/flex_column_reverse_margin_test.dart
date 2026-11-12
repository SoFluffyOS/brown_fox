import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A column-reverse line runs up from the bottom, so each item meets its
// margin-bottom first and keeps its margin-top above it, as a row-reverse
// item meets its right margin first. The numbers are headless Chrome's.
void main() {
  const css =
      'body { margin: 0 } '
      '.c { display: flex; flex-direction: column-reverse; width: 300px } '
      '.c > div { width: 60px; height: 30px }';
  const items =
      '<div id="a" style="margin-top:10px"></div>'
      '<div id="b" style="margin-bottom:20px"></div><div id="c"></div>';

  List<double> tops(FluffyDocument doc) => [
    doc.boxOf('a').y,
    doc.boxOf('b').y,
    doc.boxOf('c').y,
  ];

  test('in a column of set height', () {
    final doc = layoutHtml(
      '<div class="c" style="height:150px">$items</div>',
      css: css,
    );
    expect(tops(doc), [120, 60, 30]);
  });

  test('in a column as tall as its items', () {
    final doc = layoutHtml('<div class="c">$items</div>', css: css);
    expect(doc.boxOf('c').y, 0);
    expect(tops(doc), [90, 30, 0]);
  });

  test('an auto margin-top opens room above its item', () {
    final doc = layoutHtml(
      '<div class="c" style="height:150px"><div id="a" style="margin-top:auto">'
      '</div><div id="b"></div></div>',
      css: css,
    );
    expect(doc.boxOf('a').y, 120);
    expect(doc.boxOf('b').y, 0);
  });
}
