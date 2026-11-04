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
}
