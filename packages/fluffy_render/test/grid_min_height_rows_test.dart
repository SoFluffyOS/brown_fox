import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A grid without a height but with a definite min-height stretches its
// auto rows into the room that minimum leaves, as the grid algorithm uses
// it for the free space of that step and Chrome lays it out (nextjs'
// footer, `min-h-[400px]`, had its columns 344px tall in a 400px grid).
// `align-content: start` keeps them to their content.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('auto rows stretch into the room a min-height leaves', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<div style="display:grid;min-height:100px;row-gap:10px">'
      '<div id="a" style="height:20px"></div>'
      '<div id="b" style="height:30px"></div></div>'
      '<div style="display:grid;min-height:100px;box-sizing:border-box;'
      'padding:10px"><div id="c" style="min-height:20px"></div></div>'
      '<div style="display:grid;min-height:100px;align-content:start">'
      '<div id="d" style="min-height:20px"></div></div>'
      '<div style="display:grid;min-height:100px;'
      'grid-template-rows:auto 1fr"><div id="e" style="height:20px"></div>'
      '<div id="f" style="min-height:10px"></div></div>',
    );
    // 100 less the gap is 90; the 40 the rows leave are shared.
    expect(doc.boxOf('a').height, 20);
    expect(doc.boxOf('b').y - doc.boxOf('a').y, 20 + 20 + 10);
    expect(doc.boxOf('c').height, 80);
    expect(doc.boxOf('d').height, 20);
    // A flexible row takes what the minimum leaves after the others.
    expect(doc.boxOf('f').height, 80);
  });
}
