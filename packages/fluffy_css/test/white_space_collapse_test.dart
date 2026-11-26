import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

int _whiteSpace(String css, {String parent = ''}) => StyledDocument(
  '<div id="p" style="$parent"><div id="t">x</div></div>',
  extraCss: '#t { $css }',
).styleOfId('t').whiteSpace;

/// `white-space-collapse` sets how spaces and breaks collapse and leaves
/// wrapping to `text-wrap-mode`, as the `white-space` shorthand's two
/// longhands do in Chrome.
void main() {
  test('each value collapses as white-space does, lines wrapping', () {
    expect(_whiteSpace('white-space-collapse: collapse'), Kw.normal);
    expect(_whiteSpace('white-space-collapse: preserve'), Kw.preWrap);
    expect(_whiteSpace('white-space-collapse: preserve-breaks'), Kw.preLine);
    expect(_whiteSpace('white-space-collapse: break-spaces'), Kw.breakSpaces);
  });

  test('wrapping stays as text-wrap-mode or white-space left it', () {
    expect(
      _whiteSpace('text-wrap-mode: nowrap; white-space-collapse: preserve'),
      Kw.pre,
    );
    expect(
      _whiteSpace('white-space: nowrap; white-space-collapse: preserve'),
      Kw.pre,
    );
    expect(
      _whiteSpace('white-space: pre; white-space-collapse: collapse'),
      Kw.nowrap,
    );
    expect(
      _whiteSpace('white-space-collapse: preserve; white-space: normal'),
      Kw.normal,
    );
  });

  test('it inherits, and a bad value is dropped', () {
    expect(
      _whiteSpace('', parent: 'white-space-collapse: preserve'),
      Kw.preWrap,
    );
    expect(
      _whiteSpace('white-space: pre-line; white-space-collapse: nowrap'),
      Kw.preLine,
    );
    expect(
      _whiteSpace(
        'white-space-collapse: inherit',
        parent: 'white-space-collapse: preserve-breaks',
      ),
      Kw.preLine,
    );
  });
}
