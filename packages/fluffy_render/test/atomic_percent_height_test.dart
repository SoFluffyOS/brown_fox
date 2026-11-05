import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The menu of yna.co.kr: links `display: inline-flex; height: 100%` in list
// items of `height: 100%` in a flex row of `height: 100%`, all under a bar
// of fixed height; Chrome makes each link as tall as the bar.
void main() {
  test('an inline-flex of percentage height in a block of fixed height', () {
    final doc = layoutHtml(
      '<div style="height: 60px"><a id="a" style="display: inline-flex; '
      'height: 100%; align-items: center">x</a></div>',
    );
    expect(doc.boxOf('a').height, 60);
  });

  test('the block may take its height as a percentage of a definite one', () {
    final doc = layoutHtml(
      '<div style="height: 60px"><div style="height: 100%">'
      '<a id="a" style="display: inline-flex; height: 100%">x</a>'
      '</div></div>',
    );
    expect(doc.boxOf('a').height, 60);
  });

  test('in a flex item of percentage height in a flex row', () {
    final doc = layoutHtml(
      '<nav style="height: 60px"><ul style="display: flex; height: 100%; '
      'margin: 0; padding: 0; font-size: 0"><li id="li" style="height: 100%; '
      'list-style: none"><a id="a" style="display: inline-flex; '
      'height: 100%; font-size: 17px; align-items: center">x</a></li>'
      '</ul></nav>',
    );
    expect(doc.boxOf('li').height, 60);
    expect(doc.boxOf('a').height, 60);
  });

  test('in a block whose height its aspect-ratio gives', () {
    final doc = layoutHtml(
      '<div id="d" style="width: 100px; aspect-ratio: 1; box-sizing: '
      'border-box; padding-bottom: 10px"><span id="a" style="display: '
      'inline-block; width: 10px; height: 100%"></span></div>',
    );
    expect(doc.boxOf('d').height, 100);
    expect(doc.boxOf('a').height, 90);
  });
}
