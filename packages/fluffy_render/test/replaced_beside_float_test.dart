import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A block-level replaced box keeps clear of the floats before it at its
/// own width, as Chrome lays it out: beside them where its border box fits,
/// below them where it does not, its percentages against the containing
/// block; form fields and frames too, whatever their overflow (probes t1123,
/// t1127, t1128).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String page(String body) =>
      '<div style="width:300px;overflow:hidden;font:10px/10px Ahem">'
      '<div style="float:left;width:100px;height:40px"></div>$body</div>';

  test('a canvas that fits stands beside the float at its own size', () {
    final laid = layoutHtml(
      page(
        '<canvas id="a" width="150" height="20" style="display:block">'
        '</canvas>',
      ),
    );
    final a = laid.boxOf('a');
    expect((a.x, a.y, a.width, a.height), (100, 0, 150, 20));
  });

  test('one too wide for the room stands below the float', () {
    final laid = layoutHtml(
      page(
        '<canvas id="a" width="250" height="20" style="display:block">'
        '</canvas>',
      ),
    );
    final a = laid.boxOf('a');
    expect((a.x, a.y, a.width, a.height), (0, 40, 250, 20));
  });

  test('its max-width resolves against the containing block', () {
    final laid = layoutHtml(
      page(
        '<canvas id="a" width="250" height="20" '
        'style="display:block;max-width:100%"></canvas>',
      ),
    );
    final a = laid.boxOf('a');
    expect((a.x, a.y, a.width), (0, 40, 250));
  });

  test('a text field and a textarea keep clear of the float', () {
    final laid = layoutHtml(
      page(
        '<input id="a" style="display:block;width:150px">'
        '<textarea id="b" style="display:block;width:150px"></textarea>',
      ),
    );
    expect(laid.boxOf('a').x, 100);
    expect(laid.boxOf('b').x, 100);
  });
}
