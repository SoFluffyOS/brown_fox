import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A relatively positioned row moves with its cells by its insets, and a
// relatively positioned row group moves its rows, as in Chrome (page
// t756). Cells stand 2px apart from x 2, y 2.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument page(String rows) => layoutHtml(
    '<!DOCTYPE html><table style="border-spacing:2px;font:10px/10px Ahem">'
    '$rows</table>',
    css: 'body { margin: 0 } td { padding: 2px }',
    width: 400,
    height: 200,
  );

  double left(FluffyDocument doc, String id) =>
      doc.layout.borderBoxInDocument(doc.byId(id)).left;
  double top(FluffyDocument doc, String id) =>
      doc.layout.borderBoxInDocument(doc.byId(id)).top;

  test('a relative row moves its cells', () {
    final doc = page(
      '<tr style="position:relative;top:10px;left:5px"><td id="a">a</td>'
      '</tr><tr><td id="b">b</td></tr>',
    );
    expect(left(doc, 'a'), 7);
    expect(top(doc, 'a'), 12);
    expect(top(doc, 'b'), 18);
  });

  test('a relative row group moves its rows', () {
    final doc = page(
      '<tbody style="position:relative;top:15px"><tr><td id="a">a</td></tr>'
      '</tbody><tbody><tr><td id="b">b</td></tr></tbody>',
    );
    expect(top(doc, 'a'), 17);
    expect(top(doc, 'b'), 18);
  });
}
