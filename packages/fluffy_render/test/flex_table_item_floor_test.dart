import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A table can never be narrower than its columns need nor shorter than its
/// rows, and as a flex item that least size is the least its flex base size
/// can be, whatever its width, height, flex-basis or min size says, as
/// Chrome sizes it (probes t1180 a / l, t1181 a..g, t1183 a..c).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<double> rect(String flex, String items, String id) {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0}b{display:block}'
      'table{border-spacing:0}td{padding:0}</style>'
      '<div style="display:flex;width:300px;$flex">$items</div>',
    );
    return doc.rect(id);
  }

  String table(String id, String style, double width, double height) =>
      '<table id="$id" style="$style"><tr><td>'
      '<b style="width:${width}px;height:${height}px"></b></td></tr></table>';

  test('a row table is no narrower than its columns as a flex item', () {
    // Its width of 50 is below the 80 its column needs: the other table
    // gets what is left of 80.
    final items =
        '${table('t1', 'flex:1', 20, 10)}'
        '${table('t2', 'width:50px', 80, 10)}';
    expect(rect('', items, 't1'), [0, 0, 220, 10]);
    expect(rect('', items, 't2'), [220, 0, 80, 10]);
    // Neither a basis nor min-width: 0 takes it below that.
    final based =
        '${table('t1', 'flex:0 0 30px;min-width:0', 80, 10)}'
        '<div id="n" style="flex:1;height:10px"></div>';
    expect(rect('', based, 't1')[2], 80);
    expect(rect('', based, 'n'), [80, 0, 220, 10]);
  });

  test('a column table is no shorter than its rows as a flex item', () {
    final items =
        '${table('t1', 'height:10px', 20, 40)}'
        '<div id="n1" style="height:10px"></div>'
        '${table('t2', 'flex:0 0 5px;min-height:0', 20, 40)}'
        '<div id="n2" style="height:10px"></div>';
    const column = 'flex-direction:column;height:200px';
    expect(rect(column, items, 't1')[3], 40);
    expect(rect(column, items, 'n1')[1], 40);
    expect(rect(column, items, 't2'), [0, 50, 300, 40]);
    expect(rect(column, items, 'n2')[1], 90);
  });
}
