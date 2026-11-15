import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A drop-down select with `appearance: base-select` is laid out as Chrome's
// customizable select: the font, line height and colour of its parent, a
// 1px border, 0.25em of padding across its lines and 0.5em along them, and
// in it the selected option's label, a 0.5em gap and the picker icon, 0.6592
// of an em wide; its border box at least 24px each way. Headless Chrome:
// 77.47 x 30 at 16px/20px Liberation Sans for "Alpha", 59.47 x 24 without
// padding or border, 36.55 x 30 for an empty label (vertical's
// #out_selectHack select was 19 x 69, the platform select's size). Ahem
// draws every glyph a font size wide.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a base-select select is its label, a gap and the picker icon', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><style>.b { appearance: base-select }</style>'
      '<body style="margin:0;font:20px/30px Ahem">'
      '<div><select id="a" class="b"><option>xx</option>'
      '<option>xxxxxxxx</option></select></div>'
      '<div><select id="b" class="b"><option>x</option>'
      '<option selected>xxx</option></select></div>'
      '<div><select id="c" class="b"><option></option></select></div>'
      '<div style="font:10px/10px Ahem"><select id="d" class="b" '
      'style="padding:0;border:0"><option>xx</option></select></div>',
    );
    List<double> size(String id) {
      final box = doc.boxOf(id);
      return [
        (box.width * 100).roundToDouble() / 100,
        (box.height * 100).roundToDouble() / 100,
      ];
    }

    // 40 + 10 + 13.18 inside 10 + 10 of padding and 2 of border; 30 + 5 +
    // 5 + 2 down.
    expect(size('a'), [85.18, 42.0]);
    expect(size('b'), [105.18, 42.0]);
    expect(size('c'), [45.18, 42.0]);
    // 20 + 5 + 6.59 across; 10 down, lifted to 24.
    expect(size('d'), [31.59, 24.0]);
  });

  // It stands on its label's baseline: a line of 16px/20px Ahem holding one
  // is its 30px tall, as in Chrome, not 35px as with a baseline at its foot.
  test('a base-select select stands on the baseline of its label', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:16px/20px Ahem">'
      '<div id="l">x<select style="appearance:base-select">'
      '<option>x</option></select>x</div>',
    );
    expect(doc.boxOf('l').height, 30);
  });

  test('a select the platform draws keeps its size', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:20px/30px Ahem">'
      '<div><select id="a"><option>xx</option></select></div>'
      '<div><select id="b" multiple style="appearance:base-select">'
      '<option>xx</option></select></div>',
    );
    final plain = doc.boxOf('a');
    final list = doc.boxOf('b');
    expect([plain.width, plain.height], [49.0, 18.0]);
    double r(double v) => (v * 100).roundToDouble() / 100;
    expect([r(list.width), r(list.height)], [32.66, 70.0]);
  });
}
