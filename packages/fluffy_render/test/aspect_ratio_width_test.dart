import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a shrink-wrapped box with a height and a ratio takes its width', () {
    final doc = layoutHtml(
      '<div id="f" style="float:left;height:50px;aspect-ratio:16/9">'
      '<div style="width:900px;height:10px"></div></div>',
    );
    expect(doc.boxOf('f').width, closeTo(50 * 16 / 9, 0.01));
  });

  test('the ratio sizes a flex item that does not shrink', () {
    final doc = layoutHtml(
      '<div style="display:flex;width:300px">'
      '<div id="f" style="flex:none;height:40px;aspect-ratio:2">'
      '<div style="width:900px;height:10px"></div></div></div>',
    );
    expect(doc.boxOf('f').width, 80);
  });

  test('padding and a border-box height are taken out of the ratio', () {
    final doc = layoutHtml(
      '<div id="f" style="float:left;box-sizing:border-box;height:60px;'
      'padding:10px;aspect-ratio:2"><div style="width:900px"></div></div>',
    );
    expect(doc.boxOf('f').width, 100);
  });
}
