import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

// `text-align: -webkit-match-parent` is the parent's alignment, its
// `start` or `end` turned to the side the parent's direction puts it on,
// as Chrome computes it; Bootstrap's reboot writes it for table headers.
// Chrome does not read the unprefixed `match-parent`.
// It was dropped, and the `inherit` before it kept the start of the
// element's own direction.
void main() {
  ComputedStyle styleOf(String css) => StyledDocument(
    '<div id="p"><div id="t"></div></div>',
    extraCss: css,
  ).styleOfId('t');

  test('start and end take the parent direction', () {
    expect(
      styleOf(
        '#p { direction: rtl; text-align: start } '
        '#t { direction: ltr; text-align: -webkit-match-parent }',
      ).keywordOf(Prop.textAlign),
      Kw.right,
    );
    expect(
      styleOf(
        '#p { direction: rtl; text-align: end } '
        '#t { direction: ltr; text-align: -webkit-match-parent }',
      ).keywordOf(Prop.textAlign),
      Kw.left,
    );
  });

  test('the unprefixed spelling is dropped, as in Chrome', () {
    expect(
      styleOf(
        '#p { direction: rtl } #t { text-align: center; '
        'text-align: match-parent }',
      ).keywordOf(Prop.textAlign),
      Kw.center,
    );
  });

  test('other alignments are the parent one', () {
    expect(
      styleOf(
        '#p { text-align: center } '
        '#t { text-align: inherit; text-align: -webkit-match-parent }',
      ).keywordOf(Prop.textAlign),
      Kw.center,
    );
  });
}
