import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  ComputedStyle styleOf(String css, {String id = 't'}) => StyledDocument(
    '<div id="p"><div id="t"></div></div>',
    extraCss: css,
  ).styleOfId(id);

  test('inline sides follow the direction', () {
    final style = styleOf(
      '#t { direction: rtl; margin-inline-start: 20px; '
      'padding-inline-end: 7px; border-inline-start: 3px solid }',
    );
    expect(style.pxOf(Prop.marginRight), 20);
    expect(style.pxOf(Prop.marginLeft), 0);
    expect(style.pxOf(Prop.paddingLeft), 7);
    expect(style.pxOf(Prop.borderRightWidth), 3);
  });

  test('block and inline sides and sizes turn with vertical-rl', () {
    final style = styleOf(
      '#t { writing-mode: vertical-rl; margin-block-start: 10px; '
      'padding-inline: 3px 9px; inline-size: 70px; max-block-size: 30px; '
      'inset-block-end: 4px }',
    );
    expect(style.pxOf(Prop.marginRight), 10);
    expect(style.pxOf(Prop.paddingTop), 3);
    expect(style.pxOf(Prop.paddingBottom), 9);
    expect(style.pxOf(Prop.height), 70);
    expect(style.pxOf(Prop.maxWidth), 30);
    expect(style.pxOf(Prop.left), 4);
  });

  test('vertical-lr starts blocks at the left, sideways-lr lines at the '
      'bottom', () {
    final lr = styleOf(
      '#t { writing-mode: vertical-lr; margin-block-start: 5px }',
    );
    expect(lr.pxOf(Prop.marginLeft), 5);
    final sideways = styleOf(
      '#t { writing-mode: sideways-lr; padding-inline-start: 6px }',
    );
    expect(sideways.pxOf(Prop.paddingBottom), 6);
    final upside = styleOf(
      '#t { writing-mode: vertical-rl; direction: rtl; '
      'padding-inline-start: 2px }',
    );
    expect(upside.pxOf(Prop.paddingBottom), 2);
  });

  test('the mode and direction come from the parent when not set', () {
    final style = styleOf(
      '#p { writing-mode: vertical-lr; direction: rtl } '
      '#t { margin-inline-end: 8px; block-size: 12px }',
    );
    expect(style.keywordOf(Prop.direction), Kw.rtl);
    expect(style.pxOf(Prop.marginTop), 8);
    expect(style.pxOf(Prop.width), 12);
  });

  test('a later physical declaration wins over a logical one, and the '
      'other way round', () {
    final physicalLast = styleOf(
      '#t { direction: rtl; margin-inline-start: 5px; margin-right: 7px }',
    );
    expect(physicalLast.pxOf(Prop.marginRight), 7);
    final logicalLast = styleOf(
      '#t { direction: rtl; margin-right: 7px; margin-inline-start: 5px }',
    );
    expect(logicalLast.pxOf(Prop.marginRight), 5);
  });

  test('a logical property through var() turns too', () {
    final style = styleOf(
      '#t { --gap: 6px; writing-mode: vertical-rl; '
      'margin-inline-start: var(--gap) }',
    );
    expect(style.pxOf(Prop.marginTop), 6);
    expect(style.pxOf(Prop.marginLeft), 0);
  });

  test('text-align start and end follow the direction', () {
    expect(styleOf('#t { direction: rtl }').textAlign, Kw.right);
    expect(
      styleOf('#t { direction: rtl; text-align: end }').textAlign,
      Kw.left,
    );
    expect(styleOf('#t { text-align: start }').textAlign, Kw.start);
  });

  test('the default sheet sets lists and quotes on the sides of the flow', () {
    final doc = StyledDocument(
      '<div style="direction:rtl"><ul id="u"></ul><blockquote id="q">'
      '</blockquote></div>',
    );
    expect(doc.styleOfId('u').pxOf(Prop.paddingRight), 40);
    expect(doc.styleOfId('u').pxOf(Prop.paddingLeft), 0);
    expect(doc.styleOfId('q').pxOf(Prop.marginRight), 40);
  });

  test('revert on a physical side takes the user agent value of the side '
      'its logical declaration set in the writing mode', () {
    final doc = StyledDocument(
      '<div style="writing-mode:vertical-rl"><p id="r"></p><p id="t"></p>'
      '<p id="l"></p><p id="s"></p></div>',
      extraCss:
          '#r { margin-right: revert } #t { margin-top: revert } '
          '#l { margin-left: revert; margin-block-start: revert } '
          '#s { writing-mode: vertical-lr; margin-left: revert }',
    );
    expect(doc.styleOfId('r').pxOf(Prop.marginRight), 16);
    expect(doc.styleOfId('t').pxOf(Prop.marginTop), 0);
    expect(doc.styleOfId('l').pxOf(Prop.marginLeft), 16);
    expect(doc.styleOfId('l').pxOf(Prop.marginRight), 16);
    expect(doc.styleOfId('s').pxOf(Prop.marginLeft), 16);
  });
}
