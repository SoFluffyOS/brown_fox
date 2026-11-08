import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart' hide HitTester;

// A paragraph that starts low in a column, below what the view shows, and
// goes on at the top of the next column, in view, is drawn there and found
// under a pointer there: the lines moved up are culled and hit by where they
// stand, not by where the paragraph starts. 50px and eight 20px lines
// balance at 120px: three lines in the first column from 50px down, five at
// the top of the second, which starts at 108px.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css =
      'body { margin: 0 } '
      '.c { width: 200px; column-gap: 16px; columns: 2 }';

  test('the lines moved to the top of the next column are drawn', () async {
    final lines = [
      for (var index = 0; index < 8; index++)
        '<span style="display:inline-block;width:10px;height:20px;'
            'vertical-align:top;background:#ff0000"></span><br>',
    ].join();
    final doc = layoutHtml(
      '<div class="c" style="font-size:0"><div style="height:50px"></div>'
      '$lines</div>',
      css: css,
      width: 220,
      height: 45,
    );
    final px = await renderPixels(doc, width: 220, height: 45);
    expect(px.at(113, 10), 0xFFFF0000);
    expect(px.at(113, 30), 0xFFFF0000);
  });

  test('a pointer on the lines moved up finds them', () {
    final lines = List.filled(8, 'x').join('<br>');
    final doc = layoutHtml(
      '<div class="c" style="font-size:20px;line-height:20px">'
      '<div style="height:50px"></div><span id="t">$lines</span></div>',
      css: css,
      width: 220,
      height: 45,
    );
    final hit = HitTester(doc.layout).hitTest(113, 10);
    expect(hit, doc.byId('t'));
  });
}
