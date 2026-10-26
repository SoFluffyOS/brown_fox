import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ui.Paragraph paragraphOf(FluffyDocument doc, String id) {
    final run = doc.layout.store.runs[doc.byId(id)]!.first;
    return doc.layout.inline.paragraphFor(run);
  }

  test('text-indent shifts the first line only', () {
    final doc = layoutHtml(
      '<p id="p">aaaa bbbb cccc</p>',
      css: 'p { margin: 0; width: 100px; text-indent: 30px }',
    );
    final paragraph = paragraphOf(doc, 'p');
    final lines = paragraph.computeLineMetrics();
    expect(lines.first.left, 0);
    final spacer = paragraph.getBoxesForPlaceholders().first;
    expect(spacer.right - spacer.left, 30);
    expect(lines.length, greaterThan(1));
  });

  test('a paragraph the pool dropped is built again with its indent', () {
    final doc = layoutHtml(
      '<details open><summary id="s">Title</summary></details>'
      '<p id="p">aaaa bbbb cccc</p>',
      css: 'p { margin: 0; width: 100px; text-indent: 30px }',
    );
    for (final id in ['s', 'p']) {
      final run = doc.layout.store.runs[doc.byId(id)]!.first;
      doc.layout.paragraphs.remove(run.id);
      final spacer = doc.layout.inline
          .paragraphFor(run)
          .getBoxesForPlaceholders()
          .first;
      expect(spacer.right - spacer.left, greaterThan(10), reason: id);
    }
  });

  test('small capitals leave the line height and baseline the block sets', () {
    ({double height, double baseline}) metricsOf(String css) {
      final doc = layoutHtml(
        '<p id="p">Contents</p>',
        css: 'p { margin: 0; font: 22.4px/2 serif; $css }',
      );
      final run = doc.layout.store.runs[doc.byId('p')]!.first;
      return (height: run.height, baseline: run.baseline);
    }

    final plain = metricsOf('');
    final small = metricsOf('font-variant: all-small-caps');
    expect(small.height, lessThanOrEqualTo(plain.height + 0.01));
    expect(small.baseline, closeTo(plain.baseline, 0.01));
  });

  test('small-caps draws lowercase letters as smaller capitals', () {
    double widthOf(String text, String css) {
      final doc = layoutHtml(
        '<p id="p">$text</p>',
        css:
            'p { margin: 0; display: inline-block; font: 20px sans-serif; $css }',
      );
      return doc.layout.borderBoxInDocument(doc.byId('p')).width;
    }

    final plain = widthOf('hello world', '');
    final upper = widthOf('hello world', 'text-transform: uppercase');
    final small = widthOf('hello world', 'font-variant: small-caps');
    final allSmall = widthOf('hello world', 'font-variant: all-small-caps');
    expect(small, lessThan(upper));
    expect(small, isNot(closeTo(plain, 0.5)));
    expect(allSmall, closeTo(small, 0.01));
    final mixed = widthOf('Hello', 'font-variant: small-caps');
    final everyLetter = widthOf('Hello', 'font-variant: all-small-caps');
    expect(everyLetter, lessThan(mixed));
  });

  test('a fractional line height is kept, not rounded to whole pixels', () {
    final one = layoutHtml(
      '<p id="p">aaaa</p>',
      css:
          'p { margin: 0; width: 200px; font: 16px sans-serif; line-height: 1.1 }',
    );
    expect(
      one.layout.borderBoxInDocument(one.byId('p')).height,
      // 16 * 1.1 in sixty-fourths of a pixel, cut toward zero, as Chrome.
      17 + 38 / 64,
    );
    final three = layoutHtml(
      '<p id="p">aaaa bbbb cccc</p>',
      css:
          'p { margin: 0; width: 50px; font: 16px sans-serif; line-height: 1.1 }',
    );
    final run = three.layout.store.runs[three.byId('p')]!.first;
    expect(paragraphOf(three, 'p').numberOfLines, 3);
    expect(run.height, 3 * (17 + 38 / 64));
  });

  test('word-break: break-all lets a word wrap anywhere', () {
    final doc = layoutHtml(
      '<p id="p">abcdefghijklmnop</p>',
      css: 'p { margin: 0; width: 60px; word-break: break-all }',
    );
    expect(paragraphOf(doc, 'p').computeLineMetrics().length, greaterThan(1));
    expect(doc.layout.borderBoxInDocument(doc.byId('p')).width, 60);
  });

  test('overflow-wrap: break-word keeps a long word inside the line', () {
    final doc = layoutHtml(
      '<p id="p">abcdefghijklmnopqrstuvwxyz</p>',
      css: 'p { margin: 0; width: 80px; overflow-wrap: break-word }',
    );
    final run = doc.layout.store.runs[doc.byId('p')]!.first;
    expect(run.layoutWidth, lessThanOrEqualTo(80));
    expect(paragraphOf(doc, 'p').computeLineMetrics().length, greaterThan(1));
  });

  test('aspect-ratio sets the height from the width', () {
    final doc = layoutHtml(
      '<div id="d"></div>',
      css: '#d { width: 160px; aspect-ratio: 16 / 9 }',
    );
    expect(doc.layout.borderBoxInDocument(doc.byId('d')).height, 90);
    final square = layoutHtml(
      '<div id="d"></div>',
      css: '#d { width: 50px; aspect-ratio: 1 }',
    );
    expect(square.layout.borderBoxInDocument(square.byId('d')).height, 50);
  });

  test('text-shadow and decoration color are accepted', () {
    final doc = layoutHtml(
      '<p id="p">hello</p>',
      css:
          'p { text-shadow: 1px 2px 3px rgba(0,0,0,.5), 0 0 2px red; text-decoration: underline wavy #f00 }',
    );
    expect(doc.layout.borderBoxInDocument(doc.byId('p')).width, greaterThan(0));
  });

  test('a space collapsed across an inline boundary stays outside the box', () {
    final doc = layoutHtml(
      '<p id="p"><span>a</span>\n   <a id="l">\n   b</a></p>',
      css: 'p { margin: 0 }',
    );
    final run = doc.layout.store.runs[doc.byId('p')]!.first;
    final box = run.boxes.firstWhere((range) => range.node == doc.byId('l'));
    expect(box.end - box.start, 1);
    expect(box.start, 2);
  });
}
