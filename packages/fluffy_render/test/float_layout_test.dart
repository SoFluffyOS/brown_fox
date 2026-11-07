import 'dart:ui';
import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

Rect box(FluffyDocument doc, String id) =>
    doc.layout.borderBoxInDocument(doc.byId(id));

/// Where the first line of the text of [id] starts, each line standing in
/// the room the floats beside it leave.
double lineStart(FluffyDocument doc, String id) {
  final runs = doc.layout.store.runs[doc.byId(id)] ?? const [];
  if (runs.isEmpty) return double.nan;
  final run = runs.first;
  final lines = doc.layout.inline.paragraphFor(run).computeLineMetrics();
  return run.x + lines.first.left;
}

void main() {
  _floatEditTests();
  const css = '.l { float: left } .r { float: right } p { margin: 0 }';

  test('an empty box that clears no float still collapses through', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0"><div id="a">'
      '<div style="height:40px"></div>'
      '<div style="margin:10px 0;clear:both"></div></div>'
      '<div id="b"><div style="float:left;width:10px;height:60px"></div>'
      '<div style="height:40px"></div>'
      '<div style="margin:10px 0;clear:both"></div></div>',
    );
    expect(box(doc, 'a').height, 40);
    expect(box(doc, 'b').top, 50);
    expect(box(doc, 'b').height, 60);
  });

  test('the anonymous table around a loose cell keeps beside a float, as '
      'a table does', () {
    final doc = layoutHtml(
      '<div style="width:300px"><div style="float:left;width:72px;'
      'height:50px;margin-right:12px"></div><div><strong id="c" '
      'style="display:table-cell">some words that wrap around</strong>'
      '</div></div>',
    );
    final cell = box(doc, 'c');
    expect(cell.left, 84);
    expect(cell.width, lessThanOrEqualTo(216));
  });

  test('the anonymous table around a loose cell goes below a float it does '
      'not fit beside', () {
    final doc = layoutHtml(
      '<div style="width:300px"><div style="float:left;width:300px;'
      'height:50px"></div><div><strong id="c" style="display:table-cell">'
      'words</strong></div></div>',
    );
    final cell = box(doc, 'c');
    expect(cell.left, 0);
    expect(cell.top, 50);
  });

  test('a left float sits at the left edge and takes its own size', () {
    final doc = layoutHtml(
      '<div class="l" id="f" style="width:50px;height:30px"></div><p id="p">x</p>',
      css: css,
    );
    expect(box(doc, 'f'), const Rect.fromLTWH(0, 0, 50, 30));
  });

  test(
    'floats in a block keep their place when its first child has a margin',
    () {
      final doc = layoutHtml(
        '<div style="width:600px"><div class="l" style="width:300px;height:100px"></div>'
        '<div style="overflow:hidden"><div id="o" style="clear:both">'
        '<h3 style="margin:20px 0;height:20px">T</h3>'
        '<div class="l" id="f" style="width:50px;height:15px"></div></div>'
        '<nav><h4 id="n" style="margin:20px 0 0">x</h4></nav></div></div>',
        css: css,
      );
      expect(box(doc, 'f').top, 60);
      expect(lineStart(doc, 'n'), 50);
    },
  );

  test('a right float sits at the right edge', () {
    final doc = layoutHtml(
      '<div class="r" id="f" style="width:50px;height:30px"></div><p>x</p>',
      css: css,
      width: 300,
    );
    expect(box(doc, 'f'), const Rect.fromLTWH(250, 0, 50, 30));
  });

  test('a float without a width shrinks to its content', () {
    final doc = layoutHtml('<div class="l" id="f">abcd</div>', css: css);
    expect(box(doc, 'f').width, 40);
  });

  test('floats line up side by side and wrap when the row is full', () {
    final doc = layoutHtml(
      '<div class="l" id="a" style="width:100px;height:20px"></div>'
      '<div class="l" id="b" style="width:100px;height:20px"></div>'
      '<div class="l" id="c" style="width:100px;height:20px"></div>',
      css: css,
      width: 250,
    );
    expect(box(doc, 'b').left, 100);
    expect(box(doc, 'c').left, 0);
    expect(box(doc, 'c').top, 20);
  });

  test('text beside a float starts after it and returns below it', () {
    final doc = layoutHtml(
      '<div class="l" style="width:100px;height:10px"></div>'
      '<p id="p">aaaa bbbb</p><p id="q">cccc</p>',
      css: css,
      width: 300,
    );
    expect(lineStart(doc, 'p'), 100);
    expect(doc.layout.store.runs[doc.byId('p')]?.first.y, 0);
  });

  test('a block that wraps around a float keeps its own box', () {
    final doc = layoutHtml(
      '<div class="l" style="width:100px;height:50px"></div><p id="p">hi</p>',
      css: css,
    );
    expect(box(doc, 'p').left, 0);
    expect(box(doc, 'p').width, 400);
  });

  test('a parent does not contain its floats unless it clips', () {
    final doc = layoutHtml(
      '<div id="a"><div class="l" style="width:10px;height:40px"></div></div>'
      '<div id="b" style="overflow:hidden"><div class="l" style="width:10px;height:40px"></div></div>',
      css: css,
    );
    expect(box(doc, 'a').height, 0);
    expect(box(doc, 'b').height, 40);
  });

  test('clear moves a block below the floats', () {
    final doc = layoutHtml(
      '<div class="l" style="width:10px;height:40px"></div>'
      '<div id="c" style="clear:both;height:5px"></div>',
      css: css,
    );
    expect(box(doc, 'c').top, 40);
  });

  test('a clipping block beside a float is narrowed and moved over', () {
    final doc = layoutHtml(
      '<div class="l" style="width:100px;height:50px"></div>'
      '<div id="m" style="overflow:hidden;height:20px"></div>',
      css: css,
      width: 300,
    );
    final m = box(doc, 'm');
    expect(m.left, 100);
    expect(m.width, 200);
  });

  test('a box filling its line beside a float keeps its margins over the '
      'float and resolves them against the whole width', () {
    final doc = layoutHtml(
      '<div class="r" style="width:100px;height:50px"></div>'
      '<div id="m" style="display:flex;height:20px;margin:0 30% 0 10px">'
      '</div><div class="l" style="width:40px;height:50px"></div>'
      '<div id="n" style="overflow:hidden;height:20px;margin-left:10px"></div>',
      css: css,
      width: 400,
    );
    final m = box(doc, 'm');
    expect([m.left, m.width], [10, 270]);
    final n = box(doc, 'n');
    expect([n.left, n.width], [40, 260]);
  });

  test('a float inside a floated container stays inside it', () {
    final doc = layoutHtml(
      '<div class="l" id="outer"><div class="l" style="width:30px;height:20px"></div>'
      '<div class="l" style="width:30px;height:20px"></div></div>',
      css: css,
    );
    expect(box(doc, 'outer').width, 60);
    expect(box(doc, 'outer').height, 20);
  });

  test('the float property needs no restyle path to blockify inline boxes', () {
    final doc = layoutHtml('<span class="l" id="s">ab</span>', css: css);
    expect(doc.styles.styleOf(doc.byId('s')).display, Kw.block);
    expect(box(doc, 's').width, 20);
  });

  test('a block holding only floats keeps its top margin', () {
    final doc = layoutHtml(
      '<div style="height:20px"></div>'
      '<section style="margin:30px 0"><div id="f" style="float:left;width:10px;height:10px"></div></section>'
      '<div id="after" style="clear:both;height:5px"></div>',
    );
    // The float sits below the section's 30px top margin.
    expect(box(doc, 'f').top, 50);
  });

  test('clearance puts the border edge at the float bottom, margin or not', () {
    final doc = layoutHtml(
      '<div id="w"><div class="l" style="width:50px;height:50px;margin-bottom:20px"></div>'
      '<p id="p" style="clear:both;margin-top:10px;height:5px"></p></div>',
      css: css,
    );
    expect(box(doc, 'p').top, 70);
    expect(box(doc, 'w').top, 0);
  });

  test('a clear that needs no clearance keeps the margin', () {
    final doc = layoutHtml(
      '<div class="l" style="width:50px;height:20px"></div>'
      '<p id="p" style="clear:both;margin-top:30px;height:5px"></p>',
      css: css,
    );
    expect(box(doc, 'p').top, 30);
  });
}

