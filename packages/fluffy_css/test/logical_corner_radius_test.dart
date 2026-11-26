import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

// The flow-relative corners, `border-start-start-radius` and the like, set
// the physical corner the element's block and inline sides meet at, as
// Chrome reads them; five of the parity sites write them and nothing else.
void main() {
  ComputedStyle styleOf(String css) => StyledDocument(
    '<div id="t"></div>',
    extraCss: css,
  ).styleOfId('t');

  test('the corners stand where they would in lines from the left', () {
    final style = styleOf(
      '#t { border-start-start-radius: 1px; border-start-end-radius: 2px; '
      'border-end-end-radius: 3px; border-end-start-radius: 4px 5px }',
    );
    expect(style.pxOf(Prop.borderTopLeftRadius), 1);
    expect(style.pxOf(Prop.borderTopRightRadius), 2);
    expect(style.pxOf(Prop.borderBottomRightRadius), 3);
    expect(style.pxOf(Prop.borderBottomLeftRadius), 4);
    expect(style.pxOf(Prop.borderBottomLeftRadiusY), 5);
  });

  test('the inline start turns with the direction', () {
    final style = styleOf(
      '#t { direction: rtl; border-start-start-radius: 6px; '
      'border-end-start-radius: 7px }',
    );
    expect(style.pxOf(Prop.borderTopRightRadius), 6);
    expect(style.pxOf(Prop.borderBottomRightRadius), 7);
    expect(style.pxOf(Prop.borderTopLeftRadius), 0);
  });

  test('the block start turns with vertical-rl', () {
    final style = styleOf(
      '#t { writing-mode: vertical-rl; border-start-start-radius: 8px; '
      'border-start-end-radius: 9px 4px }',
    );
    expect(style.pxOf(Prop.borderTopRightRadius), 8);
    expect(style.pxOf(Prop.borderBottomRightRadius), 9);
    expect(style.pxOf(Prop.borderBottomRightRadiusY), 4);
  });
}
