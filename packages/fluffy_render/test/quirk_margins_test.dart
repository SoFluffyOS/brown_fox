import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const page =
      '<h1 id="h" style="margin:0.67em 0;font-size:32px">T</h1>'
      '<p id="p">a</p><p id="q" style="margin: 1em 0">b</p>';

  test('quirks mode drops the default margin above the first block', () {
    final quirks = layoutHtml('<body style="margin:8px">$page');
    final standards = layoutHtml(
      '<!doctype html><body style="margin:8px">$page',
    );
    expect(quirks.rect('h')[1], 8);
    expect(standards.rect('h')[1], greaterThan(20));
  });

  test('a margin the page chose is kept in quirks mode', () {
    final doc = layoutHtml(
      '<body style="margin:0"><h1 id="h" style="margin:10px 0">T</h1>',
    );
    expect(doc.rect('h')[1], 10);
  });

  test('quirks mode drops the default margin below the last block', () {
    // A view one pixel tall, so the body that fills it in quirks mode
    // stands no taller than its content.
    final quirks = layoutHtml(
      '<body style="margin:0"><p id="p">a</p>',
      height: 1,
    );
    final standards = layoutHtml(
      '<!doctype html><body style="margin:0"><p id="p">a</p>',
      height: 1,
    );
    expect(
      standards.layout.documentHeight - quirks.layout.documentHeight,
      greaterThan(10),
    );
  });

  test('an empty block before the first block does not stop the quirk', () {
    final doc = layoutHtml(
      '<body style="margin:0"><div><span style="display:none">t</span><i> </i></div>'
      '<h1 id="h" style="margin:0.67em 0;font-size:32px">T</h1>',
    );
    expect(doc.rect('h')[1], 0);
  });

  test('in quirks mode the body stands as tall as the view leaves it', () {
    final quirks = layoutHtml(
      '<body id="b" style="margin:8px">a',
      height: 600,
    );
    final standards = layoutHtml(
      '<!doctype html><body id="b" style="margin:8px">a',
      height: 600,
    );
    expect(quirks.boxOf('b').height, 584);
    expect(standards.boxOf('b').height, lessThan(100));
  });

  test('the quirk reaches a default margin that collapses through blocks '
      'into the edge of a cell', () {
    // Chrome's heights of each cell, Ahem 16px: the paragraph's 16px
    // margins drop where they would reach the cell's edge, a heading's and
    // a list's only above.
    String cell(String id, String inner) =>
        '<table><tr><td id="$id" style="padding:0">$inner</td></tr></table>';
    final doc = layoutHtml(
      '<body style="margin:0;font:16px/16px Ahem">'
      '${cell('a', '<div><div><p>a</p></div></div>')}'
      '${cell('b', '<div style="border-top:1px solid"><p>a</p></div>')}'
      '${cell('c', '<div style="padding-bottom:1px"><p>a</p></div>')}'
      '${cell('d', '<div style="display:flow-root"><p>a</p></div>')}'
      '${cell('e', '<div style="margin-top:5px"><p>a</p></div>')}'
      '${cell('f', '<div><p>a</p>b</div>')}'
      '${cell('g', '<div><div><h1>a</h1></div></div>')}'
      '${cell('h', '<ul><li>a</li></ul>')}'
      '${cell('i', '<h2>a</h2>')}',
    );
    expect(doc.boxOf('a').height, 16);
    expect(doc.boxOf('b').height, 33);
    expect(doc.boxOf('c').height, 33);
    expect(doc.boxOf('d').height, 48);
    expect(doc.boxOf('e').height, 21);
    expect(doc.boxOf('f').height, 48);
    // A heading's and a list's bottom margins are not quirky.
    expect(doc.boxOf('g').height, closeTo(53.44, 0.01));
    expect(doc.boxOf('h').height, 32);
    // 0.83em of 24px, laid out in 64ths of a pixel, is still the default.
    expect(doc.boxOf('i').height, closeTo(43.92, 0.05));
  });
}