String _longPage(int blocks) {
  final out = StringBuffer(
    '<div class="l" style="width:100px;height:60px"></div>',
  );
  for (var index = 0; index < blocks; index++) {
    out.write(
      '<div class="sec"><p id="p$index">paragraph $index text</p></div>',
    );
  }
  return out.toString();
}

Map<String, Rect> _boxes(FluffyDocument doc, int blocks) => {
  for (var index = 0; index < blocks; index++) 'p$index': box(doc, 'p$index'),
};

void _edit(FluffyDocument doc, String id, String text) {
  final paragraph = doc.byId(id);
  final textNode = doc.arena.firstChildIdx[paragraph];
  doc.arena.textOverrides[textNode] = text;
  doc.arena.markDirty(textNode, DirtyFlags.all);
  doc.arena.markDirty(paragraph, DirtyFlags.all);
}

void _floatEditTests() {
  const css = '.l { float: left } .sec { margin: 0 } p { margin: 0 }';

  test('an edit far below a float lays out only its own chain', () {
    final doc = layoutHtml(_longPage(300), css: css, width: 400);
    final before = doc.layout.blocksLaidOut;
    _edit(
      doc,
      'p200',
      'a much longer paragraph that wraps onto lines '
          'because the box is narrow enough to need it',
    );
    doc.pump(400, 600);
    expect(doc.layout.blocksLaidOut - before, lessThan(20));
    final fresh = layoutHtml(_longPage(300), css: css, width: 400);
    _edit(
      fresh,
      'p200',
      'a much longer paragraph that wraps onto lines '
          'because the box is narrow enough to need it',
    );
    fresh.layout.store.invalidateAll();
    fresh.pump(400, 600);
    expect(_boxes(doc, 300), _boxes(fresh, 300));
    expect(box(doc, 'p299').top, greaterThan(box(doc, 'p0').top + 2000));
  });

  test('a block a float reaches is laid out again when the float grows', () {
    final doc = layoutHtml(_longPage(20), css: css, width: 400);
    expect(lineStart(doc, 'p0'), 100);
    final floatNode = doc.arena.firstChildIdx[doc.byTag('body')];
    doc.arena.setAttribute(
      floatNode,
      Atoms.style,
      'width:100px;height:200px',
    );
    doc.pump(400, 600);
    expect(lineStart(doc, 'p5'), 100);
    doc.arena.setAttribute(floatNode, Atoms.style, 'width:100px;height:10px');
    doc.pump(400, 600);
    expect(lineStart(doc, 'p5'), 0);
  });

  test('a float after the text of a line sits on that line when it fits', () {
    final doc = layoutHtml(
      '<div style="width:300px;font:10px Ahem;line-height:10px">'
      '<span>aaaaaaaaaaaaaaaaaaaa</span>'
      '<div id="f" style="float:right;width:50px;height:10px"></div></div>',
    );
    expect(doc.boxOf('f').y, 0);
    expect(doc.boxOf('f').x, 250);
  });

  test('a float after the text of a line goes below it when it does not '
      'fit, and the text keeps its line', () {
    final doc = layoutHtml(
      '<div id="c" style="width:300px;font:10px Ahem;line-height:10px">'
      '<span id="t">aaaaaaaaaaaaaaaaaaaa</span>'
      '<div id="f" style="float:right;width:150px;height:10px"></div></div>',
    );
    expect(doc.boxOf('f').y, 10);
    final runs = doc.layout.store.runs[doc.byId('c')] ?? const [];
    expect(runs.single.height, 10);
  });

  test('a float after an empty inline box stays where it was met', () {
    final doc = layoutHtml(
      '<div style="width:300px;font:10px Ahem;line-height:10px">'
      '<div style="height:20px"></div><span id="s"></span>'
      '<div id="f" style="float:left;width:50px;height:10px"></div></div>',
    );
    expect(doc.boxOf('f').y, 20);
    expect(doc.boxOf('f').width, 50);
  });

  test('<br clear> moves what follows below the floats', () {
    final doc = layoutHtml(
      '<div style="width:300px;font:10px Ahem;line-height:10px">'
      '<div style="float:left;width:10px;height:50px"></div>a<br clear="all">'
      '<div id="after" style="height:5px"></div></div>',
    );
    expect(doc.boxOf('after').y, 50);
  });

  test('floats side by side with white space between them add up in a '
      'shrink-to-fit box', () {
    final doc = layoutHtml(
      '<div id="o" style="float:right">'
      '<div style="float:left;width:50px;height:10px"></div> '
      '<div style="float:left;width:50px;height:10px"></div>\n'
      '<div style="float:left;width:50px;height:10px"></div></div>',
    );
    expect(doc.boxOf('o').width, 150);
    expect(doc.boxOf('o').height, 10);
  });

  test('a float beside text in a shrink-to-fit box widens it by its own '
      'width, before or after the text', () {
    final doc = layoutHtml(
      '<div style="font:10px Ahem;line-height:10px">'
      '<div id="after" style="display:inline-block">abc'
      '<i style="float:right;width:20px;height:24px;margin-left:4px"></i>'
      '</div><div id="before" style="display:inline-block">'
      '<i style="float:left;width:20px;height:24px"></i>abc</div>'
      '<div id="pseudo" class="p" style="display:inline-block">abc</div>'
      '</div>',
      css:
          '.p::after { display:block; float:right; width:16px; height:24px; '
          'content:"" }',
    );
    expect(doc.boxOf('after').width, 54);
    expect(doc.boxOf('before').width, 50);
    expect(doc.boxOf('pseudo').width, 46);
  });
}
