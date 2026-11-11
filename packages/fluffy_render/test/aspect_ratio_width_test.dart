import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test("aspect-ratio replaces a picture's own proportions unless auto", () {
    final doc = layoutHtml(
      '<div style="width:300px"><svg id="a" viewBox="0 0 100 50" '
      'style="aspect-ratio:1/1"></svg><svg id="b" viewBox="0 0 100 50" '
      'style="aspect-ratio:auto 1/1"></svg><img id="c" width="100" '
      'height="50" style="aspect-ratio:1/1;height:auto"></div>',
    );
    expect(doc.boxOf('a').height, 300);
    expect(doc.boxOf('b').height, 150);
    expect(doc.boxOf('c').height, 100);
  });

  test('aspect-ratio sizes a frame, whose size attributes are no ratio of '
      'its own', () {
    final doc = layoutHtml(
      '<div style="width:800px"><iframe id="f" width="560" height="315" '
      'style="display:block;width:100%;height:auto;aspect-ratio:16/9;'
      'border:0"></iframe><embed id="e" width="560" height="315" '
      'style="display:block;width:400px;height:auto;aspect-ratio:2">'
      '</div>',
    );
    expect(doc.boxOf('f').height, 450);
    expect(doc.boxOf('e').height, 200);
  });

  test('a shrink-wrapped box with a height and a ratio takes its width', () {
    final doc = layoutHtml(
      '<div id="f" style="float:left;height:50px;aspect-ratio:16/9">'
      '<div style="width:900px;height:10px"></div></div>',
    );
    expect(doc.boxOf('f').width, closeTo(50 * 16 / 9, 0.01));
  });

  test('a picture in a narrow row shrinks no narrower than its height and '
      'ratio give it, its automatic minimum', () {
    final doc = layoutHtml(
      '<div style="display:flex;width:20px">'
      '<svg id="s" viewBox="0 0 200 30" '
      'style="height:15px;width:auto;overflow:visible">'
      '</svg></div>',
    );
    expect(doc.boxOf('s').width, closeTo(100, 0.01));
  });

  test('an end-justified row too narrow for its item spills out at its '
      'start', () {
    final doc = layoutHtml(
      '<div style="display:flex;width:20px;margin-left:200px;'
      'justify-content:end"><div id="a" style="flex:none;width:100px">'
      '</div></div><div style="display:flex;width:20px;margin-left:200px;'
      'justify-content:center"><div id="b" style="flex:none;width:100px">'
      '</div></div>',
    );
    expect(doc.boxOf('a').x, 120);
    expect(doc.boxOf('b').x, 160);
  });

  test('the ratio sizes a flex item that does not shrink', () {
    final doc = layoutHtml(
      '<div style="display:flex;width:300px">'
      '<div id="f" style="flex:none;height:40px;aspect-ratio:2">'
      '<div style="width:900px;height:10px"></div></div></div>',
    );
    expect(doc.boxOf('f').width, 80);
  });

  test('a border-box height gives a border-box width through the ratio', () {
    final doc = layoutHtml(
      '<div id="f" style="float:left;box-sizing:border-box;height:60px;'
      'padding:10px;aspect-ratio:2"></div>',
    );
    // As in Chrome: the ratio is the border box's, 60px tall, 120px wide.
    expect(doc.boxOf('f').width, 120);
  });

  test('tall content stretches a ratio box only through its automatic '
      'minimum height', () {
    final doc = layoutHtml(
      '<div id="grows" style="width:100px;aspect-ratio:1">'
      '<div style="height:150px"></div></div>'
      '<div id="set" style="width:100px;aspect-ratio:1;min-height:0">'
      '<div style="height:150px"></div></div>'
      '<div id="hides" style="width:100px;aspect-ratio:1;overflow:hidden">'
      '<div style="height:150px"></div></div>',
    );
    expect(doc.boxOf('grows').height, 150);
    expect(doc.boxOf('set').height, 100);
    // A scroll container does without it; `overflow: clip` keeps it (see
    // aspect_ratio_clip_minimum_test).
    expect(doc.boxOf('hides').height, 100);
  });

  test('under border-box sizing the ratio holds for the border box', () {
    final doc = layoutHtml(
      '<div id="b" style="width:100px;padding:10px 10px 30px;box-sizing:border-box;'
      'aspect-ratio:1;min-height:0"></div>',
    );
    expect(doc.boxOf('b').height, 100);
  });
}
