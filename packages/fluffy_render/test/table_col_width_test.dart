import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The width of a `col`, or of the `colgroup` around columns of no width of
// their own, sizes its columns as a cell's would, as Chrome lays a table
// out: a length is the column's width, a percentage a share of the table's.
// Cells of one 10px letter, no padding, 2px spacing, no borders.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument layout(String inner, {String table = ''}) => layoutHtml(
    '<!DOCTYPE html><table id="t" style="$table">$inner</table>',
    css:
        'body { margin: 0 } table { border-spacing: 2px; '
        'font: 10px/20px Ahem } td { padding: 0 }',
  );

  const row = '<tr><td id="a">a</td><td id="b">b</td><td id="c">c</td></tr>';

  test('a col width sets its column, a cell can widen it', () {
    final doc = layout(
      '<col style="width:100px"><col style="width:50px">$row',
    );
    expect(doc.boxOf('a').width, 100);
    expect(doc.boxOf('b').width, 50);
    expect(doc.boxOf('b').x, 104);
    expect(doc.boxOf('c').width, 10);
    final attribute = layout(
      '<col width="80"><colgroup width="33"><col>'
      '</colgroup>$row',
    );
    expect(attribute.boxOf('a').width, 80);
    expect(attribute.boxOf('b').width, 33);
  });

  test('a col of no width takes its colgroup width', () {
    final doc = layout(
      '<colgroup style="width:90px"><col><col style="width:40px">'
      '</colgroup>$row',
    );
    expect(doc.boxOf('a').width, 90);
    expect(doc.boxOf('b').width, 40);
    final spanned = layout(
      '<colgroup span="2" style="width:80px"></colgroup>$row',
    );
    expect(spanned.boxOf('a').width, 80);
    expect(spanned.boxOf('b').width, 80);
    expect(spanned.boxOf('c').width, 10);
  });

  test('a col percentage is a share of the table', () {
    final doc = layout(
      '<col style="width:10%"><col style="width:100px"><col>$row',
      table: 'width: 408px',
    );
    expect(doc.boxOf('a').width, closeTo(40, 0.01));
    expect(doc.boxOf('b').width, 100);
    final fixed = layout(
      '<col style="width:50px"><col><col style="width:30%">$row',
      table: 'width: 308px; table-layout: fixed',
    );
    expect(fixed.boxOf('a').width, 50);
    expect(fixed.boxOf('c').width, closeTo(90, 0.01));
  });
}
