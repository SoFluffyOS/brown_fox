import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// table-layout: fixed takes the column widths from the table's `col`
// elements and first row alone, whatever the cells hold, as Chrome lays it
// out (numbers from headless Chrome, border-spacing 2px, cells padded 1px).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<double> widths(String html, List<String> ids) {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<style>table{table-layout:fixed}</style>$html',
    );
    return [for (final id in ids) doc.boxOf(id).width];
  }

  test('content does not widen a fixed table', () {
    expect(
      widths(
        '<table id="t" style="width:468px"><tr><td id="c">'
        '<img width="468" height="60"></td></tr></table>',
        ['t', 'c'],
      ),
      [468, 464],
    );
  });

  test('cell widths past the table widen it', () {
    expect(
      widths(
        '<table id="t" style="width:300px"><tr>'
        '<td id="a" style="width:250px">a</td>'
        '<td id="b" style="width:250px">b</td></tr></table>',
        ['t', 'a', 'b'],
      ),
      [510, 252, 252],
    );
    expect(
      widths(
        '<table id="t" style="width:100px;padding:5px;border:3px solid">'
        '<tr><td id="c" style="width:100px;padding:4px">a</td></tr></table>',
        ['t', 'c'],
      ),
      [128, 108],
    );
  });

  test('the first row and col elements set the columns', () {
    expect(
      widths(
        '<table style="width:400px"><tr>'
        '<td id="a" colspan="2" style="width:300px">a</td><td id="b">b</td>'
        '</tr><tr><td id="c">x</td><td id="d" style="width:50px">y</td>'
        '<td>z</td></tr></table>'
        '<table style="width:400px"><col style="width:100px"><col>'
        '<tr><td id="e" style="width:300px">a</td><td id="f">b</td></tr>'
        '</table>',
        ['a', 'b', 'c', 'd', 'e', 'f'],
      ),
      [302, 92, 150, 150, 100, 294],
    );
  });

  test('a percentage column takes what fixed ones leave', () {
    expect(
      widths(
        '<table style="width:300px"><tr><td id="a" style="width:50%">a</td>'
        '<td id="b" style="width:250px">b</td></tr></table>',
        ['a', 'b'],
      ),
      [42, 252],
    );
  });

  test('a table without a width of its own lays out automatically', () {
    expect(
      widths(
        '<table id="t"><tr><td id="a" style="width:100px">'
        '<img width="300" height="10"></td></tr></table>',
        ['t', 'a'],
      ),
      [306, 302],
    );
  });

  test('a fixed table with a percentage width asks for all the room there '
      'is', () {
    expect(
      widths(
        '<div id="a" style="display:inline-block;max-width:340px">'
        '<table style="width:100%"><tr><td>a b</td></tr></table></div>'
        '<div style="width:300px"><div id="b" style="display:inline-block">'
        '<table id="t" style="width:50%"><tr><td>a</td></tr></table></div>'
        '</div>',
        ['a', 'b', 't'],
      ),
      [340, 300, 150],
    );
  });

  test('a percentage column takes the padding of its cell on top', () {
    List<double> rounded(List<double> values) => [
      for (final value in values) (value * 100).round() / 100,
    ];
    expect(
      rounded(
        widths(
          '<table style="width:400px"><tr><th id="a" style="width:30%">a</th>'
          '<th id="b" style="width:30%">b</th><th id="c">c</th></tr></table>',
          ['a', 'b', 'c'],
        ),
      ),
      [119.59, 119.59, 152.81],
    );
    expect(
      rounded(
        widths(
          '<table style="width:400px"><tr><td id="a" style="width:30%;'
          'padding:5px 10px">a</td><td id="b">b</td></tr></table>'
          '<table style="width:400px"><tr><td id="c" style="width:30%;'
          'padding:5px 10px;box-sizing:border-box">a</td><td>b</td></tr>'
          '</table>',
          ['a', 'b', 'c'],
        ),
      ),
      [138.19, 255.81, 118.19],
    );
  });
}
