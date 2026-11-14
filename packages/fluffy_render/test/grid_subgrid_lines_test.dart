import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A subgrid's lines carry the names its grid gives the lines its area spans,
// those of named areas too, and its own `subgrid [names]`; a subgridded axis
// has no implicit tracks, so an item placed past its tracks is clamped to
// them, as Chrome lays them out (probe page t1220).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a subgrid resolves the line names of its grid', () {
    final page = layoutHtml(
      '<body style="margin:0">'
      '<div style="display:grid;width:400px;'
      'grid-template-columns:[a] 100px [b] 100px [c] 100px [d]">'
      '<div style="grid-column:2/4;display:grid;'
      'grid-template-columns:subgrid">'
      '<div id="c" style="grid-column:c;height:10px"></div>'
      '<div id="bc" style="grid-column:b/c;height:10px"></div>'
      '<div id="cd" style="grid-column:c/d;height:10px"></div></div></div>'
      '<div style="display:grid;width:400px;'
      'grid-template-columns:100px 100px 100px;grid-template-areas:\'h h s\'">'
      '<div style="grid-column:1/-1;display:grid;'
      'grid-template-columns:subgrid">'
      '<div id="s" style="grid-area:s;height:10px"></div>'
      '<div id="h" style="grid-column:h;height:10px"></div></div></div>',
    );
    expect(page.boxOf('c').x, 200);
    expect(page.boxOf('c').width, 100);
    expect(page.boxOf('bc').x, 100);
    expect(page.boxOf('bc').width, 100);
    expect(page.boxOf('cd').x, 200);
    expect(page.boxOf('cd').width, 100);
    expect(page.boxOf('cd').y, page.boxOf('bc').y);
    expect(page.boxOf('s').x, 200);
    expect(page.boxOf('s').width, 100);
    expect(page.boxOf('h').x, 0);
    expect(page.boxOf('h').width, 200);
  });

  test('a subgrid names its own lines', () {
    final page = layoutHtml(
      '<body style="margin:0">'
      '<div style="display:grid;width:400px;'
      'grid-template-columns:100px 100px 100px">'
      '<div style="grid-column:span 2;display:grid;'
      'grid-template-columns:subgrid [x] [y] [z]">'
      '<div id="yz" style="grid-column:y/z;height:10px"></div>'
      '<div id="x" style="grid-column:x;height:10px"></div></div></div>'
      '<div style="display:grid;width:400px;'
      'grid-template-columns:repeat(4,80px)">'
      '<div style="grid-column:2/span 3;display:grid;'
      'grid-template-columns:subgrid [p] [q]">'
      '<div id="q" style="grid-column:q;height:10px"></div>'
      '<div id="p" style="grid-column:p/span 2;height:10px"></div>'
      '<div id="last" style="grid-column:-1;height:10px"></div></div></div>',
    );
    expect(page.boxOf('yz').x, 100);
    expect(page.boxOf('yz').width, 100);
    expect(page.boxOf('x').x, 0);
    expect(page.boxOf('x').width, 100);
    expect(page.boxOf('q').x, 160);
    expect(page.boxOf('q').width, 80);
    expect(page.boxOf('p').x, 80);
    expect(page.boxOf('p').width, 160);
    // A start on the last line takes the last track.
    expect(page.boxOf('last').x, 240);
    expect(page.boxOf('last').width, 80);
  });

  test('items past a subgrid\'s tracks are clamped to them', () {
    final page = layoutHtml(
      '<body style="margin:0">'
      '<div style="display:grid;width:400px;'
      'grid-template-columns:100px 100px 100px">'
      '<div style="grid-column:span 2;display:grid;'
      'grid-template-columns:subgrid">'
      '<div id="four" style="grid-column:4;height:10px"></div>'
      '<div id="wide" style="grid-column:1/6;height:10px"></div>'
      '<div id="span" style="grid-column:span 3;height:10px"></div></div></div>'
      '<div style="display:grid;width:400px;'
      'grid-template-columns:100px 100px;grid-template-rows:30px">'
      '<div style="grid-column:span 2;display:grid;'
      'grid-template:subgrid/subgrid">'
      '<div id="e1"></div><div id="e2"></div><div id="e3"></div></div></div>',
    );
    expect(page.boxOf('four').x, 100);
    expect(page.boxOf('four').width, 100);
    expect(page.boxOf('wide').x, 0);
    expect(page.boxOf('wide').width, 200);
    expect(page.boxOf('span').x, 0);
    expect(page.boxOf('span').width, 200);
    // Auto-placed past the only row, the third item lands in the first cell.
    expect(page.boxOf('e3').x, 0);
    expect(page.boxOf('e3').y, page.boxOf('e1').y);
    expect(page.boxOf('e3').height, 30);
  });
}
