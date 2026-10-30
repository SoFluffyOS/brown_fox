import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Minified style sheets drop the space between two functions:
// spectrum-web-components writes `padding: calc(...)calc(...)`.
void main() {
  test('values written without a space between two calc() are two values', () {
    final doc = layoutHtml(
      '<div id="a">x</div><div id="b">x</div>',
      css:
          '#a { padding: calc(2 * 10px)calc(3 * 10px); width: 100px } '
          '#b { padding: calc(var(--n) * 10px)calc(var(--n) * 5px); '
          '--n: 2; width: 100px }',
    );
    expect(doc.boxOf('a').width, 160);
    expect(doc.boxOf('b').width, 120);
  });

  test('a number right after a closing calc() is the next value', () {
    final doc = layoutHtml(
      '<div id="p" style="overflow: hidden"><div id="c">x</div></div>',
      css: 'body { margin: 0 } #c { margin: calc(2 * 10px)0 calc(3 * 5px) }',
    );
    expect(doc.boxOf('c').y, 20);
    expect(doc.boxOf('c').x, 0);
  });
}
