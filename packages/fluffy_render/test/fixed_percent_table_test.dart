import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A table laid out with `table-layout: fixed` and a percentage width in a
// block of a set width is as wide as that percentage gives, whatever its
// cells hold: their content overflows the columns, as in Chrome. It grew
// to the least width its content needs (forums.freebsd.org's node rows,
// 100% wide tables 4.5px wider than their block for one long title).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a fixed table with a percentage width keeps it', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div style="width:300px">'
      '<table id="t" style="table-layout:fixed;width:100%;'
      'border-collapse:collapse"><tr><td style="width:50px;padding:0">a</td>'
      '<td id="c" style="padding:0">${'x' * 40}</td></tr></table></div>'
      '<div style="width:300px">'
      '<div id="u" style="display:table;table-layout:fixed;width:100%">'
      '<div style="display:table-cell;width:50px">a</div>'
      '<div style="display:table-cell">${'x' * 40}</div></div></div>',
    );
    expect(doc.boxOf('t').width, 300);
    expect(doc.boxOf('c').width, 250);
    expect(doc.boxOf('u').width, 300);
  });
}
