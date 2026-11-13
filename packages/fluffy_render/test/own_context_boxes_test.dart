import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Boxes that contain their layout or paint, multi-column boxes, buttons
/// and fieldsets have a formatting context of their own, as in Chrome: they
/// keep clear of the floats before them and their first child's margin does
/// not collapse with theirs (probes t902 and t906).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String page(String body) =>
      '<div style="width:300px;overflow:hidden;font:10px/10px Ahem">'
      '<div style="float:left;width:100px;height:100px"></div>$body</div>';

  test('contain: layout, paint and content-visibility: auto keep clear of '
      'floats; contain: style does not', () {
    final laid = layoutHtml(
      page(
        '<div id="a" style="contain:layout;height:10px"></div>'
        '<div id="b" style="contain:paint;height:10px"></div>'
        '<div id="c" style="content-visibility:auto;height:10px"></div>'
        '<div id="d" style="contain:style;height:10px"></div>',
      ),
    );
    for (final id in ['a', 'b', 'c']) {
      final box = laid.boxOf(id);
      expect((id, box.x, box.width), (id, 100, 200));
    }
    final d = laid.boxOf('d');
    expect((d.x, d.width), (0, 300));
  });

  test('a multi-column box and a fieldset keep clear of floats', () {
    final laid = layoutHtml(
      page(
        '<div id="m" style="column-count:2;height:10px"></div>'
        '<fieldset id="f" style="margin:0;padding:0;border:0;height:10px">'
        '</fieldset>',
      ),
    );
    final m = laid.boxOf('m');
    final f = laid.boxOf('f');
    expect((m.x, m.width), (100, 200));
    expect((f.x, f.width), (100, 200));
  });

  test('a block button stands beside the float on one line, as wide as '
      'its content', () {
    final laid = layoutHtml(
      page(
        '<button id="b" style="display:block;margin:0;padding:0;border:0;'
        'font:10px/10px Ahem">go</button>',
      ),
    );
    final b = laid.boxOf('b');
    expect((b.x, b.width, b.height), (100, 20, 10));
  });

  test('a box that contains its layout keeps its first child margin', () {
    final laid = layoutHtml(
      '<div style="width:300px;overflow:hidden">'
      '<div id="p" style="contain:layout;margin-top:10px">'
      '<div id="c" style="margin-top:25px;height:20px"></div></div>'
      '<div id="q" style="contain:style;margin-top:10px">'
      '<div id="d" style="margin-top:25px;height:20px"></div></div></div>',
    );
    final p = laid.boxOf('p');
    final c = laid.boxOf('c');
    expect((p.y, c.y - p.y, p.height), (10, 25, 45));
    final q = laid.boxOf('q');
    expect(laid.boxOf('d').y, q.y);
  });
}
