import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A fixed table whose columns ask for more than 100% shares its width out
// between them by their percentages, the columns that ask for none
// getting nothing, as Chrome lays it out; a column of a set width keeps
// it. 600px tables, no spacing, cells with 3px padding.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument layout(String cells) => layoutHtml(
    '<!DOCTYPE html><table><tr>$cells</tr></table>',
    css:
        'body { margin: 0 } table { border-spacing: 0; width: 600px; '
        'table-layout: fixed; font: 10px/20px Ahem } td { padding: 0 3px }',
  );

  test('percentages past 100% share the width by their sizes', () {
    final doc = layout(
      '<td id="a" style="width:60%">a</td><td id="b" style="width:60%">b</td>',
    );
    expect(doc.boxOf('a').width, closeTo(300, 0.01));
    expect(doc.boxOf('b').width, closeTo(300, 0.01));
    final three = layout(
      '<td id="c" style="width:50%">a</td><td id="d" style="width:80%">b</td>'
      '<td id="e">c</td>',
    );
    // 594 of percentages share what the padding leaves: 50 and 80 parts.
    expect(three.boxOf('c').width, closeTo(6 + 588 * 50 / 130, 0.05));
    expect(three.boxOf('d').width, closeTo(6 + 588 * 80 / 130, 0.05));
    // The column that asks for nothing gets nothing; its padding hangs out.
    expect(three.boxOf('e').x, closeTo(600, 0.05));
  });

  test('a set width keeps its room', () {
    final doc = layout(
      '<td id="a" style="width:70%">a</td><td id="b" style="width:300px">b'
      '</td>',
    );
    expect(doc.boxOf('b').width, 306);
    expect(doc.boxOf('a').width, 294);
  });
}
