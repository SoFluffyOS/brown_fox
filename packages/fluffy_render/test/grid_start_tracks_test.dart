import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Auto tracks share the room a grid leaves only under justify-content (or
// align-content) normal or stretch, as in Chrome: start keeps them to their
// content (lego.com's breadcrumbs, repeat(auto-fit, minmax(3rem, auto))
// with justify-content: start, spread across the page).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('justify-content: start keeps auto tracks to their content', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div style="display:grid;grid-template-columns:auto auto;'
      'justify-content:start;width:300px"><div id="a">aaa</div>'
      '<div id="b">bbbbbb</div></div>'
      '<div style="display:grid;grid-template-columns:auto auto;'
      'width:300px"><div id="c">aaa</div><div id="d">bbbbbb</div></div>',
    );
    expect(doc.rect('a'), [0, 0, 30, 10]);
    expect(doc.rect('b'), [30, 0, 60, 10]);
    expect(doc.boxOf('c').width + doc.boxOf('d').width, 300);
  });
}
