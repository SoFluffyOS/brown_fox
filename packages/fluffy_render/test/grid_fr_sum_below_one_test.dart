import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// With no definite width, flexible tracks whose factors sum below 1 size the
// fr from their items' max-content as if the factors summed to 1, as Chrome
// sizes a shrink-to-fit grid (probe page t1201 i).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('fr factors below 1 in a shrink-to-fit grid', () {
    final page = layoutHtml(
      '<body style="margin:0;font:10px/10px Ahem">'
      '<div id="f" style="float:left"><div style="display:grid;'
      'grid-template-columns:0.5fr 0.25fr">'
      '<div id="a">XX XX</div><div id="b">X</div></div></div>',
    );
    expect(page.boxOf('f').width, 37.5);
    expect(page.boxOf('a').width, 20);
    expect(page.boxOf('b').x, 20);
    expect(page.boxOf('b').width, 10);
  });
}
