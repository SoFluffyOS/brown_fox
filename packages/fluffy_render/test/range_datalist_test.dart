import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A range input whose `list` names a <datalist> is 22px tall by default,
// room for its tick marks under the track, as Chrome draws it; one with no
// list, or a list that names nothing, is 16px (openprops' palette hue
// slider). The sizes are headless Chrome's.
void main() {
  test('a range input with a datalist is 22px tall', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><input id="a" type="range">'
      '<input id="b" type="range" list="dl">'
      '<input id="c" type="range" list="missing">'
      '<datalist id="dl"><option value="10"></datalist>'
      '<input id="d" type="range" list="empty"><datalist id="empty">'
      '</datalist>',
      css: 'body { margin: 0 } input { display: block; margin: 0 }',
    );
    expect(
      [
        for (final id in ['a', 'b', 'c', 'd']) doc.boxOf(id).height,
      ],
      [16, 22, 16, 22],
    );
  });
}
