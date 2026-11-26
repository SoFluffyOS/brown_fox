import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  ComputedStyle styleOf(String html, {String css = '', String id = 't'}) =>
      StyledDocument(html, extraCss: css).styleOfId(id);

  int directionOf(ComputedStyle style) => style.keywordOf(Prop.direction);
  int bidiOf(ComputedStyle style) => style.keywordOf(Prop.unicodeBidi);

  test('dir="rtl" and dir="ltr" set the direction and isolate the element', () {
    final rtl = styleOf('<div id="t" dir="rtl"></div>');
    expect(directionOf(rtl), Kw.rtl);
    expect(bidiOf(rtl), Kw.isolate);
    final ltr = styleOf('<div dir="rtl"><span id="t" dir="ltr"></span></div>');
    expect(directionOf(ltr), Kw.ltr);
    expect(bidiOf(ltr), Kw.isolate);
  });

  test('the direction is inherited and the isolation is not', () {
    final style = styleOf('<div dir="rtl"><p><span id="t">x</span></p></div>');
    expect(directionOf(style), Kw.rtl);
    expect(bidiOf(style), Kw.normal);
  });

  test('an unknown value does nothing', () {
    final style = styleOf('<div id="t" dir="sideways"></div>');
    expect(directionOf(style), Kw.ltr);
    // A div isolates by itself, as Chrome's user-agent sheet has it.
    expect(bidiOf(style), Kw.isolate);
  });

  test('a rule in the page wins over the attribute', () {
    final style = styleOf(
      '<div id="t" dir="rtl"></div>',
      css: '#t { direction: ltr; unicode-bidi: normal }',
    );
    expect(directionOf(style), Kw.ltr);
    expect(bidiOf(style), Kw.normal);
  });

  test('dir="auto" takes the direction of the first strong character', () {
    expect(
      directionOf(styleOf('<div id="t" dir="auto">שלום</div>')),
      Kw.rtl,
    );
    expect(
      directionOf(styleOf('<div id="t" dir="auto">123 ... hello ש</div>')),
      Kw.ltr,
    );
    expect(
      directionOf(styleOf('<div id="t" dir="auto">123 של hello</div>')),
      Kw.rtl,
    );
    expect(directionOf(styleOf('<div id="t" dir="auto">123</div>')), Kw.ltr);
  });

  test('dir="auto" skips descendants with a direction of their own', () {
    final style = styleOf(
      '<div id="t" dir="auto"><span dir="rtl">ש</span>'
      '<bdi>ש</bdi> abc</div>',
    );
    expect(directionOf(style), Kw.ltr);
    final inner = styleOf(
      '<div id="t" dir="auto"><b>של</b> abc</div>',
    );
    expect(directionOf(inner), Kw.rtl);
  });

  test('bdi isolates its text and finds its direction, bdo overrides', () {
    final bdi = styleOf('<p><bdi id="t">שלום</bdi></p>');
    expect(directionOf(bdi), Kw.rtl);
    expect(bidiOf(bdi), Kw.isolate);
    final latin = styleOf('<p dir="rtl"><bdi id="t">abc</bdi></p>');
    expect(directionOf(latin), Kw.ltr);
    final bdo = styleOf('<p><bdo id="t">abc</bdo></p>');
    expect(bidiOf(bdo), Kw.isolateOverride);
    final named = styleOf('<p><bdo id="t" dir="rtl">abc</bdo></p>');
    expect(directionOf(named), Kw.rtl);
    expect(bidiOf(named), Kw.isolateOverride);
  });

  test('the attribute turns flow-relative sides and text-align start', () {
    final style = styleOf(
      '<div id="t" dir="rtl"></div>',
      css: '#t { margin-inline-start: 20px; text-align: start }',
    );
    expect(style.pxOf(Prop.marginRight), 20);
    expect(style.textAlign, Kw.right);
  });

  test(':dir() matches the directionality of the element', () {
    ComputedStyle marked(String html) => styleOf(
      html,
      css: ':dir(rtl) { color: red } :dir(ltr) { color: blue }',
    );
    final red = marked('<div dir="rtl"><p><span id="t">x</span></p></div>');
    final blue = marked('<div dir="rtl"><span id="t" dir="ltr">x</span></div>');
    final plain = marked('<div id="t">x</div>');
    final auto = marked('<div id="t" dir="auto">\u05E9</div>');
    expect(red.color, isNot(blue.color));
    expect(plain.color, blue.color);
    expect(auto.color, red.color);
  });

  test('lang gives the language its text is in, inherited, as Chrome maps '
      'it to -webkit-locale', () {
    String localeOf(String html) {
      final document = StyledDocument(html);
      return switch (document.styleOfId('t').rawAtom(Prop.webkitLocale)) {
        < 0 => 'auto',
        final atom => document.arena.atoms.resolve(atom),
      };
    }

    expect(
      localeOf('<div lang="ja-JP"><p><span id="t">x</span></p></div>'),
      '"ja-JP"',
    );
    expect(localeOf('<div lang="ko"><p id="t" lang="">x</p></div>'), 'auto');
    expect(localeOf('<p id="t">x</p>'), 'auto');
  });
}
