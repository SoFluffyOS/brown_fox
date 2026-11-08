import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// In standards mode a line a <br> ends is as tall as its own content makes
// it: a box on the next line that holds text and is taller does not reach
// back to raise it, as Chrome lays the lines out (starlight's "Next" link,
// its "Next" line 3px too tall under the bigger "Manual Setup"). The break
// was written inside the box that follows it, so the line it ends stood in
// that box's line height.
void main() {
  const css =
      'body { margin: 0 } div { width: 200px; font: 16px/28px sans-serif }';

  FluffyDocument page(String body) =>
      layoutHtml('<!DOCTYPE html>$body', css: css);

  test('a box of a taller line height after the break', () {
    final doc = page(
      '<div id="d">Next<br id="br"><span style="line-height:40px">Manual'
      '</span></div>',
    );
    expect(doc.boxOf('d').height, 68);
    final br = ClientRects(doc.layout).of(doc.byId('br')).single;
    expect(br.top - doc.boxOf('d').y, closeTo((28 - br.height) / 2, 0.01));
  });

  test('a box of a bigger font after the break', () {
    final doc = page(
      '<div id="d">Next<br><span style="font-size:40px;line-height:40px">M'
      '</span></div><div id="o"><span style="font-size:40px;'
      'line-height:40px">M</span></div>',
    );
    expect(doc.boxOf('d').height, 28 + doc.boxOf('o').height);
  });

  test('an empty box after the break still ends the paragraph there', () {
    final doc = page('<div id="d">Next<br><span></span></div>');
    expect(doc.boxOf('d').height, 28);
  });
}
