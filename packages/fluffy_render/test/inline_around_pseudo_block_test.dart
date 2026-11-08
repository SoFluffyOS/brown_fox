import 'dart:ui';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An inline element that holds nothing but a block ::before, as MDN's
// footer icons are links whose `::before { display: block }` draws the
// icon, has the box of that block, as Chrome reports it; the engine looked
// only at the element's children for the blocks it is split around and
// gave such a link no box at all.
/// The bounding box of [rects] as getBoundingClientRect gives it: the
/// empty pieces of the lines before and after the block left out.
Rect _bounds(List<Rect> rects) => rects
    .where((rect) => rect.width > 0 && rect.height > 0)
    .reduce((a, b) => a.expandToInclude(b));

void main() {
  test('a link around a block ::before has the box of the block', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><ul style="display:flex;margin:0;padding:0;'
      'list-style:none"><li><a id="a" href="#"></a></li></ul>',
      css:
          'a::before { content: ""; display: block; width: 24px; '
          'height: 24px }',
    );
    final box = _bounds(ClientRects(doc.layout).of(doc.byId('a')));
    expect(box.width, 24);
    expect(box.height, 24);
  });

  test('a block ::after counts as well', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><div style="width:100px"><a id="a" href="#"></a></div>',
      css: 'a::after { content: ""; display: block; height: 10px }',
    );
    final box = _bounds(ClientRects(doc.layout).of(doc.byId('a')));
    expect(box.width, 100);
    expect(box.height, 10);
  });
}
