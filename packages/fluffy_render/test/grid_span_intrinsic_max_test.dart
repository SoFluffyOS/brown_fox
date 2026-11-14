import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An item spanning a `min-content` track grows its growth limit by its
// min-content contribution only, its max-content going to the tracks that
// size to max-content; a `fit-content()` track spanned takes its share as an
// intrinsic track does, as Chrome sizes them (probe page t1202 d / i).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a spanning item grows a min-content track by its minimum', () {
    final page = layoutHtml(
      '<body style="margin:0;font:10px/10px Ahem">'
      '<div style="display:grid;width:400px;'
      'grid-template-columns:min-content auto">'
      '<div id="a">XX XX</div><div id="b">X</div>'
      '<div style="grid-column:span 2">XXXXXXXXXX XXXXX</div></div>',
    );
    expect(page.boxOf('a').width, 55);
    expect(page.boxOf('a').height, 10);
    expect(page.boxOf('b').x, 55);
    expect(page.boxOf('b').width, 345);
  });

  test('a spanning item shares its minimum with a fit-content track', () {
    final page = layoutHtml(
      '<body style="margin:0;font:10px/10px Ahem">'
      '<div style="float:left"><div style="display:grid;'
      'grid-template-columns:fit-content(100px) auto">'
      '<div id="a">X</div><div id="b">X</div>'
      '<div style="grid-column:span 2">'
      '<div style="width:300px;height:10px"></div></div></div></div>',
    );
    expect(page.boxOf('a').width, 150);
    expect(page.boxOf('b').x, 150);
    expect(page.boxOf('b').width, 150);
  });
}
