import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A grid item larger than its area is aligned in it all the same: at the
// end it overflows the area's start, centred it overflows both sides, as
// Chrome aligns it, the overflow not kept safe unless asked; auto margins
// that have no room are 0 (sda's two-line card titles, `align-self: end`
// in a 3em row, stood 2.5px low).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an item larger than its area overflows as it is aligned', () {
    String grid(String id, String style) =>
        '<div style="display:grid;grid-template-rows:40px;'
        'grid-template-columns:100px;margin-bottom:80px">'
        '<div id="$id" style="height:60px;width:140px;$style"></div></div>';
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;padding:50px">'
      '${grid('a', 'align-self:end')}'
      '${grid('b', 'align-self:center')}'
      '${grid('c', 'justify-self:end')}'
      '${grid('d', 'justify-self:center')}'
      '${grid('e', 'margin:auto')}',
    );
    String at(String id) => '${doc.boxOf(id).x},${doc.boxOf(id).y}';
    expect(
      [
        for (final id in ['a', 'b', 'c', 'd', 'e']) at(id),
      ],
      ['50.0,30.0', '50.0,160.0', '10.0,290.0', '30.0,410.0', '50.0,530.0'],
    );
  });
}
