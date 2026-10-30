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
}
