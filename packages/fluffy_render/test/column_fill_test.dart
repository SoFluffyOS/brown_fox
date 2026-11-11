import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `column-fill: auto` fills each column of a multi-column box in turn to
// the box's height, or its maximum, where `balance` shares the content
// out evenly; with neither, all of it stays in the first column, as
// Chrome lays it out. It was dropped as unknown and every box balanced.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('auto fills the columns in turn', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<div style="columns:3;column-gap:0;width:300px;height:200px;'
      'column-fill:auto"><div id="a1" style="height:30px"></div>'
      '<div id="a2" style="height:30px"></div></div>'
      '<div style="columns:3;column-gap:0;width:300px;height:200px">'
      '<div id="b1" style="height:30px"></div>'
      '<div id="b2" style="height:30px"></div></div>'
      '<div id="d" style="columns:2;column-gap:0;width:300px;'
      'column-fill:auto"><div style="height:30px"></div>'
      '<div id="d2" style="height:30px"></div></div>'
      '<div id="e" style="columns:2;column-gap:0;width:300px;'
      'max-height:40px;column-fill:auto"><div style="height:30px"></div>'
      '<div id="e2" style="height:30px"></div></div>'
      '</body>',
    );
    expect(doc.boxOf('a2').x, 0);
    expect(doc.boxOf('a2').y, 30);
    expect(doc.boxOf('b2').x, 100);
    expect(doc.boxOf('d').height, 60);
    expect(doc.boxOf('d2').x, 0);
    // Filled to its maximum, the second block is sliced between both.
    expect(doc.boxOf('e2').x, 0);
    expect(doc.boxOf('e2').width, 300);
  });
}
