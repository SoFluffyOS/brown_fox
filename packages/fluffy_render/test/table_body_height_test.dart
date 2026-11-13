import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The height a set table height leaves its rows goes to the rows of its
// body, not to those of its header and footer groups, as Chrome lays it
// out; with no body row every row shares it. Rows 20px tall, no spacing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument layout(String inner) => layoutHtml(
    '<!DOCTYPE html><table style="height:100px">$inner</table>',
    css:
        'body { margin: 0 } table { border-spacing: 0; '
        'font: 10px/20px Ahem } td { padding: 0 }',
  );

  test('header and footer rows keep their height', () {
    final doc = layout(
      '<thead><tr><td id="h">h</td></tr></thead>'
      '<tbody><tr><td id="b">b</td></tr></tbody>'
      '<tfoot><tr><td id="f">f</td></tr></tfoot>',
    );
    expect(doc.boxOf('h').height, 20);
    expect(doc.boxOf('b').height, 60);
    expect(doc.boxOf('f').y, 80);
  });

  test('a body row of a set height takes it before a header row', () {
    final doc = layout(
      '<thead><tr><td id="h">h</td></tr></thead>'
      '<tbody><tr style="height:30px"><td id="b">b</td></tr></tbody>',
    );
    expect(doc.boxOf('h').height, 20);
    expect(doc.boxOf('b').height, 80);
  });

  test('a header row of a percentage height keeps its height', () {
    final doc = layout(
      '<thead><tr style="height:50%"><td id="h">h</td></tr></thead>'
      '<tr><td id="b">b</td></tr>',
    );
    expect(doc.boxOf('h').height, 20);
    expect(doc.boxOf('b').height, 80);
  });

  test('with no body row the header and footer share it', () {
    final doc = layout(
      '<thead><tr><td id="h">h</td></tr></thead>'
      '<tfoot><tr><td id="f">f</td></tr></tfoot>',
    );
    expect(doc.boxOf('h').height, 50);
    expect(doc.boxOf('f').height, 50);
  });
}
