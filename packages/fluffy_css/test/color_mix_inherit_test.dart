import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

// A color mixed with `currentcolor` is handed down as Chrome computes it:
// `color` mixed, its children inheriting the color; any other color, as
// `-webkit-text-fill-color` or `fill`, and one taken with `inherit`,
// mixed again with each child's own color.
void main() {
  StyledDocument documentOf(String css) => StyledDocument(
    '<div id="p"><div id="c"><div id="g"></div></div>'
    '<div id="d"></div></div>',
    extraCss: css,
  );

  int colorOf(StyledDocument doc, String id, int prop) =>
      doc.styleOfId(id).numberOf(prop).toInt();

  test('an inherited mix is mixed with the child color', () {
    final doc = documentOf(
      '#p { color: #ff0000; '
      '-webkit-text-fill-color: color-mix(in srgb, currentcolor 50%, '
      'transparent); fill: color-mix(in srgb, currentcolor 50%, '
      'transparent) } '
      '#c { color: #0000ff } #g { color: #00ff00 }',
    );
    expect(colorOf(doc, 'p', Prop.textFillColor), 0x80FF0000);
    expect(colorOf(doc, 'c', Prop.textFillColor), 0x800000FF);
    expect(colorOf(doc, 'g', Prop.textFillColor), 0x8000FF00);
    expect(colorOf(doc, 'c', Prop.fill), 0x800000FF);
  });

  test('inherit takes the mix, mixed with the child color', () {
    final doc = documentOf(
      '#p { color: #ff0000; '
      'border: 1px solid color-mix(in srgb, currentcolor 50%, '
      'transparent) } '
      '#d { color: #0000ff; border-top-color: inherit }',
    );
    expect(colorOf(doc, 'p', Prop.borderTopColor), 0x80FF0000);
    expect(colorOf(doc, 'd', Prop.borderTopColor), 0x800000FF);
  });

  test('color is inherited as mixed', () {
    final doc = documentOf(
      '#p { color: #ff0000 } '
      '#c { color: color-mix(in srgb, currentcolor 50%, transparent) }',
    );
    expect(colorOf(doc, 'c', Prop.color), 0x80FF0000);
    expect(colorOf(doc, 'g', Prop.color), 0x80FF0000);
  });
}
