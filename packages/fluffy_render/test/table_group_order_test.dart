import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A table sets the rows of its first header group first and those of its
// first footer group last, wherever they stand in the source; a later
// thead or tfoot stays in place as a body, as Chrome lays them out. Rows
// 20px tall, no spacing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument layout(String inner) => layoutHtml(
    '<!DOCTYPE html><table>$inner</table>',
    css:
        'body { margin: 0 } table { border-spacing: 0; '
        'font: 10px/20px Ahem } td { padding: 0 }',
  );

  test('the footer goes last, the header first', () {
    final doc = layout(
      '<tfoot><tr><td id="f">f</td></tr></tfoot>'
      '<tbody><tr><td id="b">b</td></tr></tbody>'
      '<thead><tr><td id="h">h</td></tr></thead>',
    );
    expect(doc.boxOf('h').y, 0);
    expect(doc.boxOf('b').y, 20);
    expect(doc.boxOf('f').y, 40);
  });

  test('a second thead or tfoot stays in place', () {
    final doc = layout(
      '<tbody><tr><td id="b1">b</td></tr></tbody>'
      '<thead><tr><td id="h1">h</td></tr></thead>'
      '<thead><tr><td id="h2">h</td></tr></thead>'
      '<tfoot><tr><td id="f1">f</td></tr></tfoot>'
      '<tfoot><tr><td id="f2">f</td></tr></tfoot>'
      '<tbody><tr><td id="b2">b</td></tr></tbody>',
    );
    expect(doc.boxOf('h1').y, 0);
    expect(doc.boxOf('b1').y, 20);
    expect(doc.boxOf('h2').y, 40);
    expect(doc.boxOf('f2').y, 60);
    expect(doc.boxOf('b2').y, 80);
    expect(doc.boxOf('f1').y, 100);
  });

  test('a group set to a footer by its display goes last', () {
    final doc = layout(
      '<thead style="display:table-footer-group"><tr><td id="f">f</td>'
      '</tr></thead><tbody><tr><td id="b">b</td></tr></tbody>',
    );
    expect(doc.boxOf('b').y, 0);
    expect(doc.boxOf('f').y, 20);
  });
}
