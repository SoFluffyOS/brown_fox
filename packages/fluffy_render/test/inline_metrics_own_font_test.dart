import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// On a screen of two pixels to the CSS pixel a font whose descent rounds
// down lends it a pixel of its ascent, as Chrome on Linux keeps it: Noto
// Sans CJK at 16px is 37.12 and 9.216 device pixels, kept as 36 and 10.
// The Hangul of a Korean page in that font, measured apart as the text a
// font draws, did not borrow and stood half a pixel above the box: Chrome's
// lines are 23px there, where they were 23.5.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('text the style\'s own font draws adds nothing to its box', () {
    final doc = layoutHtml(
      '<p id="p" style="font-size:16px;line-height:normal">x</p>',
    );
    final style = doc.layout.style(doc.byId('p'));
    const cjk = (ascent: 1.16, descent: 0.288, gap: 0.0);
    final metrics = InlineMetrics(
      DeviceUnits(2),
      (style) => cjk,
      (style, group, sample, face, leading) => cjk,
    );
    expect(metrics.font(style), (ascent: 18.0, descent: 5.0, lineGap: 0.0));
    expect(metrics.usedFontBox(style, 0xAC00, '한'), isNull);
  });
}
