import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A cell aligned on the baseline that holds no line stands on the bottom
// of its content box, and an empty cell takes no part (numbers from
// headless Chrome).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FluffyDocument page(String row) => layoutHtml(
    '<!DOCTYPE html><style>body{margin:0;font:16px/20px Ahem}'
    'b{display:block;width:20px;height:10px}'
    'td{padding:2px;vertical-align:baseline}</style><body>'
    '<table><tr>$row</tr></table>',
  );

  test('a cell of blocks stands on the bottom of its content', () {
    final doc = page(
      '<td><b style="height:30px"></b></td><td><b id="x"></b></td>',
    );
    expect(doc.rect('x'), [30, 24, 20, 10]);
  });

  test('the margin below its last block is part of its content', () {
    final doc = page(
      '<td style="padding-bottom:9px"><b style="height:30px"></b></td>'
      '<td><b id="x" style="margin-bottom:5px"></b></td>',
    );
    expect(doc.rect('x'), [30, 19, 20, 10]);
  });

  test('an empty cell takes no part', () {
    final doc = page('<td style="height:40px"></td><td><b id="x"></b></td>');
    expect(doc.rect('x'), [10, 4, 20, 10]);
  });
}
