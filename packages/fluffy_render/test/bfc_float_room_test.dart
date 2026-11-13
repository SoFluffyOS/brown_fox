import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A box with a formatting context of its own keeps clear of the floats
/// before it: it stands beside them where its border box fits in the room
/// they leave, and lower down, at the first float edge below which it
/// fits, where it does not. A width of its own and its percentages resolve
/// against the containing block, not that room (Chrome, probes t902 and
/// t905).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String page(String body) =>
      '<div style="width:300px;overflow:hidden;font:10px/10px Ahem">'
      '<div style="float:left;width:100px;height:50px"></div>$body</div>';

  test('a box too wide for the room beside a float stands below it', () {
    final laid = layoutHtml(
      page(
        '<div id="a" style="overflow:hidden;width:150px;height:20px"></div>'
        '<div id="b" style="display:flow-root;width:250px;height:20px">'
        '</div>',
      ),
    );
    final a = laid.boxOf('a');
    final b = laid.boxOf('b');
    expect((a.x, a.y), (100, 0));
    expect((b.x, b.y, b.width), (0, 50, 250));
  });

  test('it steps down past each float edge until it fits', () {
    final laid = layoutHtml(
      '<div style="width:300px;overflow:hidden">'
      '<div style="float:left;width:100px;height:20px"></div>'
      '<div style="float:left;width:150px;height:60px"></div>'
      '<div id="a" style="overflow:hidden;width:180px;height:20px"></div>'
      '</div>',
    );
    final a = laid.boxOf('a');
    expect((a.x, a.y), (0, 60));
  });

  test('a percentage width resolves against the containing block', () {
    final laid = layoutHtml(
      page(
        '<div id="a" style="overflow:hidden;width:50%;height:10px"></div>'
        '<div id="b" style="overflow:hidden;width:80%;height:10px"></div>',
      ),
    );
    final a = laid.boxOf('a');
    final b = laid.boxOf('b');
    expect((a.x, a.y, a.width), (100, 0, 150));
    expect((b.x, b.y, b.width), (0, 50, 240));
  });

  test('a left margin narrower than the float reaches under it', () {
    final laid = layoutHtml(
      page(
        '<div id="a" style="overflow:hidden;width:180px;height:10px;'
        'margin-left:30px"></div>'
        '<div id="b" style="overflow:hidden;width:150px;height:10px;'
        'margin-left:130px"></div>',
      ),
    );
    expect(laid.boxOf('a').x, 100);
    expect(laid.boxOf('b').x, 130);
  });

  test('a table wider than the room and a box with auto margins move '
      'below the float', () {
    final laid = layoutHtml(
      page(
        '<table id="t" style="border-spacing:0"><tr><td style="padding:0">'
        '<div style="width:250px;height:10px"></div></td></tr></table>'
        '<div id="m" style="overflow:hidden;width:250px;height:10px;'
        'margin:0 auto"></div>',
      ),
    );
    final t = laid.boxOf('t');
    final m = laid.boxOf('m');
    expect((t.x, t.y), (0, 50));
    expect((m.x, m.y), (25, 60));
  });

  test('a box of auto width still fills the room beside the float', () {
    final laid = layoutHtml(
      page('<div id="a" style="overflow:hidden;height:10px"></div>'),
    );
    final a = laid.boxOf('a');
    expect((a.x, a.y, a.width), (100, 0, 200));
  });
}
