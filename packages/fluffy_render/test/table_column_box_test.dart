import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A col or colgroup has the box of the columns it covers, from the top of
// the first row to the bottom of the last, as Chrome gives it to script.
// Letters 10px, rows 20px, spacing 2px, the table 10px from the page's top.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<ui.Rect> rects(FluffyDocument page, String id) =>
      ClientRects(page.layout).of(page.byId(id));

  FluffyDocument layout(String inner) => layoutHtml(
    '<!DOCTYPE html><div style="height:10px"></div><table>$inner</table>',
    css:
        'body { margin: 0 } table { border-spacing: 2px; '
        'font: 10px/20px Ahem } td { padding: 0 }',
  );

  test('a col covers its column down the rows', () {
    final page = layout(
      '<colgroup id="g"><col id="a"><col id="b" span="2"></colgroup>'
      '<tr><td>a</td><td>bb</td><td>ccc</td></tr>'
      '<tr><td>d</td><td>e</td><td>f</td></tr>',
    );
    expect(rects(page, 'a'), [const ui.Rect.fromLTWH(2, 12, 10, 42)]);
    expect(rects(page, 'b'), [const ui.Rect.fromLTWH(14, 12, 52, 42)]);
    expect(rects(page, 'g'), [const ui.Rect.fromLTWH(2, 12, 64, 42)]);
  });

  test('a collapsed col has an empty box', () {
    final page = layout(
      '<col><col id="c" style="visibility:collapse">'
      '<tr><td>a</td><td>b</td></tr>',
    );
    expect(rects(page, 'c'), [const ui.Rect.fromLTWH(12, 12, 0, 0)]);
  });

  test('a col of a table with no rows has no box', () {
    final page = layout('<col id="c">');
    expect(rects(page, 'c'), isEmpty);
  });
}
