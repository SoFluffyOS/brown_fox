import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `safe` alignment of a grid item keeps one larger than its area at the
// area's start rather than overflowing it, the item's own or its
// container's `*-items`; one that fits is aligned as asked, as Chrome
// aligns them (probe t541). The keyword was dropped when read, so `safe
// end` overflowed as `end` does.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('safe alignment keeps an overflowing grid item at its start', () {
    String grid(String id, String item, {String container = ''}) =>
        '<div style="display:grid;grid-template-rows:40px;'
        'grid-template-columns:100px;margin-bottom:80px;$container">'
        '<div id="$id" style="$item"></div></div>';
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;padding:50px">'
      '${grid('a', 'height:60px;width:10px;align-self:safe end')}'
      '${grid('b', 'height:20px;width:10px;align-self:safe end')}'
      '${grid('c', 'height:10px;width:140px;justify-self:safe center')}'
      '${grid('d', 'height:60px;width:10px', container: 'align-items:safe end')}'
      '${grid('e', 'height:60px;width:10px;align-self:unsafe end')}',
    );
    String at(String id) => '${doc.boxOf(id).x},${doc.boxOf(id).y}';
    expect(
      [
        for (final id in ['a', 'b', 'c', 'd', 'e']) at(id),
      ],
      ['50.0,50.0', '50.0,190.0', '50.0,290.0', '50.0,410.0', '50.0,510.0'],
    );
  });
}
