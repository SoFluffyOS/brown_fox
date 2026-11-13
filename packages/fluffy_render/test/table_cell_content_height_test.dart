import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A cell's height is the least it takes: content taller than it makes the
// cell, and so its row, as tall as the content, as Chrome lays it out.
// Lines 20px tall, no spacing, padding or border.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument layout(String inner, {String table = ''}) => layoutHtml(
    '<!DOCTYPE html><table$table>$inner</table>',
    css:
        'body { margin: 0 } table { border-spacing: 0; '
        'font: 10px/20px Ahem } td { padding: 0 }',
  );

  test('a cell set shorter than its two lines grows to them', () {
    final doc = layout(
      '<tr><td id="a" style="height:10px">a<br>b</td>'
      '<td id="b">x</td></tr>',
    );
    expect(doc.boxOf('a').height, 40);
    expect(doc.boxOf('b').height, 40);
  });

  test('padding counts in what the content needs', () {
    final doc = layout(
      '<tr><td id="a" style="height:30px;padding:10px;'
      'box-sizing:border-box">a</td></tr>',
    );
    expect(doc.boxOf('a').height, 40);
  });

  test('a spanning cell set shorter than its content grows its rows', () {
    final doc = layout(
      '<tr><td id="a" rowspan="2" style="height:10px">a<br>b<br>c<br>d</td>'
      '<td id="b">x</td></tr><tr><td id="c">y</td></tr>',
    );
    expect(doc.boxOf('a').height, 80);
    expect(doc.boxOf('c').y + doc.boxOf('c').height, 80);
  });

  test('the table grows with a cell taller than its percentage', () {
    final doc = layout(
      '<tr><td id="a" style="height:50%">a<br>b<br>c</td></tr>',
      table: ' id="t" style="height:40px"',
    );
    expect(doc.boxOf('a').height, 60);
    expect(doc.boxOf('t').height, 60);
  });

  test('a table set shorter than its rows grows to them', () {
    final doc = layout(
      '<tr><td>a</td></tr><tr><td id="a">b</td></tr>',
      table: ' id="t" style="height:10px"',
    );
    expect(doc.boxOf('a').y, 20);
    expect(doc.boxOf('t').height, 40);
  });

  test('a max-height does not cut a cell below its row', () {
    final doc = layout(
      '<tr><td id="a" style="height:10px;max-height:10px">a</td>'
      '<td>b<br>c</td></tr>',
    );
    expect(doc.boxOf('a').height, 40);
  });

  test('a cell set taller than its content keeps its height', () {
    final doc = layout('<tr><td id="a" style="height:50px">a</td></tr>');
    expect(doc.boxOf('a').height, 50);
  });
}
