import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart' as harness;
import 'package:flutter_test/flutter_test.dart';

/// Tables are laid out in standards mode here; quirks mode has its own test.
FluffyDocument layoutHtml(String html, {String css = '', double width = 400}) =>
    harness.layoutHtml('<!doctype html>$html', css: css, width: width);

void main() {
  const reset = 'table { border-spacing: 0 } td, th { padding: 0 }';

  test('columns size from the widest cell', () {
    final doc = layoutHtml(
      '<table id="t"><tr><td id="a">ab</td><td id="b">abcd</td></tr>'
      '<tr><td id="c">abcdef</td><td id="d">a</td></tr></table>',
      css: reset,
    );
    expect(doc.boxOf('t').width, 100);
    expect(doc.boxOf('a').width, 60);
    expect(doc.boxOf('b').x, 60);
    expect(doc.boxOf('b').width, 40);
    expect(doc.boxOf('c').y, 10);
  });

  test('rows take the height of their tallest cell', () {
    final doc = layoutHtml(
      '<table><tr><td id="a" style="height:30px">x</td><td id="b">y</td></tr><tr><td id="c">z</td></tr></table>',
      css: reset,
    );
    expect(doc.boxOf('b').height, 30);
    expect(doc.boxOf('c').y, 30);
  });

  test('colspan cells span columns', () {
    final doc = layoutHtml(
      '<table id="t"><tr><td id="a">ab</td><td id="b">cd</td></tr><tr><td id="c" colspan="2">abcdefghij</td></tr></table>',
      css: reset,
    );
    expect(doc.boxOf('c').width, 100);
    expect(doc.boxOf('t').width, 100);
  });

  test('table sections and spacing', () {
    final doc = layoutHtml(
      '<table id="t" style="border-spacing:5px"><thead><tr><td id="h">a</td></tr></thead><tbody><tr><td id="b">b</td></tr></tbody></table>',
      css: 'td { padding: 0 }',
    );
    expect(doc.boxOf('h').y, 5);
    expect(doc.boxOf('b').y, 20);
    expect(doc.boxOf('t').width, 20);
  });

  test('a table with a width stretches its columns', () {
    final doc = layoutHtml(
      '<table id="t" style="width:200px"><tr><td id="a">ab</td><td id="b">ab</td></tr></table>',
      css: reset,
    );
    expect(doc.boxOf('t').width, 200);
    expect(doc.boxOf('a').width, 100);
  });

  test('narrow tables wrap cell content down to min-content', () {
    final doc = layoutHtml(
      '<table id="t" style="width:60px"><tr><td id="a">aaaa bbbb</td><td id="b">cccc dddd</td></tr></table>',
      css: reset,
    );
    expect(doc.boxOf('t').width, 80);
    expect(doc.boxOf('a').height, 20);
  });

  test('th is bold and centered through the user agent sheet', () {
    final doc = layoutHtml(
      '<table><tr><th id="h">ab</th></tr></table>',
      css: reset,
    );
    expect(doc.boxOf('h').width, 20);
  });

  test('quirks mode resets what tables inherit, standards mode keeps it', () {
    const css = 'body { font-size: 20px; text-align: right }';
    const table = '<table><tr><td id="c">x</td></tr></table>';
    final standards = harness.layoutHtml('<!doctype html>$table', css: css);
    final quirks = harness.layoutHtml(table, css: css);
    expect(standards.styles.styleOf(standards.byId('c')).fontSize, 20);
    expect(quirks.styles.styleOf(quirks.byId('c')).fontSize, 16);
    expect(quirks.styles.styleOf(quirks.byId('c')).textAlign, Kw.start);
  });
}
