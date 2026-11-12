import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A sticky table cell is held in its table, not in its row, so a header
// cell stays at the top of the box that scrolls the table while the table
// is in view, as Chrome has it (page t751, pp75/sa).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const html =
      '<div id="box" style="height:100px;overflow:auto">'
      '<table style="border-spacing:0;font:10px/10px Ahem">'
      '<thead><tr><th id="h" style="position:sticky;top:0;height:20px;'
      'padding:0;background:#ff0000">h</th></tr></thead><tbody>'
      '<tr><td style="height:60px;padding:0">a</td></tr>'
      '<tr><td style="height:60px;padding:0">b</td></tr>'
      '<tr><td style="height:60px;padding:0">c</td></tr></tbody></table>'
      '<div style="height:300px"></div></div>';

  test('a header cell sticks through the rows of its table', () async {
    final doc = layoutHtml(html, width: 200, height: 200);
    doc.layout.setScroll(doc.byId('box'), 0, 70);
    final rect = ClientRects(doc.layout).of(doc.byId('h')).single;
    expect(rect.top, 0);
    final px = await renderPixels(doc, width: 200, height: 200);
    expect(px.at(5, 18), 0xFFFF0000);
  });

  test('it stops at the bottom of its table', () {
    final doc = layoutHtml(html, width: 200, height: 200);
    // The table is 200 tall: scrolled 190 the cell can only go down to 180.
    doc.layout.setScroll(doc.byId('box'), 0, 190);
    final rect = ClientRects(doc.layout).of(doc.byId('h')).single;
    expect(rect.top, -10);
  });
}
