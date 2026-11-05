import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// border-spacing with two lengths spaces the columns by the first and the
// rows by the second (numbers from headless Chrome).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const rows =
      '<tr><td><b></b></td><td><b></b></td></tr>'
      '<tr><td><b></b></td><td id="d"><b></b></td></tr>';

  List<double> rect(String style, String id) {
    final doc = layoutHtml(
      '<!DOCTYPE html><style>body{margin:0;font:16px/20px Ahem}'
      'td{padding:0}b{display:block;width:20px;height:10px}'
      '</style><body><table id="t" style="$style">$rows</table>',
    );
    return doc.rect(id);
  }

  test('columns take the first length, rows the second', () {
    expect(rect('border-spacing:10px 4px', 't'), [0, 0, 70, 32]);
    expect(rect('border-spacing:10px 4px', 'd'), [40, 18, 20, 10]);
  });

  test('one length spaces both', () {
    expect(rect('border-spacing:4px', 't'), [0, 0, 52, 32]);
  });

  test('the rows of an anonymous table inherit both lengths', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><style>body{margin:0;font:16px/20px Ahem}'
      'i{display:table-row}u{display:table-cell}'
      'b{display:block;width:20px;height:10px}'
      '</style><body><div style="border-spacing:10px 4px">'
      '<i><u><b></b></u></i><i><u id="d"><b></b></u></i></div>',
    );
    expect(doc.rect('d'), [10, 18, 20, 10]);
  });
}
