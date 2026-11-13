import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A fixed table whose set widths take all its width leaves a column of no
// width nothing: its cell is 0 wide, below its padding and border, as in
// Chrome. Cells 2px padding, 1px border, no spacing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument layout(String row) => layoutHtml(
    '<!DOCTYPE html><table style="width:300px;table-layout:fixed">'
    '<tr>$row</tr></table>',
    css:
        'body { margin: 0 } table { border-spacing: 0; font: 10px/20px Ahem }'
        ' td { padding: 2px; border: 1px solid }',
  );

  test('a column past the set widths is 0 wide', () {
    final doc = layout(
      '<td id="a" style="width:400px">a</td><td id="b">b</td>',
    );
    expect(doc.boxOf('a').width, 406);
    expect(doc.boxOf('b').x, 406);
    expect(doc.boxOf('b').width, 0);
  });

  test('so is one the set widths fill exactly', () {
    final doc = layout(
      '<td style="width:194px">a</td><td style="width:94px">b</td>'
      '<td id="c">c</td>',
    );
    expect(doc.boxOf('c').x, 300);
    expect(doc.boxOf('c').width, 0);
  });
}
