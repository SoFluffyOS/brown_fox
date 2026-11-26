import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

// `color-mix()` with `currentcolor` mixes the element's color, or for
// `color` itself its parent's, as Chrome computes it; it was dropped, as
// the mix was worked out when the sheet was read. Tailwind's placeholder
// color, `color-mix(in oklab, currentcolor 50%, transparent)`, is one.
void main() {
  StyledDocument documentOf(String css) => StyledDocument(
    '<div id="p"><div id="t"><div id="c"></div></div></div>',
    extraCss: css,
  );

  int colorOf(StyledDocument doc, String id, int prop) =>
      doc.styleOfId(id).numberOf(prop).toInt();

  test('color mixes with the parent color', () {
    final doc = documentOf(
      '#p { color: #ff0000 } '
      '#t { color: color-mix(in oklab, currentcolor 50%, transparent) }',
    );
    expect(colorOf(doc, 't', Prop.color), 0x80FF0000);
    expect(colorOf(doc, 'c', Prop.color), 0x80FF0000);
  });

  test('other colors mix with the element color', () {
    final doc = documentOf(
      '#t { color: #0000ff; '
      'border: 1px solid color-mix(in srgb, currentColor 25%, transparent); '
      'background-color: color-mix(in srgb, #ffffff, currentcolor) }',
    );
    expect(colorOf(doc, 't', Prop.borderTopColor), 0x400000FF);
    expect(colorOf(doc, 't', Prop.backgroundColor), 0xFF8080FF);
  });

  test('a mix of two currentcolors or of nothing parsable is dropped', () {
    final doc = documentOf(
      '#t { color: #00ff00; '
      'color: color-mix(in srgb, currentcolor, currentcolor); '
      'background-color: #123456; '
      'background-color: color-mix(in srgb, currentcolor, junk) }',
    );
    expect(colorOf(doc, 't', Prop.color), 0xFF00FF00);
    expect(colorOf(doc, 't', Prop.backgroundColor), 0xFF123456);
  });
}
