import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

/// A page whose sheet tests the `class` attribute by substring, as
/// yna.co.kr's does thousands of times.
StyleEngine _styled(String body, String css) {
  final arena = DocumentArena(AtomTable());
  HtmlParser(arena).parse(StringSourceText('<html><body>$body</body></html>'));
  return StyleEngine(arena)
    ..styleOnDemand = false
    ..addAuthorSheet(css)
    ..resolveAll();
}

int _byId(StyleEngine engine, String id) =>
    engine.arena.elementById(engine.arena.atoms.intern(id));

void main() {
  final css = StringBuffer();
  for (var index = 0; index < 60; index++) {
    css.write('[class*="box$index-"] { margin-left: ${index + 1}px }');
    css.write('.wrap [class*="tit$index"] { margin-top: ${index + 1}px }');
  }
  css.write('[class*="BOX7-" i] { padding-left: 3px }');
  css.write('[class*="tag"] b { padding-top: 4px }');
  final body = StringBuffer('<div class="wrap">');
  for (var index = 0; index < 100; index++) {
    body.write(
      '<p class="box${index % 60}-a tit${index % 7}x" id="p$index">'
      '<b>x</b></p>',
    );
  }
  body.write('<i class="tag" id="tag"><b id="bold">y</b></i></div>');

  test('an element is tried only against the rules whose test of its '
      'attribute passes for its value', () {
    final engine = _styled(body.toString(), css.toString());
    final arena = engine.arena;
    // Each paragraph meets its own box and title rules, not all 120.
    expect(engine.stats.candidates, lessThan(1000));
    for (final index in [0, 7, 42, 99]) {
      final style = engine.styleOf(_byId(engine, 'p$index'));
      expect(style.pxOf(Prop.marginLeft), index % 60 + 1, reason: 'p$index');
      expect(style.pxOf(Prop.marginTop), index % 7 + 1, reason: 'p$index');
      expect(
        style.pxOf(Prop.paddingLeft),
        switch (index % 60 == 7) {
          true => 3,
          false => 0,
        },
        reason: 'p$index',
      );
    }
    expect(engine.styleOf(_byId(engine, 'bold')).pxOf(Prop.paddingTop), 4);
    // A class set by script is read as it is now.
    final tag = _byId(engine, 'tag');
    arena.setAttribute(tag, arena.atoms.intern('class'), 'box3-z');
    engine
      ..flagAll()
      ..resolveDirty();
    expect(engine.styleOf(tag).pxOf(Prop.marginLeft), 4);
    expect(engine.styleOf(_byId(engine, 'bold')).pxOf(Prop.paddingTop), 0);
  });
}
