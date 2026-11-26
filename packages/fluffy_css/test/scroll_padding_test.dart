import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

double widthOf(String css) => StyledDocument(
  '<p id="t">x</p>',
  extraCss: css,
).styleOfId('t').pxOf(Prop.width);

// scroll-padding and scroll-margin are properties Chrome knows, so a rule
// under `@supports (scroll-padding-top: 10px)` applies: XenForo forums
// (forums.freebsd.org) set their anchor targets 0 tall there, and kept
// them 79.6px tall and pulled up by as much without it.
void main() {
  test('scroll-padding and scroll-margin are supported', () {
    expect(
      widthOf('@supports (scroll-padding-top: 10px) { #t { width: 7px } }'),
      7,
    );
    expect(
      widthOf('@supports (scroll-padding: 1px 2px) { #t { width: 7px } }'),
      7,
    );
    expect(
      widthOf('@supports (scroll-padding-left: auto) { #t { width: 7px } }'),
      7,
    );
    expect(
      widthOf('@supports (scroll-margin-top: -4px) { #t { width: 7px } }'),
      7,
    );
    expect(widthOf('@supports (scroll-margin: 1px) { #t { width: 7px } }'), 7);
  });

  test('values they do not take are not', () {
    expect(
      widthOf('@supports (scroll-padding-top: red) { #t { width: 7px } }'),
      0,
    );
    expect(
      widthOf('@supports (scroll-margin-top: auto) { #t { width: 7px } }'),
      0,
    );
  });
}
