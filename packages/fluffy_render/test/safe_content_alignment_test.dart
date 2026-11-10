import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `safe` in `justify-content` and `align-content` puts content too big for
// its container at the start, where the keyword alone would let it spill
// over both sides or before the start, as Chrome aligns it: a flex line, a
// flex container's lines and a grid's tracks; a reversed flex line starts
// at the start of its writing mode. It was read as the keyword alone.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('safe keeps overflowing content at the start', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<div style="display:flex;width:100px;height:20px;margin-left:100px;'
      'justify-content:safe center"><div id="a" style="flex:none;'
      'width:150px;height:10px"></div></div>'
      '<div style="display:flex;width:100px;height:20px;margin-left:100px;'
      'justify-content:center"><div id="b" style="flex:none;width:150px;'
      'height:10px"></div></div>'
      '<div style="display:flex;flex-direction:row-reverse;width:100px;'
      'height:20px;margin-left:100px;justify-content:safe center">'
      '<div id="c" style="flex:none;width:150px;height:10px"></div></div>'
      '<div style="display:grid;width:100px;margin-left:100px;'
      'grid-template-columns:150px;justify-content:safe center">'
      '<div id="d" style="height:10px"></div></div>'
      '<div style="display:flex;flex-wrap:wrap;width:100px;height:50px;'
      'margin-top:100px;align-content:safe center">'
      '<div id="e" style="width:100px;height:40px"></div>'
      '<div style="width:100px;height:40px"></div></div>'
      '</body>',
    );
    expect(doc.boxOf('a').x, 100);
    expect(doc.boxOf('b').x, 75);
    expect(doc.boxOf('c').x, 100);
    expect(doc.boxOf('d').x, 100);
    expect(doc.boxOf('e').y, doc.boxOf('d').y + 10 + 100);
  });
}
