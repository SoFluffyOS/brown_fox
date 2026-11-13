import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A scroll container in a grid has no content-based minimum height, so the
/// rows it sits in share the grid's height as if it held nothing taller, as
/// Chrome sizes them (probes t921 o, t926, t929); `overflow: clip`, a set
/// `min-height` and `min-content` rows keep the content's height.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const grid = 'display:grid;width:300px;height:100px';
  const tall = '<div style="height:300px"></div>';

  test('a scrolling main between a header and a footer', () {
    final laid = layoutHtml(
      '<div style="$grid;grid-template-rows:auto 1fr auto">'
      '<div style="height:20px"></div>'
      '<div id="main" style="overflow:auto">$tall</div>'
      '<div id="foot" style="height:20px"></div></div>',
    );
    expect(laid.boxOf('main').height, 60);
    expect(laid.boxOf('foot').y - laid.boxOf('main').y, 60);
  });

  test('flexible, spanning and fit-content rows', () {
    final laid = layoutHtml(
      '<div style="$grid;grid-template-rows:1fr 1fr">'
      '<div id="a" style="overflow:hidden">$tall</div>'
      '<div id="b"><div style="height:30px"></div></div></div>'
      '<div style="$grid;grid-template-rows:auto auto">'
      '<div id="c" style="overflow:auto;grid-row:span 2">$tall</div></div>'
      '<div style="$grid;grid-template-rows:fit-content(50px)">'
      '<div id="d" style="overflow:auto">$tall</div></div>'
      '<div style="$grid;grid-template-rows:1fr">'
      '<textarea id="e" rows="20"></textarea></div>',
    );
    expect(laid.boxOf('a').height, 50);
    expect(laid.boxOf('b').height, 50);
    expect(laid.boxOf('c').height, 100);
    expect(laid.boxOf('d').height, 50);
    expect(laid.boxOf('e').height, 100);
  });

  test('clip, a set min-height and min-content rows keep the content', () {
    final laid = layoutHtml(
      '<div style="$grid;grid-template-rows:1fr">'
      '<div id="a" style="overflow:clip">$tall</div></div>'
      '<div style="$grid;grid-template-rows:1fr">'
      '<div id="b" style="overflow:auto;min-height:150px">$tall</div></div>'
      '<div style="$grid;grid-template-rows:min-content">'
      '<div id="c" style="overflow:auto">$tall</div></div>',
    );
    expect(laid.boxOf('a').height, 300);
    expect(laid.boxOf('b').height, 150);
    expect(laid.boxOf('c').height, 300);
  });
}
