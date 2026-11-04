import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// What a table cell holds resolves a percentage height against the cell
// only when the cell or its table has a fixed height, as in Chrome: a cell
// as tall as its row leaves a height: 100% child its content's height
// (en.wikinews.org's lead tables, 100% tall in cells stretched by their
// rows, stood as tall as the rows).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a percentage height in a cell sized by its row is auto', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:16px/18px Ahem">'
      '<table cellspacing="0"><tr><td><div id="a" style="height:100%">a'
      '</div></td><td><div style="height:100px"></div></td></tr></table>'
      '<table cellspacing="0"><tr style="height:150px"><td>'
      '<div id="b" style="height:100%">a</div></td></tr></table>'
      '<table cellspacing="0"><tr><td style="height:150px">'
      '<div id="c" style="height:100%">a</div></td></tr></table>',
    );
    expect(doc.boxOf('a').height, 18);
    expect(doc.boxOf('b').height, 18);
    expect(doc.boxOf('c').height, 150);
  });
}
