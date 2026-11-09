import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An inline that holds only a float and spaces, in a line of text, is an
// empty box on that line where the text after it starts, as tall as the
// text there, as Chrome measures it. Here it took the box it was laid out
// in, as wide as the block and as tall as the float.
void main() {
  test('an empty inline in a line of text stands where the text after it '
      'starts', () {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0;font:10px/20px Ahem}'
      '.f{float:left;width:200px;height:100px;margin:1px}</style>'
      '<div><a id="a" href="#"> <span class="f"></span> </a>'
      '<span id="t">text after</span></div>',
    );
    final rects = ClientRects(doc.layout);
    final link = rects.of(doc.byId('a'));
    final text = rects.of(doc.byId('t')).first;
    expect(link, hasLength(1));
    expect(link.single.left, text.left);
    expect(link.single.top, text.top);
    expect(link.single.width, 0);
    expect(link.single.height, text.height);
  });

  test('a form control or an svg set inline in a line of text keeps its own '
      'box', () {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0;font:10px/20px Ahem}'
      'input,svg{display:inline}'
      'input{width:100px;height:16px;border:0;padding:0}</style>'
      '<div><input id="i"> <svg id="s" width="16" height="16"></svg>'
      ' text after</div>',
    );
    final rects = ClientRects(doc.layout);
    final input = rects.of(doc.byId('i')).single;
    final svg = rects.of(doc.byId('s')).single;
    expect(input.width, 100);
    expect(input.height, 16);
    expect(svg.width, 16);
    expect(svg.height, 16);
  });
}
