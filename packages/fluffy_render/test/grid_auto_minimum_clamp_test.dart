import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// The content-based minimum of a grid item in tracks with a fixed maximum,
/// as `minmax(auto, 50px)`, is held to that maximum, as Chrome sizes it
/// (checked with tool/geometry.sh, probe page t840).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const wide = '<span style="display:inline-block;width:170px"></span>';

  test('a fixed maximum holds the automatic minimum', () {
    final page = layoutHtml(
      '<div style="display:grid;width:200px;grid-template-columns:'
      'minmax(auto,50px) 1fr"><div id="a">$wide</div><div id="b"></div>'
      '</div>'
      '<div style="display:grid;width:200px;grid-template-columns:'
      'minmax(auto,50px) 1fr"><div id="c" style="margin:0 5px;'
      'padding:0 3px">$wide</div><div id="d"></div></div>',
    );
    expect(page.boxOf('a').width, 50);
    expect(page.boxOf('b').x, 50);
    expect(page.boxOf('c').width, 40);
    expect(page.boxOf('d').x, 50);
  });

  test('a set min-width is not held to it', () {
    final page = layoutHtml(
      '<div style="display:grid;width:200px;grid-template-columns:'
      'minmax(auto,50px) 1fr"><div id="a" style="min-width:80px">$wide'
      '</div><div id="b"></div></div>',
    );
    expect(page.boxOf('a').width, 80);
    expect(page.boxOf('b').x, 80);
  });

  test('a spanning item and a max-content grid', () {
    final page = layoutHtml(
      '<div style="display:grid;width:200px;grid-template-columns:'
      'minmax(auto,50px) minmax(auto,40px) 1fr">'
      '<div id="a" style="grid-column:span 2">$wide</div><div id="b"></div>'
      '</div>'
      '<div style="width:max-content"><div id="g" style="display:grid;'
      'grid-template-columns:minmax(auto,50px) 30px"><div id="c">$wide</div>'
      '<div></div></div></div>',
    );
    expect(page.boxOf('a').width, 90);
    expect(page.boxOf('b').x, 90);
    expect(page.boxOf('g').width, 80);
    expect(page.boxOf('c').width, 50);
  });
}
