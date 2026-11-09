import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A grid item stretched to its row makes its height definite for what it
// holds, even when it already stood that tall: next.js's cards are links
// of `height: 100%; min-height: 240px` in grid items, and the link's
// `height: 100%` column only spread to the card's ends once the stretch
// made the item's height definite. The engine skipped the stretch of an
// item as tall as its row, so the link's percentage stayed indefinite.
void main() {
  test('a percentage height inside an item as tall as its row', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><div style="display:grid;'
      'grid-template-columns:100px 100px">'
      '<div><div id="a" style="display:flex;flex-direction:column;'
      'height:100%;min-height:240px"><div id="i" style="height:100%">'
      '<div style="height:10px"></div></div></div></div>'
      '<div style="height:240px"></div></div>',
    );
    expect(doc.boxOf('a').height, 240);
    expect(doc.boxOf('i').height, 240);
  });

  test('a block inside such an item as well', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><div style="display:grid;'
      'grid-template-columns:100px 100px">'
      '<div><div style="height:100%;min-height:240px">'
      '<div id="i" style="height:100%"><div style="height:10px"></div>'
      '</div></div></div><div style="height:240px"></div></div>',
    );
    expect(doc.boxOf('i').height, 240);
  });
}
