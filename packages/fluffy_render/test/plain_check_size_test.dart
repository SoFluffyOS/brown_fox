import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A checkbox or radio button is 13px square while the theme draws it; one
// the page draws with `appearance: none` and gives no size has no content
// at all, only its padding and border, as Chrome lays it out (nextjs'
// theme switch radios, absolutely placed, were 13px boxes).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a checkbox the page draws has no size of its own', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<div><input id="a" type="radio"></div>'
      '<div><input id="b" type="radio" style="appearance:none"></div>'
      '<div><input id="c" type="checkbox" style="appearance:none;'
      'padding:2px;border:1px solid"></div>'
      '<div><input id="d" type="checkbox" style="appearance:none;'
      'width:20px;height:10px"></div>'
      '<div><input id="e" type="checkbox" style="width:20px;height:20px">'
      '</div>',
    );
    String size(String id) {
      final box = doc.boxOf(id);
      return '${box.width}x${box.height}';
    }

    expect(
      [
        for (final id in ['a', 'b', 'c', 'd', 'e']) size(id),
      ],
      ['13.0x13.0', '0.0x0.0', '6.0x6.0', '20.0x10.0', '20.0x20.0'],
    );
  });

  // It stands on its margin box, as a picture does: the 3px bottom margin
  // a checkbox has stays above the baseline, 8px down a line of 10px Ahem.
  test('a checkbox the page draws stands on its margin box', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div>x<input id="a" type="checkbox" style="appearance:none">x</div>',
    );
    expect(doc.boxOf('a').y, 5);
  });
}
