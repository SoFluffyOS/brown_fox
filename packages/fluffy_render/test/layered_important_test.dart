import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `!important` turns the order of cascade layers around: an important
// declaration in an earlier layer beats one in a later layer and one
// outside any layer, as Chrome cascades them. github.com/pricing hides its
// monthly prices with Primer's `@layer primer-css-base { [hidden][hidden]
// { display: none !important } }`, which the engine let an unlayered
// `.d-lg-flex { display: flex !important }` beat: every hidden price showed.
void main() {
  const css = '''
@layer base, theme;
@layer base { [hidden] { display: none !important } .c { color: red !important } }
@layer theme { .c { color: lime !important } .n { color: red } }
.x { display: flex !important }
.c { color: blue !important }
.n { color: blue }
''';

  test('a layered important declaration beats an unlayered one', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><div id="a" hidden class="x">a</div><p id="p">p</p>',
      css: css,
    );
    expect(doc.boxOf('p').y, doc.boxOf('a').y);
    expect(doc.boxOf('a').height, 0);
  });

  test('an earlier layer\'s important declaration beats a later one\'s', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><p id="c" class="c">c</p>',
      css: css,
    );
    expect(doc.styles.styleOf(doc.byId('c')).color, 0xFFFF0000);
  });

  test('declarations without importance keep the order of layers', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><p id="n" class="n">n</p>',
      css: css,
    );
    expect(doc.styles.styleOf(doc.byId('n')).color, 0xFF0000FF);
  });
}
